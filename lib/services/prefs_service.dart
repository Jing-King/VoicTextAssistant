import 'dart:convert';
import 'dart:io';

import 'app_paths.dart';

/// Persists user preferences between sessions.
class PrefsService {
  static File get _file {
    final dir = Directory(AppPaths.supportDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}/prefs.json');
  }

  static Map<String, dynamic> load() {
    try {
      if (_file.existsSync()) {
        return jsonDecode(_file.readAsStringSync()) as Map<String, dynamic>;
      }
    } catch (_) {}
    return {};
  }

  static void save(Map<String, dynamic> prefs) {
    try {
      _file.writeAsStringSync(jsonEncode(prefs));
    } catch (_) {}
  }

  static int? get selectedModelIndex {
    final v = load()['selectedModelIndex'];
    return v is int ? v : null;
  }

  static set selectedModelIndex(int? value) {
    final prefs = load();
    if (value != null) {
      prefs['selectedModelIndex'] = value;
    } else {
      prefs.remove('selectedModelIndex');
    }
    save(prefs);
  }

  static int? get selectedVoiceIndex {
    final v = load()['selectedVoiceIndex'];
    return v is int ? v : null;
  }
  static set selectedVoiceIndex(int? value) {
    final prefs = load();
    if (value != null) {
      prefs['selectedVoiceIndex'] = value;
    } else {
      prefs.remove('selectedVoiceIndex');
    }
    save(prefs);
  }

  static double get speed {
    final v = load()['speed'];
    return v is num ? v.toDouble().clamp(0.5, 2.0) : 1.0;
  }

  static set speed(double value) {
    final prefs = load();
    prefs['speed'] = value;
    save(prefs);
  }

  static Map<String, dynamic>? get hotkey {
    return load()['hotkey'] as Map<String, dynamic>?;
  }

  static set hotkey(Map<String, dynamic>? value) {
    final prefs = load();
    if (value != null) {
      prefs['hotkey'] = value;
    } else {
      prefs.remove('hotkey');
    }
    save(prefs);
  }

  static bool get useSystemVoice => load()['useSystemVoice'] == true;
  static set useSystemVoice(bool value) {
    final prefs = load();
    prefs['useSystemVoice'] = value;
    save(prefs);
  }

  static bool get useGoogle => load()['useGoogle'] == true;
  static set useGoogle(bool value) {
    final prefs = load();
    prefs['useGoogle'] = value;
    save(prefs);
  }

  static String? get googleApiKey {
    final v = load()['googleApiKey'];
    return v is String && v.isNotEmpty ? v : null;
  }

  static set googleApiKey(String? value) {
    final prefs = load();
    if (value != null && value.isNotEmpty) {
      prefs['googleApiKey'] = value;
    } else {
      prefs.remove('googleApiKey');
    }
    save(prefs);
  }

  static int? get selectedSystemVoiceIndex {
    final v = load()['selectedSystemVoiceIndex'];
    return v is int ? v : null;
  }

  static set selectedSystemVoiceIndex(int? value) {
    final prefs = load();
    if (value != null) {
      prefs['selectedSystemVoiceIndex'] = value;
    } else {
      prefs.remove('selectedSystemVoiceIndex');
    }
    save(prefs);
  }

  static int? get selectedGoogleVoiceIndex {
    final v = load()['selectedGoogleVoiceIndex'];
    return v is int ? v : null;
  }

  static set selectedGoogleVoiceIndex(int? value) {
    final prefs = load();
    if (value != null) {
      prefs['selectedGoogleVoiceIndex'] = value;
    } else {
      prefs.remove('selectedGoogleVoiceIndex');
    }
    save(prefs);
  }

  static int get windowWidth => (load()['windowWidth'] as int?) ?? 520;
  static set windowWidth(int v) { final p = load(); p['windowWidth'] = v; save(p); }
  static int get windowHeight => (load()['windowHeight'] as int?) ?? 680;
  static set windowHeight(int v) { final p = load(); p['windowHeight'] = v; save(p); }
}
