import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'prefs_service.dart';

/// Registers and manages a configurable system-wide hotkey.
class HotkeyService {
  void Function()? _onTrigger;
  bool _registered = false;
  HotKey? _current;

  /// The default hotkey: Ctrl+Alt+S.
  static final HotKey defaultHotKey = HotKey(
    key: PhysicalKeyboardKey.keyS,
    modifiers: [HotKeyModifier.control, HotKeyModifier.alt],
    scope: HotKeyScope.system,
  );

  /// Load the saved hotkey or return the default.
  HotKey get savedHotKey {
    final json = PrefsService.hotkey;
    if (json != null) {
      try {
        return HotKey.fromJson(json);
      } catch (_) {}
    }
    return defaultHotKey;
  }

  /// Save a hotkey for next launch.
  void save(HotKey hotKey) {
    PrefsService.hotkey = hotKey.toJson();
  }

  Future<void> register(void Function() onTrigger, {HotKey? hotKey}) async {
    await unregister();
    _onTrigger = onTrigger;
    _current = hotKey ?? savedHotKey;

    await hotKeyManager.register(
      _current!,
      keyDownHandler: (_) => _onTrigger?.call(),
    );
    _registered = true;
  }

  Future<void> unregister() async {
    if (_registered && _current != null) {
      await hotKeyManager.unregister(_current!);
      _registered = false;
      _current = null;
    }
  }
}
