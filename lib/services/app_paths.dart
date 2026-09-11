import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// Centralized application paths for data, configuration, and models.
class AppPaths {
  static String? _supportDir;
  static String? _modelsDir;

  /// Returns the base directory for app data and configuration.
  static String get supportDir {
    if (_supportDir != null) return _supportDir!;
    return _fallbackDataDir();
  }

  /// Returns the directory where TTS models are stored.
  static String get modelsDir {
    if (_modelsDir != null) return _modelsDir!;
    return '$supportDir/models';
  }

  /// Initialize paths using path_provider.
  static Future<void> initialize() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _supportDir = dir.path;
    } catch (_) {
      _supportDir = _fallbackDataDir();
    }

    _modelsDir = '$_supportDir/models';
    final modelsDirectory = Directory(_modelsDir!);
    if (!modelsDirectory.existsSync()) {
      try {
        await modelsDirectory.create(recursive: true);
      } catch (_) {}
    }
  }

  static String _fallbackDataDir() {
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'] ??
          Platform.environment['LOCALAPPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return '$appData/voictext_assistant';
      }
    }
    final home = Platform.environment['HOME'] ??
        Platform.environment['USERPROFILE'] ??
        '.';
    return '$home/.config/voictext_assistant';
  }
}
