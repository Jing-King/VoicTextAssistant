import 'dart:io';
import 'dart:typed_data';

/// Minimal 16-bit mono PCM WAV writer.
///
/// Used by providers that return raw PCM samples but don't bundle a native
/// WAV encoder (e.g. the Google Cloud TTS provider). sherpa-onnx providers
/// use their own native `writeWave` instead.
class WavWriter {
  static void write(String path, Float32List samples, int sampleRate) {
    final dataSize = samples.length * 2;
    final byteData = ByteData(44 + dataSize);

    // RIFF header.
    _writeAscii(byteData, 0, 'RIFF');
    byteData.setUint32(4, 36 + dataSize, Endian.little);
    _writeAscii(byteData, 8, 'WAVE');

    // fmt chunk.
    _writeAscii(byteData, 12, 'fmt ');
    byteData.setUint32(16, 16, Endian.little); // fmt chunk size
    byteData.setUint16(20, 1, Endian.little); // PCM
    byteData.setUint16(22, 1, Endian.little); // mono
    byteData.setUint32(24, sampleRate, Endian.little);
    byteData.setUint32(28, sampleRate * 2, Endian.little); // byte rate
    byteData.setUint16(32, 2, Endian.little); // block align
    byteData.setUint16(34, 16, Endian.little); // bits per sample

    // data chunk.
    _writeAscii(byteData, 36, 'data');
    byteData.setUint32(40, dataSize, Endian.little);

    for (var i = 0; i < samples.length; i++) {
      final v = (samples[i].clamp(-1.0, 1.0) * 32767).round();
      byteData.setInt16(44 + i * 2, v, Endian.little);
    }

    File(path).writeAsBytesSync(byteData.buffer.asUint8List());
  }

  static void _writeAscii(ByteData bd, int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      bd.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  /// Concatenate multiple WAV files into one, written to [outputPath].
  ///
  /// All inputs must share the same fmt chunk (channels, sample rate, bits
  /// per sample) — sequential chunks from the same TTS engine will. Reads the
  /// fmt/data chunks defensively (handles LIST/JUNK/etc.), then writes a
  /// fresh RIFF/WAVE with the merged PCM data.
  ///
  /// Throws if any input is missing, unreadable, non-PCM, or has a mismatched
  /// format.
  static Future<void> concat(List<String> inputPaths, String outputPath) async {
    if (inputPaths.isEmpty) {
      throw ArgumentError('concat: no input files');
    }

    _WavFmt? sharedFmt;
    final dataParts = <Uint8List>[];

    for (final path in inputPaths) {
      final bytes = await File(path).readAsBytes();
      final parsed = _parseWav(bytes, path);
      sharedFmt ??= parsed.fmt;
      if (!parsed.fmt.matches(sharedFmt)) {
        throw StateError(
          'concat: WAV format mismatch at "$path" '
          '(${parsed.fmt} vs $sharedFmt)',
        );
      }
      dataParts.add(parsed.data);
    }

    final fmt = sharedFmt!;
    final dataSize = dataParts.fold<int>(0, (n, b) => n + b.length);
    final byteData = ByteData(44 + dataSize);

    _writeAscii(byteData, 0, 'RIFF');
    byteData.setUint32(4, 36 + dataSize, Endian.little);
    _writeAscii(byteData, 8, 'WAVE');

    _writeAscii(byteData, 12, 'fmt ');
    byteData.setUint32(16, 16, Endian.little);
    byteData.setUint16(20, 1, Endian.little); // PCM
    byteData.setUint16(22, fmt.channels, Endian.little);
    byteData.setUint32(24, fmt.sampleRate, Endian.little);
    byteData.setUint32(28, fmt.byteRate, Endian.little);
    byteData.setUint16(32, fmt.blockAlign, Endian.little);
    byteData.setUint16(34, fmt.bitsPerSample, Endian.little);

    _writeAscii(byteData, 36, 'data');
    byteData.setUint32(40, dataSize, Endian.little);

    final out = byteData.buffer.asUint8List();
    var offset = 44;
    for (final part in dataParts) {
      out.setRange(offset, offset + part.length, part);
      offset += part.length;
    }
    await File(outputPath).writeAsBytes(out, flush: true);
  }

  static _WavParsed _parseWav(Uint8List bytes, String path) {
    if (bytes.length < 44) {
      throw StateError('WAV "$path" too small (${bytes.length} bytes)');
    }
    final bd = ByteData.sublistView(bytes);
    if (String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF' ||
        String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') {
      throw StateError('"$path" is not a RIFF/WAVE file');
    }

    _WavFmt? fmt;
    Uint8List? data;
    var offset = 12;
    while (offset + 8 <= bytes.length) {
      final chunkId = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final chunkSize = bd.getUint32(offset + 4, Endian.little);
      final body = offset + 8;
      if (chunkId == 'fmt ') {
        final audioFormat = bd.getUint16(body, Endian.little);
        if (audioFormat != 1) {
          // 1 = PCM. Others (WAVEFORMATEXTENSIBLE / IEEE float / …) aren't
          // safe to concat by raw byte copy — bail loudly.
          throw StateError(
            '"$path" is not PCM (format code $audioFormat) — cannot concat',
          );
        }
        fmt = _WavFmt(
          channels: bd.getUint16(body + 2, Endian.little),
          sampleRate: bd.getUint32(body + 4, Endian.little),
          byteRate: bd.getUint32(body + 8, Endian.little),
          blockAlign: bd.getUint16(body + 12, Endian.little),
          bitsPerSample: bd.getUint16(body + 14, Endian.little),
        );
      } else if (chunkId == 'data') {
        data = Uint8List.sublistView(bytes, body, body + chunkSize);
      }
      // Chunks are word-aligned: sizes must round up to even.
      offset = body + chunkSize + (chunkSize.isOdd ? 1 : 0);
    }

    if (fmt == null || data == null) {
      throw StateError('"$path" missing fmt/data chunk');
    }
    return _WavParsed(fmt, data);
  }
}

class _WavFmt {
  final int channels;
  final int sampleRate;
  final int byteRate;
  final int blockAlign;
  final int bitsPerSample;

  const _WavFmt({
    required this.channels,
    required this.sampleRate,
    required this.byteRate,
    required this.blockAlign,
    required this.bitsPerSample,
  });

  bool matches(_WavFmt? other) =>
      other != null &&
      channels == other.channels &&
      sampleRate == other.sampleRate &&
      bitsPerSample == other.bitsPerSample;

  @override
  String toString() =>
      '${sampleRate}Hz/${bitsPerSample}bit/${channels}ch';
}

class _WavParsed {
  final _WavFmt fmt;
  final Uint8List data;
  const _WavParsed(this.fmt, this.data);
}
