import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'providers/tts_state.dart';
import 'services/app_paths.dart';
import 'services/audio_player.dart';
import 'services/prefs_service.dart';
import 'services/clipboard_service.dart';
import 'services/hotkey_service.dart';
import 'services/tray_service.dart';
import 'ui/main_window.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppPaths.initialize();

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
  final audioPlayer = AppAudioPlayer();

  // --- TTS ---
  final ttsState = TtsState();
  ttsState.scanModels(modelsPath: AppPaths.modelsDir);
  if (PrefsService.useGoogle) {
    await ttsState.useGoogleVoices();
  } else if (PrefsService.useSystemVoice) {
    await ttsState.useSystemVoices();
  } else if (ttsState.models.isNotEmpty) {
    await ttsState.loadSelectedModel();
  } else {
    await ttsState.useSystemVoices();
  }
  ttsState.addStopListener(() => audioPlayer.stop());

  // --- Tray ---
  final trayService = TrayService();
  try { await trayService.initialize(); } catch (e) { debugPrint('Tray: $e'); }

  // Helper: read the current selection (copy it first on Windows/macOS) and speak.
  Future<void> readAndSpeak() async {
    if (!ttsState.isInitialized) return;
    ttsState.setSpeaking(true);
    final text = await clipboardService.readSelection();
    if (text == null || text.isEmpty) {
      ttsState.setSpeaking(false);
      return;
    }
    final p = ttsState.provider;
    if (p == null) {
      ttsState.setSpeaking(false);
      return;
    }
    if (p.isDirectPlayback) {
      // System voices: the completion handler resets isSpeaking.
      try {
        await p.speak(text);
      } catch (_) {
        ttsState.setSpeaking(false);
      }
      return;
    }
    final result = await p.speak(text);
    if (result.samples.isNotEmpty) {
      final wavPath = await p.writeToWav(
          Float32List.fromList(result.samples), result.sampleRate);
      await audioPlayer.playAndWait(wavPath);
    }
    ttsState.setSpeaking(false);
  }

  // Guard against the hotkey / tray "read selection" action firing while
  // one is already in flight. Without this, a rapid re-press (or the OS
  // delivering WM_HOTKEY twice) can start a new read on top of the previous
  // one — the audio player's device buffer is still draining after stop(),
  // and the new synthesis lands on top of the tail of the old audio.
  var readInFlight = false;

  Future<void> stopThenRead() async {
    if (readInFlight) return;
    readInFlight = true;
    try {
      // Always tear down any current playback (UI Read Aloud, a previous
      // hotkey read, or lingering audio winding down) BEFORE starting a new
      // one. The 200ms sleep gives the audio player time to actually
      // release the output device so the new WAV doesn't overlap the tail
      // of the old one.
      ttsState.stop();
      await Future.delayed(const Duration(milliseconds: 200));
      await readAndSpeak();
    } finally {
      readInFlight = false;
    }
  }

  trayService.onReadSelection = stopThenRead;
  trayService.onOpen = () async { await windowManager.show(); await windowManager.focus(); };
  trayService.onStop = () => ttsState.stop();
  trayService.onQuit = () async {
    await hotkeyService.unregister();
    audioPlayer.dispose();
    ttsState.dispose();
    await trayService.dispose();
    exit(0);
  };

  // --- Hotkey registration after first frame ---
  void registerHotkey() {
    hotkeyService.register(stopThenRead);
  }

  runApp(MainWindow(
    ttsState: ttsState,
    hotkeyService: hotkeyService,
    onReady: registerHotkey,
  ));
}
