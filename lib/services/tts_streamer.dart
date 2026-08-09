import 'dart:typed_data';

import '../providers/sherpa_tts_provider.dart';
import 'audio_player.dart';
import 'text_chunker.dart';

/// Feeds sentences sequentially to the TTS engine, synthesizing and
/// playing each chunk as it arrives. Keeps the UI responsive and
/// gives immediate audio feedback.
class TtsStreamer {
  final SherpaTtsProvider _provider;
  final LinuxAudioPlayer _player;
  final List<String> _queue = [];
  bool _isPlaying = false;
  bool _stopped = false;

  /// Current sentence index (1-based for display).
  int currentChunk = 0;
  int totalChunks = 0;

  void Function()? onProgress;
  void Function()? onDone;

  TtsStreamer(this._provider, this._player);

  /// Start streaming [text] through the TTS engine.
  void play(String text) {
    _stopped = false;
    _queue.clear();
    _queue.addAll(TextChunker.chunk(text));
    totalChunks = _queue.length;
    currentChunk = 0;
    _processQueue();
  }

  /// Skip to the next sentence.
  void skip() {
    _provider.stop();
    _player.stop();
  }

  /// Stop all playback and clear the queue.
  void stop() {
    _stopped = true;
    _queue.clear();
    _provider.stop();
    _player.stop();
    _isPlaying = false;
    onDone?.call();
  }

  Future<void> _processQueue() async {
    if (_isPlaying) return;
    _isPlaying = true;

    while (_queue.isNotEmpty && !_stopped) {
      final sentence = _queue.removeAt(0);
      currentChunk++;
      onProgress?.call();

      try {
        // Synthesize the sentence.
        final result = await _provider.speak(sentence);
        if (_stopped) break;
        if (result.samples.isEmpty) continue;

        // Write WAV and play.
        final wavPath = await _provider.writeToWav(
          Float32List.fromList(result.samples),
          result.sampleRate,
        );

        await _player.playAndWait(wavPath);
      } catch (_) {
        break;
      }
    }

    _isPlaying = false;
    if (!_stopped) {
      onDone?.call();
    }
  }
}
