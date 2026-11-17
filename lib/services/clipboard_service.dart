import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:win32/win32.dart';

/// Reads text from the system clipboard across platforms.
class ClipboardService {
  /// Copy the current selection to the clipboard by simulating the
  /// platform's copy shortcut (Ctrl+C on Windows, Cmd+C on macOS).
  ///
  /// Windows and macOS have no "primary selection" concept (unlike X11),
  /// so highlighted text is only readable after an explicit copy.
  ///
  /// On Windows the hotkey that triggered this (e.g. Alt+S) needs care:
  /// - Modifiers the user is still holding would contaminate the injected
  ///   copy chord (Alt held → the app receives Alt+Ctrl+C, not a copy).
  /// - The target app saw a real Alt-down but never the hotkey's letter key
  ///   (RegisterHotKey consumed it), so an Alt release with no key in
  ///   between reads as a lone Alt press and activates the app's menu bar.
  ///   Injecting Ctrl-down BEFORE Alt goes up masks that (same trick as
  ///   AutoHotkey's "menu mask key").
  Future<void> simulateCopy() async {
    if (Platform.isWindows) {
      final ctrlAlreadyHeld = _isKeyDown(VK_CONTROL);
      // Ctrl first: starts the copy chord and masks the Alt/Win release.
      if (!ctrlAlreadyHeld) _sendKey(VK_CONTROL, up: false);
      _releaseHeldModifiers();
      // Let the OS deliver the modifier KEYUPs before the C press.
      await Future.delayed(const Duration(milliseconds: 30));
      _sendKey(VK_C, up: false);
      _sendKey(VK_C, up: true);
      if (!ctrlAlreadyHeld) _sendKey(VK_CONTROL, up: true);
    } else if (Platform.isMacOS) {
      // 0x37 is the Command (meta) key virtual code on macOS.
      const commandKey = 0x37;
      _sendKey(commandKey, up: false);
      _sendKey(VK_C, up: false);
      _sendKey(VK_C, up: true);
      _sendKey(commandKey, up: true);
    }
    // Linux: no-op. X11 primary selection already holds the highlighted text.
  }

  /// Release Alt / Shift / Win keys still held from the triggering hotkey.
  /// Ctrl is handled in [simulateCopy] because the copy chord needs it down.
  static void _releaseHeldModifiers() {
    const modifiers = <int>[
      VK_MENU, VK_LMENU, VK_RMENU,      // Alt (generic, left, right)
      VK_SHIFT, VK_LSHIFT, VK_RSHIFT,   // Shift
      VK_LWIN, VK_RWIN,                  // Windows / Meta
    ];
    for (final vk in modifiers) {
      if (_isKeyDown(vk)) _sendKey(vk, up: true);
    }
  }

  static bool _isKeyDown(int vk) {
    // GetAsyncKeyState: high bit set means the key is currently down.
    return (GetAsyncKeyState(vk) & 0x8000) != 0;
  }

  static void _sendKey(int vk, {required bool up}) {
    final input = calloc<INPUT>();
    try {
      input.ref
        ..type = INPUT_KEYBOARD
        ..ki.wVk = VIRTUAL_KEY(vk)
        ..ki.wScan = 0
        ..ki.dwFlags = up ? KEYEVENTF_KEYUP : KEYBD_EVENT_FLAGS(0)
        ..ki.time = 0
        ..ki.dwExtraInfo = 0;
      SendInput(1, input, sizeOf<INPUT>());
    } finally {
      calloc.free(input);
    }
  }

  /// Simulate a copy and read the resulting clipboard text.
  ///
  /// Windows path (AutoHotkey-style, robust against apps that silently drop
  /// Ctrl+C):
  ///   1. Snapshot the user's current clipboard text.
  ///   2. Empty the clipboard so we can tell whether the target app
  ///      actually put anything there.
  ///   3. Simulate Ctrl+C, then poll the sequence number for up to 1s.
  ///   4. Read whatever landed (null if the app ignored the copy).
  ///   5. Restore the original clipboard so the user's Ctrl+V still works.
  ///
  /// This eliminates the "reads stale text" failure mode: previously, if a
  /// program ignored our copy chord, we returned whatever was in the
  /// clipboard from an earlier action, which sounded like a stale re-read.
  Future<String?> readSelection() async {
    if (!Platform.isWindows) {
      await simulateCopy();
      await Future.delayed(const Duration(milliseconds: 150));
      return await readAny();
    }

    final original = await _flutterClipboard();
    _emptyClipboardWin32();
    final seqAfterClear = GetClipboardSequenceNumber();

    String? captured;
    try {
      await simulateCopy();
      // Wait for the target app to actually write the copy. Empirically 50ms
      // covers Notepad/Chrome; Word / PDF readers / RDP sessions can need
      // several hundred ms. Cap at 1s to match AHK's ClipWait default.
      for (var waited = 0; waited < 1000; waited += 25) {
        await Future.delayed(const Duration(milliseconds: 25));
        if (GetClipboardSequenceNumber() != seqAfterClear) break;
      }
      captured = await _flutterClipboard();
    } finally {
      // Always restore the user's clipboard, even if we bailed early.
      // Fire-and-forget so we don't add latency to the caller.
      if (original != null && original.isNotEmpty) {
        unawaited(_restoreClipboardText(original));
      }
    }
    return captured;
  }

