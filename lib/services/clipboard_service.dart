import 'dart:io';

/// Reads text from the system clipboard on Linux (Wayland + X11).
class ClipboardService {
  /// Try Wayland clipboard first, then X11 clipboard, then X11 primary.
  Future<String?> readAny() async {
    var text = await _wlClipboard();
    if (text != null && text.isNotEmpty) return text;
    text = await _xClipboard();
    if (text != null && text.isNotEmpty) return text;
    return await _xPrimary();
  }

  /// Wayland clipboard (wl-paste).
  Future<String?> _wlClipboard() async {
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

  /// Backward-compatible: read clipboard (used by paste button).
  Future<String?> readClipboard() async {
    var text = await _wlClipboard();
    text ??= await _xClipboard();
    return text;
  }

  /// Backward-compatible: read primary selection.
  Future<String?> readPrimarySelection() async {
    return await _xPrimary();
  }
}
