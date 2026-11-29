# VoicText Assistant

Cross-platform desktop text-to-speech tool. Reads highlighted or clipboard text aloud using **local AI models** (Kokoro, Piper VITS, and more, via sherpa-onnx), the **operating system's built-in voices** (no model download required), or the **Google Cloud Text-to-Speech API** (API key required).

Primary target is Windows desktop, with Linux and Android builds supported.

## Features

- **Three engines, one app**
  - **Local AI TTS** — Kokoro-82M and Piper VITS (plus MeloTTS, Matcha, Kitten, ZipVoice, Pocket) run fully offline via sherpa-onnx.
  - **System voices** — uses the OS's built-in voices (Windows SAPI, etc.) with zero setup or download.
  - **Google Cloud TTS** — high-quality neural voices via the Google Cloud Text-to-Speech REST API (bring your own API key).
- **Global hotkey** — press **Alt + S** (configurable) from any app to read the highlighted text aloud. Works as a **toggle**: press while speaking to stop, press again to read the new selection.
- **Read selection from any app** — Windows has no "primary selection", so the app simulates `Ctrl+C`, waits, and reads the clipboard.
- **Model & voice picker** — switch engines/voices on the fly; import models with one click (auto-creates the `model.onnx` link).
- **Download Voices dialog** — built-in links to Piper/Kokoro/MeloTTS models on GitHub and Hugging Face.
- **Export audio** — save synthesized speech as MP3 (via ffmpeg) or WAV with chunked background rendering, progress reporting, and cancellation (supported for local AI models, Google Cloud, and Windows SAPI system voices).
- **Text sanitizer** — strips markdown, code syntax, and CamelCase, and collapses newlines before reading.
- **Persistent preferences** — remembers engine, model, voice, speed, and hotkey across restarts.

## Requirements

### Windows (primary)

