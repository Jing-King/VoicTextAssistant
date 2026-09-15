import 'dart:io';

import 'package:flutter/foundation.dart';

import '../providers/tts_provider.dart';
import 'audio_exporter.dart';
import 'text_chunker.dart';
import 'wav_writer.dart';

/// Progress snapshot published by [ExportJob.progress].
@immutable
class ExportProgress {
  final int chunkDone;
  final int chunkTotal;
  final String phase; // 'synthesizing' | 'encoding'
  const ExportProgress({
    required this.chunkDone,
    required this.chunkTotal,
    required this.phase,
  });
}

/// Runs a chunked TTS export in the background: splits [text], synthesizes
/// each chunk to a per-chunk WAV, concatenates them, then hands off to
/// [AudioExporter.export] to produce the final MP3/WAV at [outPath].
///
/// Two rendering strategies, picked from the provider:
/// - Sample-based providers (sherpa, Google) — use `speak` + `writeToWav`
///   per chunk. Cancellation calls `provider.stop()`.
/// - Direct-playback providers that override `renderChunksToWav`
///   (SystemTtsProvider on Windows) — hand the whole chunk list to the
///   provider, which spawns one out-of-process render. Cancellation invokes
///   the callback it registered via `onCancel`.
///
/// Progress is published via a [ValueNotifier] so the UI can bind to it
/// without polling; the job stays cancellable at every chunk boundary.
class ExportJob {
  final TtsProvider provider;
  final String text;
  final String outPath;

  final ValueNotifier<ExportProgress> progress =
      ValueNotifier(const ExportProgress(
        chunkDone: 0, chunkTotal: 0, phase: 'synthesizing'));

  Directory? _workDir;
  bool _cancelled = false;
  void Function()? _providerCancel;

  ExportJob({
    required this.provider,
    required this.text,
    required this.outPath,
  });

  /// Kick off the export. Returns the final file path on success, or null on
  /// cancellation. Throws on synthesis / encoding failure.
  Future<String?> run() async {
    if (!provider.canExport) {
      throw StateError('${provider.name} does not support export.');
    }
    final chunks = TextChunker.chunk(text);
    if (chunks.isEmpty) return null;

    progress.value = ExportProgress(
      chunkDone: 0, chunkTotal: chunks.length, phase: 'synthesizing');

    _workDir = await Directory.systemTemp.createTemp('voictext_export_');
    try {
      final chunkWavs = List<String>.generate(
        chunks.length,
        (i) => '${_workDir!.path}${Platform.pathSeparator}chunk_$i.wav',
      );

      if (_hasCustomRenderer(provider)) {
        await provider.renderChunksToWav(
          chunks: chunks,
          outPaths: chunkWavs,
          onProgress: _reportChunkDone,
          onCancel: (fn) => _providerCancel = fn,
        );
      } else {
        await _renderSampleBased(chunks, chunkWavs);
      }
      if (_cancelled) return null;

      // Concat + encode.
      progress.value = ExportProgress(
        chunkDone: chunks.length,
        chunkTotal: chunks.length,
        phase: 'encoding',
      );
      final mergedWav =
          '${_workDir!.path}${Platform.pathSeparator}merged.wav';
      await WavWriter.concat(chunkWavs, mergedWav);
      if (_cancelled) return null;

      final saved = await AudioExporter.export(mergedWav, outPath);
      if (_cancelled) return null;
      return saved;
    } finally {
      _providerCancel = null;
      final wd = _workDir;
      _workDir = null;
      if (wd != null) {
        try { await wd.delete(recursive: true); } catch (_) {}
      }
    }
  }

  /// Abort the current export. Deletes partial output and kills any child
  /// process the provider registered a cancel callback for.
  void cancel() {
    _cancelled = true;
    try { _providerCancel?.call(); } catch (_) {}
    try { provider.stop(); } catch (_) {}
    // Best-effort remove of a partial final file, if AudioExporter already
    // wrote something before we noticed the cancel.
    try {
      final f = File(outPath);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  Future<void> _renderSampleBased(
      List<String> chunks, List<String> chunkWavs) async {
    for (var i = 0; i < chunks.length; i++) {
      if (_cancelled) return;
      final result = await provider.speak(chunks[i]);
      if (_cancelled) return;
      if (result.samples.isEmpty) continue;
      final wav = await provider.writeToWav(
        Float32List.fromList(result.samples),
        result.sampleRate,
      );
      // Providers reuse a single scratch path (e.g. sherpa's
      // "$_tempDir/tts_output.wav"), so copy immediately to our per-chunk
      // slot before the next `writeToWav` overwrites it.
      await File(wav).copy(chunkWavs[i]);
      _reportChunkDone(i + 1);
    }
  }

  void _reportChunkDone(int done) {
    if (_cancelled) return;
    progress.value = ExportProgress(
      chunkDone: done,
      chunkTotal: progress.value.chunkTotal,
      phase: 'synthesizing',
    );
  }

  static bool _hasCustomRenderer(TtsProvider p) => p.isDirectPlayback;
}

/// Thrown by [ExportJob.run] when synthesis fails partway.
class ExportFailure implements Exception {
  final String message;
  ExportFailure(this.message);
  @override
  String toString() => message;
}
