import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import 'pages/home_page.dart';
import '../services/hotkey_service.dart';
import '../services/prefs_service.dart';
import '../providers/tts_state.dart';

class MainWindow extends StatefulWidget {
  final TtsState ttsState;
  final HotkeyService? hotkeyService;
  final VoidCallback? onReady;

  const MainWindow({
    super.key,
    required this.ttsState,
    this.hotkeyService,
    this.onReady,
  });

  @override
  State<MainWindow> createState() => _MainWindowState();
}

class _MainWindowState extends State<MainWindow> with WindowListener {
  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.onReady?.call();
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowResized() async {
    final size = await windowManager.getSize();
    PrefsService.windowWidth = size.width.toInt();
    PrefsService.windowHeight = size.height.toInt();
  }

  @override
  void onWindowClose() async {
    await windowManager.hide();
  }
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'VoicText Assistant',
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF7C4DFF),
        useMaterial3: true,
        brightness: Brightness.dark,
      ),
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF7C4DFF),
        useMaterial3: true,
        brightness: Brightness.light,
      ),
      home: HomePage(state: widget.ttsState, hotkeyService: widget.hotkeyService),
    );
  }
}
