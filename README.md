# VoicText Assistant

Desktop text-to-speech tool for Pop!_OS / Linux. Reads highlighted or clipboard text aloud using local AI models (Kokoro, Piper VITS) via sherpa-onnx.

## Features

- **Local AI TTS** — no internet required. Kokoro-82M and Piper VITS models run entirely offline
- **System tray** — click the tray icon, pick "Read Selection" to read highlighted text from any app
- **Model picker** — switch between US/UK voices on the fly; import new models with one click
- **Export to MP3** — save synthesized speech as MP3 files
- **Text sanitizer** — strips markdown, code syntax, and CamelCase before reading
- **Preferences** — remembers last model, voice, and speed setting

## Requirements

- Pop!_OS 24.04 or Ubuntu 24.04
- `keybinder-3.0` (for global hotkey support — X11 only)
- `libayatana-appindicator3-dev` (for system tray)
- `ffmpeg` (for MP3 export)

```bash
sudo apt-get install -y keybinder-3.0 libayatana-appindicator3-dev ffmpeg
```

## Quick Start

### 1. Build

```bash
# One-time: symlink clang → gcc (Flutter requires clang)
sudo ln -sf /usr/bin/g++ /usr/bin/clang
sudo ln -sf /usr/bin/g++ /usr/bin/clang++

# Build
rm -rf build/linux && mkdir -p build/linux/x64/release && \
cmake -G Ninja -DCMAKE_BUILD_TYPE=Release -DFLUTTER_TARGET_PLATFORM=linux-x64 \
  -DCMAKE_C_COMPILER=/usr/bin/clang -DCMAKE_CXX_COMPILER=/usr/bin/clang++ \
  -S linux -B build/linux/x64/release && \
ninja -C build/linux/x64/release install
```

### 2. Download models

Download Piper VITS models from [sherpa-onnx TTS releases](https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models):

```bash
cd models
# US English
wget https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_US-lessac-medium.tar.bz2
wget https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_US-kristin-medium.tar.bz2
# UK English
wget https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_GB-alan-medium.tar.bz2
```

### 3. Extract and set up models (manual)

Each archive contains an `.onnx` file with a custom name. The app scans for
`model.onnx` in each directory, so you need to create a symlink.

**Quick fix (all models at once):**

```bash
# Extract everything
for f in models/*.tar.bz2; do tar xf "$f" -C models/; done

# Create model.onnx → the real .onnx file for every model
for d in models/*/; do
  [ -f "$d/model.onnx" ] && continue
  onnx=$(ls "$d"*.onnx 2>/dev/null | head -1)
  [ -n "$onnx" ] && ln -sf "$(basename "$onnx")" "$d/model.onnx"
done
```

**Step-by-step (one model):**

```bash
# 1. Extract
tar xf vits-piper-en_US-lessac-medium.tar.bz2 -C models/

# 2. Find the .onnx filename
ls models/vits-piper-en_US-lessac-medium/*.onnx
# → en_US-lessac-medium.onnx

# 3. Create the symlink
cd models/vits-piper-en_US-lessac-medium
ln -sf en_US-lessac-medium.onnx model.onnx

# 4. Verify: must have model.onnx, tokens.txt, and espeak-ng-data/
ls model.onnx tokens.txt espeak-ng-data/
```

Click 🔄 **Rescan** in the app or restart. The model appears in the dropdown.

> The import button (⊕) may fail to create the `model.onnx` symlink after
> extracting an archive. Manual setup is always reliable.

### 4. Run

```bash
cd build/linux/x64/release/bundle && ./voictext_assistant
```

## Usage

| Action | How |
|---|---|
| Read text aloud | Paste text → click **Read Aloud** (or Ctrl+Enter) |
| Read from any app | Highlight text or Ctrl+C → tray icon → **Read Selection** |
| Switch voice | **Model** dropdown → pick a voice |
| Import new voice | Click **⊕** → pick an archive or folder |
| Adjust speed | **Speed** slider |
| Save as MP3 | Type/paste text → click **Export** |
| Stop playback | Click **Stop** |
| Close window | Click **X** — hides to tray. Quit via tray menu |

## Project Structure

```
lib/
  main.dart                    Entry point, service wiring
  providers/
    tts_provider.dart          Abstract TTS interface
    sherpa_tts_provider.dart   Kokoro + VITS implementation
    tts_state.dart             ChangeNotifier state management
  services/
    clipboard_service.dart     Wayland + X11 clipboard reading
    model_scanner.dart         Auto-discovers models in models/
    model_importer.dart        Archive extraction + folder import
    audio_player.dart          PipeWire/PulseAudio playback
    audio_exporter.dart        WAV → MP3 export via ffmpeg
    text_sanitizer.dart        Markdown/code stripping for TTS
    tray_service.dart          System tray with context menu
    prefs_service.dart         Persistent preferences
  ui/
    main_window.dart           Window lifecycle
    pages/
      home_page.dart           Main UI
```

## Architecture

```
┌─────────────┐     ┌──────────────┐     ┌──────────────────┐
│  HomePage   │────▶│   TtsState   │────▶│ SherpaTtsProvider │
│  (UI)       │     │ (ChangeNotif) │     │ (sherpa_onnx FFI) │
└─────────────┘     └──────────────┘     └──────────────────┘
       │                    │                      │
       ▼                    ▼                      ▼
  TextSanitizer      PrefsService          Kokoro / VITS
  (clean input)      (~/.config/…)         (ONNX models)
```

## Known Limitations

- **Global hotkeys** don't work on Wayland (X11 only via keybinder)
- **Close-to-tray** uses minimize workaround (GTK embedder issue)
- **Tray left-click** shows context menu on Linux (AppIndicator limitation)
- **Synthesis** runs on the UI thread — large text may briefly freeze the UI
