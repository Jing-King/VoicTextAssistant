import 'dart:async';
import 'dart:io';

/// Minimal audio player for Linux using PipeWire/PulseAudio/ALSA.
class LinuxAudioPlayer {
  Process? _process;

  /// Play a WAV file at [filePath].
  Future<void> play(String filePath) async {
    await stop();


    // Try pipewire first, fall back to pulseaudio, then alsa.
    for (final cmd in ['pw-play', 'paplay', 'aplay']) {
      try {
        _process = await Process.start(cmd, [filePath]);
        // Don't await — fire and forget, stop() will kill it.
        _process!.exitCode.then((_) {
          _process = null;
        });
        return;
      } catch (_) {
        // Try next player.
      }
    }

    throw Exception('No audio player found (pw-play, paplay, aplay).');
  }

  /// Play a WAV file and wait for playback to finish.
  Future<void> playAndWait(String filePath) async {
    await stop();

    for (final cmd in ['pw-play', 'paplay', 'aplay']) {
      try {
        _process = await Process.start(cmd, [filePath]);
        await _process!.exitCode;
        _process = null;
        return;
      } catch (_) {}
    }

    throw Exception('No audio player found (pw-play, paplay, aplay).');
  }

  Future<void> stop() async {
    if (_process != null) {
      _process!.kill();
      await _process!.exitCode;
      _process = null;
    }
  }

  void dispose() {
    stop();
  }
}
