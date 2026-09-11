import 'dart:io';
import 'package:file_selector/file_selector.dart';

/// Exports synthesized audio to files on disk.
class AudioExporter {
  /// Open a save dialog and return the chosen path, or null if cancelled.
  static Future<String?> pickSavePath({String defaultName = 'speech'}) async {
    try {
      const audioGroup = XTypeGroup(
        label: 'Audio files',
        extensions: ['mp3', 'wav'],
      );
      final saveLocation = await getSaveLocation(
        suggestedName: '$defaultName.mp3',
        acceptedTypeGroups: [audioGroup],
      );
      if (saveLocation != null) {
        return saveLocation.path;
      }
    } catch (_) {}

    // Fallback for Linux environments if file_selector desktop backend is unavailable
    if (Platform.isLinux) {
      try {
        final result = await Process.run('zenity', [
          '--file-selection',
          '--save',
          '--confirm-overwrite',
          '--filename=$defaultName.mp3',
          '--file-filter=MP3 files (*.mp3) | *.mp3',
          '--file-filter=WAV files (*.wav) | *.wav',
          '--file-filter=All files | *',
        ]);
        if (result.exitCode == 0) {
          return (result.stdout as String).trim();
        }
      } catch (_) {}
    }
    return null;
  }

  /// Convert a WAV file to MP3 using ffmpeg.
  /// Returns the path to the MP3 file, or null on failure.
  static Future<String?> wavToMp3(String wavPath, String mp3Path) async {
    try {
      final result = await Process.run('ffmpeg', [
        '-y',              // overwrite
        '-i', wavPath,     // input
        '-codec:a', 'libmp3lame',
        '-qscale:a', '2', // high quality
        mp3Path,
      ]);
      return result.exitCode == 0 ? mp3Path : null;
    } catch (_) {
      return null;
    }
  }

  /// Export a WAV file, optionally converting to MP3 if the path ends in .mp3.
  static Future<String?> export(String wavPath, String outPath) async {
    if (outPath.endsWith('.mp3')) {
      final res = await wavToMp3(wavPath, outPath);
      if (res != null) return res;

      // Fallback if ffmpeg is not available: save as .wav so audio is not lost
      final fallbackPath = outPath.replaceAll(RegExp(r'\.mp3$', caseSensitive: false), '.wav');
      try {
        await File(wavPath).copy(fallbackPath);
        return fallbackPath;
      } catch (_) {
        return null;
      }
    } else {
      // Copy the WAV file directly.
      try {
        await File(wavPath).copy(outPath);
        return outPath;
      } catch (_) {
        return null;
      }
    }
  }
}
