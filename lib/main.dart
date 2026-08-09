import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'providers/tts_state.dart';
import 'services/prefs_service.dart';
import 'services/clipboard_service.dart';
import 'services/hotkey_service.dart';
import 'services/tray_service.dart';
import 'ui/main_window.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // --- Window ---
  await windowManager.ensureInitialized();
  await windowManager.setPreventClose(true);
  final windowOptions = WindowOptions(
    size: Size(PrefsService.windowWidth.toDouble(), PrefsService.windowHeight.toDouble()),
    minimumSize: const Size(420, 540),
  );
  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });

  // --- Hotkey ---
  try { await hotKeyManager.unregisterAll(); } catch (_) {}
  final hotkeyService = HotkeyService();

  // --- Services ---
  final clipboardService = ClipboardService();

  // --- TTS ---
  final ttsState = TtsState();
  ttsState.scanModels(
    modelsPath: '/home/jing/Documents/Projects/VoicTextAssistant/models');
  if (ttsState.models.isNotEmpty) await ttsState.loadSelectedModel();

  // --- Tray ---
  final trayService = TrayService();
  try { await trayService.initialize(); } catch (e) { debugPrint('Tray: $e'); }

  // Helper: read clipboard and speak.
  Future<void> readAndSpeak() async {
    if (!ttsState.isInitialized) return;
    final text = await clipboardService.readAny();
    if (text == null || text.isEmpty) return;
    final p = ttsState.provider;
    if (p == null) return;
    final result = await p.speak(text);
    if (result.samples.isNotEmpty) {
      final wavPath = await p.writeToWav(
          Float32List.fromList(result.samples), result.sampleRate);
      await Process.start('pw-play', [wavPath]);
    }
  }

  trayService.onReadSelection = () async {
    await Future.delayed(const Duration(milliseconds: 200));
    await readAndSpeak();
  };
  trayService.onOpen = () async { await windowManager.show(); await windowManager.focus(); };
  trayService.onStop = () => ttsState.stop();
  trayService.onQuit = () async {
    await hotkeyService.unregister();
    ttsState.dispose();
    await trayService.dispose();
    exit(0);
  };

  // --- Hotkey registration after first frame ---
  void registerHotkey() {
    hotkeyService.register(() async {
      await Future.delayed(const Duration(milliseconds: 100));
      await readAndSpeak();
    });
  }

  runApp(MainWindow(
    ttsState: ttsState,
    hotkeyService: hotkeyService,
    onReady: registerHotkey,
  ));
}
