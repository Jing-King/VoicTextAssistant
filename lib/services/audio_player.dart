import 'dart:async';
import 'package:audioplayers/audioplayers.dart';

/// Cross-platform audio player using the audioplayers package.
class AppAudioPlayer {
  final AudioPlayer _player = AudioPlayer();
  Completer<void>? _completer;
  StreamSubscription<void>? _completeSub;

  AppAudioPlayer() {
    _completeSub = _player.onPlayerComplete.listen((_) {
      if (_completer != null && !_completer!.isCompleted) {
        _completer!.complete();
      }
    });
  }

  /// Play an audio file at [filePath].
  Future<void> play(String filePath) async {
    await stop();
    await _player.play(DeviceFileSource(filePath));
  }

  /// Play an audio file and wait for playback to finish.
  Future<void> playAndWait(String filePath) async {
    await stop();
    final completer = Completer<void>();
    _completer = completer;
    try {
      await _player.play(DeviceFileSource(filePath));
      await completer.future;
    } finally {
      if (_completer == completer) {
        _completer = null;
      }
    }
  }

  /// Stop current playback.
  Future<void> stop() async {
    if (_completer != null && !_completer!.isCompleted) {
      _completer!.complete();
    }
    _completer = null;
    try {
      await _player.stop();
    } catch (_) {}
  }

  /// Release resources.
  void dispose() {
    _completeSub?.cancel();
    stop();
    _player.dispose();
  }
}

/// Backwards compatibility alias.
typedef LinuxAudioPlayer = AppAudioPlayer;