  static void _emptyClipboardWin32() {
    // Take ownership of the clipboard, wipe every format, hand it back.
    // Passing NULL as the owner window is legal — the current thread owns
    // the empty clipboard until CloseClipboard.
    final opened = OpenClipboard(null);
    if (!opened.value) return;
    try {
      EmptyClipboard();
    } finally {
      CloseClipboard();
    }
  }

  Future<void> _restoreClipboardText(String text) async {
    // Small delay so the restore doesn't race the caller's own reads (e.g.
    // a TTS engine about to speak the freshly-read selection).
    await Future.delayed(const Duration(milliseconds: 50));
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {}
  }

  /// Try Flutter's built-in clipboard first, then fall back to Linux-specific tools if on Linux.
  Future<String?> readAny() async {
    final flutterText = await _flutterClipboard();
    if (flutterText != null && flutterText.isNotEmpty) return flutterText;

    if (Platform.isLinux) {
      var text = await _wlClipboard();
      if (text != null && text.isNotEmpty) return text;
      text = await _xClipboard();
      if (text != null && text.isNotEmpty) return text;
      return await _xPrimary();
    }
    return null;
  }

  Future<String?> _flutterClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim();
      if (text != null && text.isNotEmpty) return text;
    } catch (_) {}
    return null;
  }

  /// Backward-compatible: read clipboard (used by paste button).
  Future<String?> readClipboard() async {
    final text = await _flutterClipboard();
    if (text != null && text.isNotEmpty) return text;

    if (Platform.isLinux) {
      var lText = await _wlClipboard();
      lText ??= await _xClipboard();
      return lText;
    }
    return null;
  }

  /// Backward-compatible: read primary selection.
  Future<String?> readPrimarySelection() async {
    if (Platform.isLinux) {
      return await _xPrimary();
    }
    return await _flutterClipboard();
  }

  /// Wayland clipboard (wl-paste).
  Future<String?> _wlClipboard() async {
    if (!Platform.isLinux) return null;
    try {
      final result = await Process.run('wl-paste', ['-t', 'text/plain']);
      if (result.exitCode == 0) {
        final text = (result.stdout as String).trim();
        if (text.isNotEmpty) return text;
      }
    } catch (_) {}
    try {
      final result = await Process.run('wl-paste', []);
      if (result.exitCode == 0) {
        final text = (result.stdout as String).trim();
        if (text.isNotEmpty) return text;
      }
    } catch (_) {}
    return null;
  }

  /// X11 clipboard (Ctrl+C).
  Future<String?> _xClipboard() async {
    if (!Platform.isLinux) return null;
    for (final cmd in [
      ['xclip', '-selection', 'clipboard', '-o'],
      ['xsel', '--clipboard', '--output'],
    ]) {
      try {
        final result = await Process.run(cmd[0], cmd.sublist(1));
        if (result.exitCode == 0) {
          final text = (result.stdout as String).trim();
          if (text.isNotEmpty) return text;
        }
      } catch (_) {}
    }
    return null;
  }

  /// X11 primary selection (highlighted text).
  Future<String?> _xPrimary() async {
    if (!Platform.isLinux) return null;
    for (final cmd in [
      ['xclip', '-selection', 'primary', '-o'],
      ['xsel', '--primary', '--output'],
    ]) {
      try {
        final result = await Process.run(cmd[0], cmd.sublist(1));
        if (result.exitCode == 0) {
          final text = (result.stdout as String).trim();
          if (text.isNotEmpty) return text;
        }
      } catch (_) {}
    }
    return null;
  }
}