- Windows 10/11
- [Flutter SDK](https://flutter.dev) (stable)
- Visual Studio with the **Desktop development with C++** workload (MSVC, CMake, Windows SDK)
- [nuget.exe](https://www.nuget.org/downloads) on `PATH` — required by the `flutter_tts` plugin's native build
- `ffmpeg` on `PATH` (optional, for MP3 export; WAV fallback works without it)

### Linux

- Pop!_OS / Ubuntu 24.04
- `keybinder-3.0` (global hotkey, X11 only)
- `libayatana-appindicator3-dev` (system tray)
- `ffmpeg` (MP3 export)

```bash
sudo apt-get install -y keybinder-3.0 libayatana-appindicator3-dev ffmpeg
```

### Android

- Android SDK (models are bundled or imported; system voices come from the Android TTS engine)

## Quick Start

### Windows

```bash
flutter pub get
flutter build windows
# Output: build/windows/x64/runner/Release/voictext_assistant.exe
```

Run it, then either download models from the built-in **Download Voices** dialog, or just switch the engine to **System voices** to start speaking immediately with no downloads.

### Linux

```bash
flutter build linux
./build/linux/x64/release/bundle/voictext_assistant
```

### Downloading models (optional)

The app has a **Download Voices** dialog (toolbar ⬇ icon) with direct links to Piper, Kokoro, and other models. Models are `.tar.bz2` archives that you import via the **⊕ Import** button — the importer extracts them and links/copies `model.onnx` automatically.

For manual setup, each model directory must contain `model.onnx`, `tokens.txt`, and `espeak-ng-data/`:

```bash
# Extract and link model.onnx for every model
for f in models/*.tar.bz2; do tar xf "$f" -C models/; done
for d in models/*/; do
  [ -f "$d/model.onnx" ] && continue
  onnx=$(ls "$d"*.onnx 2>/dev/null | head -1)
  [ -n "$onnx" ] && ln -sf "$(basename "$onnx")" "$d/model.onnx"
done
```

Then click 🔄 **Rescan**.

## Usage

| Action | How |
|---|---|
| Read text aloud | Paste text → **Read Aloud** (or `Ctrl+Enter`) |
| Read from any app | Highlight text → press the hotkey (default **Alt + S**) |
| Stop / toggle | Press the hotkey again while speaking (or click **Stop**) |
| Switch engine | **Model** dropdown → **System voices**, **Google Cloud**, or a model |
| Switch voice | **Voice** dropdown |
| Set Google key | Select **Google Cloud** → enter API key (or ⚿ key icon to change it) |
| Import new model | Click **⊕** → pick an archive or folder |
| Download models | Toolbar ⬇ → **Download Voices** |
| Adjust speed | **Speed** slider (0.5–2.0×) |
| Save audio | Type/paste text → **Export** (MP3/WAV) |
| Change hotkey | **Hotkey** row → **Change** |
| Quit | Tray icon → **Quit** (closing the window hides to tray) |

## Project Structure

```
lib/
  main.dart                    Entry point, service wiring, hotkey + read-selection
  models/
    tts_voice.dart             Voice metadata model
  providers/
    tts_provider.dart          Abstract TTS interface
    sherpa_tts_provider.dart   Kokoro + VITS implementation (sherpa-onnx)
    system_tts_provider.dart   OS built-in voices (flutter_tts + Windows SAPI export)
    google_tts_provider.dart   Google Cloud Text-to-Speech REST API
    tts_state.dart             ChangeNotifier state management
  services/
    clipboard_service.dart     Clipboard reading + Ctrl+C simulation (Windows)
    model_scanner.dart         Auto-discovers models in models/
    model_importer.dart        Archive extraction + folder import
    audio_player.dart          Playback (audioplayers)
    audio_exporter.dart        WAV → MP3 export (ffmpeg with WAV fallback)
    export_job.dart            Chunked background export with progress & cancellation
    wav_writer.dart            WAV file encoding and chunk concatenation
    text_sanitizer.dart        Markdown/code stripping + newline collapsing
    text_chunker.dart          Sentence splitting for streaming & export
    tts_streamer.dart          Chunked synthesis + playback
    hotkey_service.dart        Configurable global hotkey
    tray_service.dart          System tray with context menu
    app_paths.dart             Cross-platform data/model paths
    prefs_service.dart         Persistent preferences
  ui/
    main_window.dart           Window lifecycle
    pages/
      home_page.dart           Main UI
```

## Architecture

```
┌─────────────┐     ┌──────────────┐     ┌───────────────────────┐
│  HomePage   │────▶│   TtsState   │────▶│ SherpaTtsProvider     │
│  (UI)       │     │ (ChangeNotif) │     │   (sherpa-onnx FFI)   │
└─────────────┘     │              │     └───────────────────────┘
       │            │              │     ┌───────────────────────┐
       │            │              ├────▶│ SystemTtsProvider      │
       │            │              │     │   (flutter_tts / SAPI) │
       │            │              │     └───────────────────────┘
       │            │              │     ┌───────────────────────┐
       │            │              └────▶│ GoogleTtsProvider      │
       │            │                    │   (Google Cloud REST)  │
       ▼            ▼                    └───────────────────────┘
  TextSanitizer  PrefsService              Kokoro / VITS / OS / Google
  (clean input)  (persistent prefs)
```

All three providers implement the same `TtsProvider` interface, so the UI, hotkey, and export paths are engine-agnostic. Sample-based engines (sherpa-onnx and Google Cloud) synthesize PCM that the app writes to WAV and plays; direct-playback engines (system voices) play audio themselves and, on Windows, render exports via SAPI.

## Known Limitations

- **Synthesis runs synchronously** — large text with sherpa-onnx may briefly freeze the UI (streaming chunks mitigate this for "Read Aloud").
- **System-voice export is Windows-only** — Windows exports via SAPI; on Linux/Android, Export is disabled when the system-voice engine is active (install a local model or use Google Cloud to export).
- **Google Cloud requires internet + an API key** — and incurs usage-based billing from Google. Requests fail without connectivity or a valid key.
- **Global hotkeys on Wayland** — Linux hotkey support is X11-only via keybinder.
- **Model import** relies on the archive containing exactly one `.onnx` file (or the correct one listed first) when linking `model.onnx`.
