import 'dart:io';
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

  /// Format a hotkey for display in both debug and release builds.
  ///
  /// Note: PhysicalKeyboardKey.debugName is stripped in release mode by Flutter,
  /// so we resolve human-readable labels from HID usage codes and key properties.
  static String format(HotKey? hotKey) {
    if (hotKey == null) return 'None';

    final parts = <String>[];
    for (final m in hotKey.modifiers ?? []) {
      switch (m) {
        case HotKeyModifier.control:
          parts.add('Ctrl');
          break;
        case HotKeyModifier.alt:
          parts.add('Alt');
          break;
        case HotKeyModifier.shift:
          parts.add('Shift');
          break;
        case HotKeyModifier.meta:
          parts.add(Platform.isMacOS ? 'Cmd' : 'Win');
          break;
        case HotKeyModifier.capsLock:
          parts.add('Caps');
          break;
        case HotKeyModifier.fn:
          parts.add('Fn');
          break;
      }
    }

    final keyLabel = _keyName(hotKey.key);
    if (keyLabel.isNotEmpty) {
      parts.add(keyLabel);
    }

    return parts.isEmpty ? 'None' : parts.join(' + ');
  }

  static String _keyName(KeyboardKey key) {
    if (key is LogicalKeyboardKey) {
      if (key.keyLabel.isNotEmpty) return key.keyLabel.toUpperCase();
      final dbg = key.debugName;
      if (dbg != null && dbg.isNotEmpty) return dbg;
    }

    if (key is PhysicalKeyboardKey) {
      final hid = key.usbHidUsage;
      // Letters A - Z: 0x00070004 - 0x0007001d
      if (hid >= 0x00070004 && hid <= 0x0007001d) {
        return String.fromCharCode('A'.codeUnitAt(0) + (hid - 0x00070004));
      }
      // Digits 1 - 9: 0x0007001e - 0x00070026
      if (hid >= 0x0007001e && hid <= 0x00070026) {
        return String.fromCharCode('1'.codeUnitAt(0) + (hid - 0x0007001e));
      }
      // Digit 0: 0x00070027
      if (hid == 0x00070027) return '0';
      // Function keys F1 - F12: 0x0007003a - 0x00070045
      if (hid >= 0x0007003a && hid <= 0x00070045) {
        return 'F${hid - 0x0007003a + 1}';
      }

      const specialKeys = <int, String>{
        0x00070028: 'Enter',
        0x00070029: 'Esc',
        0x0007002a: 'Backspace',
        0x0007002b: 'Tab',
        0x0007002c: 'Space',
        0x0007002d: '-',
        0x0007002e: '=',
        0x0007002f: '[',
        0x00070030: ']',
        0x00070031: '\\',
        0x00070033: ';',
        0x00070034: "'",
        0x00070035: '`',
        0x00070036: ',',
        0x00070037: '.',
        0x00070038: '/',
        0x0007004c: 'Delete',
        0x0007004d: 'End',
        0x0007004a: 'Home',
        0x0007004b: 'PageUp',
        0x0007004e: 'PageDown',
        0x0007004f: 'Right',
        0x00070050: 'Left',
        0x00070051: 'Down',
        0x00070052: 'Up',
      };

      if (specialKeys.containsKey(hid)) {
        return specialKeys[hid]!;
      }

      final dbg = key.debugName;
      if (dbg != null && dbg.isNotEmpty) return dbg;
    }

    return '';
  }

  Future<void> register(void Function()? onTrigger, {HotKey? hotKey}) async {
    await unregister();
    if (onTrigger != null) {
      _onTrigger = onTrigger;
    }
    _current = hotKey ?? savedHotKey;

    if (_onTrigger != null) {
      await hotKeyManager.register(
        _current!,
        keyDownHandler: (_) => _onTrigger?.call(),
      );
      _registered = true;
    }
  }

  /// Update the hotkey, save it, and re-register keeping the existing handler.
  Future<void> updateHotKey(HotKey hotKey) async {
    save(hotKey);
    await register(null, hotKey: hotKey);
  }

  Future<void> unregister() async {
    if (_registered && _current != null) {
      await hotKeyManager.unregister(_current!);
      _registered = false;
      _current = null;
    }
  }
}
