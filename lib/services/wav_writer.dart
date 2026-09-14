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
}
