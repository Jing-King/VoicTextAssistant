import 'package:tray_manager/tray_manager.dart';

/// Manages the system tray icon and context menu.
///
/// On Linux, the context menu appears on any click (AppIndicator default).
class TrayService with TrayListener {
  static const _openKey = 'open';
  static const _readKey = 'read';
  static const _stopKey = 'stop';
  static const _quitKey = 'quit';

  void Function()? onStop;
  void Function()? onOpen;
  void Function()? onReadSelection;
  void Function()? onQuit;

  Future<void> initialize() async {
    await trayManager.setIcon(
      'assets/tray_icon.png',
      isTemplate: false,
    );

    try {
      await trayManager.setToolTip('VoicText Assistant');
    } catch (_) {
      await trayManager.setTitle('VoicText Assistant');
    }

    final menu = Menu(
      items: [
        MenuItem(
          key: _readKey,
          label: 'Read Selection',
        ),
        MenuItem(
          key: _openKey,
          label: 'Open Window',
        ),
        MenuItem(
          key: _stopKey,
          label: 'Stop',
        ),
        MenuItem.separator(),
        MenuItem(
          key: _quitKey,
          label: 'Quit',
        ),
      ],
    );

    await trayManager.setContextMenu(menu);
    trayManager.addListener(this);
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case _readKey:
        onReadSelection?.call();
        break;
      case _openKey:
        onOpen?.call();
        break;
      case _stopKey:
        onStop?.call();
        break;
      case _quitKey:
        onQuit?.call();
        break;
    }
  }

  Future<void> dispose() async {
    trayManager.removeListener(this);
    await trayManager.destroy();
  }
}
