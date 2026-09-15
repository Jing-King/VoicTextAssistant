import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/clipboard_service.dart';
import '../../services/audio_player.dart';
import '../../services/model_importer.dart';
import '../../services/audio_exporter.dart';
import '../../services/export_job.dart';
import '../../services/hotkey_service.dart';
import '../../services/tts_streamer.dart';
import '../../services/app_paths.dart';
import '../../providers/tts_state.dart';

class HomePage extends StatefulWidget {
  final TtsState state;
  final HotkeyService? hotkeyService;

  const HomePage({super.key, required this.state, this.hotkeyService});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _textController = TextEditingController();
  final _player = AppAudioPlayer();
  TtsStreamer? _streamer;
  int _chunkProgress = 0, _chunkTotal = 0;
  int _engineEpoch = 0;
  ExportJob? _exportJob;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onStateChanged);
    widget.state.addStopListener(_stopPlayback);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onStateChanged);
    widget.state.removeStopListener(_stopPlayback);
    _textController.dispose();
    _player.dispose();
    super.dispose();
  }

  void _onStateChanged() => mounted ? setState(() {}) : null;

  void _stopPlayback() {
    _streamer?.stop();
    _player.stop();
    _chunkProgress = _chunkTotal = 0;
  }

  void _onReadAloud() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    final p = widget.state.provider;
    if (p == null || !p.isInitialized) return;

    // Direct-playback engines (system voices) speak on their own — no
    // chunking or WAV writing. The completion handler resets speaking state.
    if (p.isDirectPlayback) {
      widget.state.setSpeaking(true);
      p.speak(text).then((_) {}, onError: (_) {
        if (mounted) widget.state.setSpeaking(false);
      });
      return;
    }

    _streamer = TtsStreamer(p, _player);
    _chunkProgress = _chunkTotal = 0;
    _streamer!.onProgress = () => setState(() {
          _chunkProgress = _streamer!.currentChunk;
          _chunkTotal = _streamer!.totalChunks;
        });
    _streamer!.onDone = () {
      if (mounted) setState(() => _chunkProgress = _chunkTotal = 0);
      widget.state.setSpeaking(false);
    };
    widget.state.setSpeaking(true);
    _streamer!.play(text);
  }

  void _onStop() {
    widget.state.stop();
    _chunkProgress = _chunkTotal = 0;
  }

  void _onClear() => _textController.clear();

  Future<void> _onPaste() async {
    final text = await ClipboardService().readAny();
    if (text != null && text.isNotEmpty) {
      _textController.text = text;
      _textController.selection = TextSelection.collapsed(offset: text.length);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Clipboard is empty'), duration: Duration(seconds: 2)));
    }
  }

  Future<void> _onCopy() async {
    final text = _textController.text;
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Copied to clipboard'), duration: Duration(seconds: 1)));
    }
  }

  Future<void> _launchUrl(String url) async {
    final uri = Uri.parse(url);
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return;
      }
    } catch (_) {}

    if (Platform.isWindows) {
      Process.run('cmd', ['/c', 'start', '', url]);
    } else if (Platform.isLinux) {
      Process.run('xdg-open', [url]);
    }
  }

  Future<void> _onDownloadVoices() async {
    showDialog(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Download Voice Models'),
        children: [
          SimpleDialogOption(
            onPressed: () {
              Navigator.pop(ctx);
              _launchUrl('https://github.com/k2-fsa/sherpa-onnx/releases/tag/tts-models');
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.open_in_browser, color: Colors.blue),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Browse All Voices on GitHub',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        Text('Piper, Kokoro, and other TTS models (.tar.bz2)',
                            style: TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SimpleDialogOption(
            onPressed: () {
              Navigator.pop(ctx);
              _launchUrl('https://huggingface.co/csukuangfj/sherpa-onnx-tts/tree/main');
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(Icons.hub_outlined, color: Colors.amber),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Hugging Face Model Hub',
                            style: TextStyle(fontWeight: FontWeight.bold)),
                        Text('Alternative mirror for sherpa-onnx voices',
                            style: TextStyle(fontSize: 12, color: Colors.grey)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            child: Text('Popular Voices (Direct Download):',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
          ),
          SimpleDialogOption(
            onPressed: () {
              Navigator.pop(ctx);
              _launchUrl('https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_US-lessac-medium.tar.bz2');
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.download, size: 20),
                  SizedBox(width: 12),
                  Text('US English - Lessac (Medium)'),
                ],
              ),
            ),
          ),
          SimpleDialogOption(
            onPressed: () {
              Navigator.pop(ctx);
              _launchUrl('https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_GB-alan-medium.tar.bz2');
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.download, size: 20),
                  SizedBox(width: 12),
                  Text('UK English - Alan (Medium)'),
                ],
              ),
            ),
          ),
          SimpleDialogOption(
            onPressed: () {
              Navigator.pop(ctx);
              _launchUrl('https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-en-v0_19.tar.bz2');
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.download, size: 20),
                  SizedBox(width: 12),
                  Text('Kokoro v0.19 (Multi-voice)'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _onImport() async {
    final picked = await ModelImporter.pick(context: context);
    if (picked == null) return;
    if (picked == 'download') {
      _onDownloadVoices();
      return;
    }
    try {
      final name = await ModelImporter.import(picked, AppPaths.modelsDir);
      widget.state.scanModels(modelsPath: AppPaths.modelsDir);
      if (widget.state.models.isNotEmpty) {
        await widget.state.loadSelectedModel();
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Imported: $name')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Import failed: $e')));
      }
    }
  }

  /// Threshold above which we warn the user that export may take minutes.
  /// SAPI + Kokoro/VITS all synthesize noticeably slower than realtime at
  /// this size, and a novel-sized paste is the pathological case.
  static const int _longExportChars = 20000;

  Future<void> _onExport() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    final p = widget.state.provider;
    if (p == null || !p.isInitialized) return;
    if (!p.canExport) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Export is not available for this engine on '
                'this platform.')));
      }
      return;
    }

    if (text.length >= _longExportChars) {
      final proceed = await _confirmLongExport(text.length);
      if (proceed != true) return;
    }

    final outPath = await AudioExporter.pickSavePath();
    if (outPath == null) return;

    // Stop any playback so we're not fighting the engine for the audio device.
    widget.state.stop();

    final job = ExportJob(provider: p, text: text, outPath: outPath);
    setState(() => _exportJob = job);

    String? savedPath;
    Object? error;
    unawaited(_showExportProgressDialog(job));
    try {
      savedPath = await job.run();
    } catch (e) {
      error = e;
    } finally {
      if (mounted) {
        // Close the progress dialog if it's still up.
        final nav = Navigator.of(context, rootNavigator: true);
        if (nav.canPop()) nav.pop();
        setState(() => _exportJob = null);
      } else {
        _exportJob = null;
      }
    }

    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Export failed: $error')),
      );
      return;
    }
    if (savedPath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Export cancelled.')),
      );
      return;
    }
    final requestedMp3 = outPath.toLowerCase().endsWith('.mp3');
    final gotWavFallback = requestedMp3 && !savedPath.toLowerCase().endsWith('.mp3');
    final msg = gotWavFallback
        ? 'Saved as WAV (ffmpeg not found): $savedPath'
        : 'Saved: $savedPath';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<bool?> _confirmLongExport(int chars) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Long export'),
        content: Text(
          'This text is ${chars.toString()} characters and may take a few '
          'minutes to synthesize. Continue?',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Export')),
        ],
      ),
    );
  }

  Future<void> _showExportProgressDialog(ExportJob job) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: const Text('Exporting audio'),
          content: ValueListenableBuilder<ExportProgress>(
            valueListenable: job.progress,
            builder: (context, p, _) {
              final ratio = p.chunkTotal == 0 ? null : p.chunkDone / p.chunkTotal;
              final label = p.phase == 'encoding'
                  ? 'Encoding audio…'
                  : (p.chunkTotal > 0
                      ? 'Synthesizing chunk ${p.chunkDone} of ${p.chunkTotal}'
                      : 'Preparing…');
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LinearProgressIndicator(value: ratio),
                  const SizedBox(height: 12),
                  Text(label),
                ],
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () {
                job.cancel();
                // Dialog is closed by _onExport's finally block once run()
                // returns null; keep the button responsive in the meantime.
              },
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }

  /// Prompt the user to select Google Cloud TTS; asks for an API key if none
  /// is saved yet.
  Future<void> _selectGoogle(TtsState s) async {
    if (s.googleApiKey == null) {
      final entered = await _promptForApiKey();
      if (entered == null) {
        // Cancelled — reset the dropdown back to the current engine.
        if (mounted) setState(() => _engineEpoch++);
        return;
      }
      await s.useGoogleVoices(apiKey: entered);
    } else {
      await s.useGoogleVoices();
    }
  }

  Future<void> _changeGoogleKey(TtsState s) async {
    final entered = await _promptForApiKey(existing: s.googleApiKey);
    if (entered == null) return;
    await s.useGoogleVoices(apiKey: entered);
  }

  Future<String?> _promptForApiKey({String? existing}) {
    final controller = TextEditingController(text: existing ?? '');
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Google Cloud API Key'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Enter your Google Cloud Text-to-Speech API key.'),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              obscureText: true,
              decoration: const InputDecoration(
                hintText: 'AIza…',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Get one at console.cloud.google.com → APIs & Services → '
              'Credentials (enable the Text-to-Speech API).',
              style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(ctx).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Widget _iconBtn(IconData icon, String tooltip, bool enabled,
      VoidCallback onTap, ColorScheme cs) {
    return IconButton(
      icon: Icon(icon),
      tooltip: tooltip,
      onPressed: enabled ? onTap : null,
      color: enabled ? cs.primary : cs.onSurface.withValues(alpha: 0.3),
      iconSize: 24,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final models = s.models;
    final voices = s.voices;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset('assets/logo.png', width: 26, height: 26),
            const SizedBox(width: 10),
            const Text('VoicText Assistant'),
          ],
        ),
        centerTitle: true,
        elevation: 0, scrolledUnderElevation: 1,
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _modelRow(models, s, cs),
                  if (models.isEmpty) _noModelsHint(cs),
                  if (voices.length > 1) ...[
                    const SizedBox(height: 8), _voiceRow(voices, s, cs)],
                  const SizedBox(height: 8),
                  _speedRow(s, cs),
                  if (widget.hotkeyService != null) ...[
                    const SizedBox(height: 8), _hotkeyRow(cs)],
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: CallbackShortcuts(bindings: {
              const SingleActivator(LogicalKeyboardKey.enter, control: true):
                  _onReadAloud,
            }, child: Focus(
              child: TextField(
                controller: _textController, maxLines: null, expands: true,
                style: TextStyle(fontSize: 14, height: 1.5, color: cs.onSurface),
                textAlignVertical: TextAlignVertical.top,
                decoration: InputDecoration(
                  hintText: 'Paste text to read aloud…\nCtrl+Enter to speak',
                  hintStyle: TextStyle(color: cs.onSurfaceVariant),
                  filled: true,
                  fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none),
                  contentPadding: const EdgeInsets.all(14),
                ),
              ),
            )),
          ),
        ),
        if (_chunkTotal > 1)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: LinearProgressIndicator(
                value: _chunkProgress / _chunkTotal, minHeight: 3,
                borderRadius: BorderRadius.circular(2)),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(children: [
            if (_chunkTotal > 1)
              Text('$_chunkProgress / $_chunkTotal',
                  style: TextStyle(fontSize: 12, color: cs.primary)),
            const Spacer(),
            Text(s.status,
                style: TextStyle(fontSize: 12,
                    color: s.status.startsWith('Error')
                        ? cs.error : cs.onSurfaceVariant)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _iconBtn(Icons.play_arrow, 'Read Aloud',
                  s.isInitialized && !s.isSpeaking && _exportJob == null,
                  _onReadAloud, cs),
              _iconBtn(Icons.stop, 'Stop', true, _onStop, cs),
              _iconBtn(Icons.paste, 'Paste', true, _onPaste, cs),
              _iconBtn(Icons.copy, 'Copy', true, _onCopy, cs),
              _iconBtn(Icons.clear, 'Clear', true, _onClear, cs),
              _iconBtn(Icons.save_alt, 'Export',
                  s.isInitialized && _exportJob == null, _onExport, cs),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _noModelsHint(ColorScheme cs) => Column(children: [
    const SizedBox(height: 8),
    Text('No voice models installed — using system voices.',
        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
    const SizedBox(height: 4),
    InkWell(
      onTap: _onDownloadVoices,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
        child: Text(
          'Download voices for more natural speech',
          style: TextStyle(
            color: cs.primary,
            fontSize: 12,
            decoration: TextDecoration.underline,
          ),
        ),
      ),
    ),
  ]);

  Widget _modelRow(List<dynamic> models, TtsState s, ColorScheme cs) =>
      Row(children: [
        Icon(Icons.smart_toy_outlined, size: 18, color: cs.primary),
        const SizedBox(width: 8),
        Expanded(child: DropdownButtonFormField<int>(
          key: ValueKey('engine-'
              '${s.useGoogle ? -2 : s.useSystemVoice ? -1 : s.selectedModelIndex}'
              '-$_engineEpoch'),
          initialValue: s.useGoogle
              ? -2
              : s.useSystemVoice
                  ? -1
                  : (s.selectedModelIndex >= 0 ? s.selectedModelIndex : null),
          hint: const Text('Select engine'), isExpanded: true,
          style: TextStyle(fontSize: 13, color: cs.onSurface),
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            isDense: true,
          ),
          items: [
            const DropdownMenuItem<int>(value: -1, child: Text('System voices')),
            const DropdownMenuItem<int>(value: -2, child: Text('Google Cloud')),
            ...models.asMap().entries.map((e) =>
                DropdownMenuItem<int>(value: e.key,
                    child: Text(e.value.name, overflow: TextOverflow.ellipsis))),
          ],
          onChanged: (i) {
            if (i == null) return;
            if (i == -1) {
              s.useSystemVoices();
            } else if (i == -2) {
              _selectGoogle(s);
            } else {
              s.selectModel(i);
            }
          },
        )),
        const SizedBox(width: 4),
        IconButton(
            icon: Icon(Icons.download, size: 20, color: cs.onSurfaceVariant),
            tooltip: 'Download voices', onPressed: _onDownloadVoices,
            visualDensity: VisualDensity.compact),
        IconButton(
            icon: Icon(Icons.refresh, size: 20, color: cs.onSurfaceVariant),
            tooltip: 'Rescan', onPressed: () => s.scanModels(),
            visualDensity: VisualDensity.compact),
        IconButton(
            icon: Icon(Icons.add_circle_outline, size: 20,
                color: cs.onSurfaceVariant),
            tooltip: 'Import model', onPressed: _onImport,
            visualDensity: VisualDensity.compact),
        if (s.useGoogle)
          IconButton(
              icon: Icon(Icons.key, size: 20, color: cs.primary),
              tooltip: 'Change Google API key',
              onPressed: () => _changeGoogleKey(s),
              visualDensity: VisualDensity.compact),
      ]);

  Widget _voiceRow(List<dynamic> voices, TtsState s, ColorScheme cs) =>
      Row(children: [
        Icon(Icons.record_voice_over_outlined, size: 18, color: cs.primary),
        const SizedBox(width: 8),
        Expanded(child: DropdownButtonFormField<int>(
          initialValue:
              s.selectedVoiceIndex < voices.length ? s.selectedVoiceIndex : 0,
          isExpanded: true,
          style: TextStyle(fontSize: 13, color: cs.onSurface),
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            isDense: true,
          ),
          items: voices.asMap().entries.map((e) {
            final v = e.value;
            return DropdownMenuItem<int>(value: e.key,
                child: Text(v.language != null ? '${v.name} (${v.language})' : v.name,
                    overflow: TextOverflow.ellipsis));
          }).toList(),
          onChanged: (i) { if (i != null) s.selectVoice(i); },
        )),
      ]);

  Widget _speedRow(TtsState s, ColorScheme cs) => Row(children: [
    Icon(Icons.speed, size: 18, color: cs.primary),
    const SizedBox(width: 8),
    Expanded(child: SliderTheme(data: SliderThemeData(
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
        activeTrackColor: cs.primary,
        inactiveTrackColor: cs.surfaceContainerHighest),
      child: Slider(value: s.speed, min: 0.5, max: 2.0, divisions: 15,
          label: '${s.speed.toStringAsFixed(1)}x',
          onChanged: (v) => s.setSpeed(v)))),
    SizedBox(width: 42, child: Text('${s.speed.toStringAsFixed(1)}x',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
            color: cs.primary))),
  ]);

  Widget _hotkeyRow(ColorScheme cs) {
    final svc = widget.hotkeyService!;
    final current = svc.savedHotKey;
    return Row(children: [
      Icon(Icons.keyboard, size: 18, color: cs.primary),
      const SizedBox(width: 8),
      Text('Hotkey:', style: TextStyle(fontSize: 13, color: cs.onSurface)),
      const SizedBox(width: 8),
      Text(HotkeyService.format(current), style: TextStyle(
          fontSize: 13, fontWeight: FontWeight.w600, color: cs.primary)),
      const Spacer(),
      TextButton(onPressed: () => _showHotkeyDialog(svc),
          child: const Text('Change')),
    ]);
  }

  void _showHotkeyDialog(HotkeyService svc) {
    HotKey recorded = svc.savedHotKey;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Record Hotkey'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Press the key combination you want to use.'),
            const SizedBox(height: 16),
            HotKeyRecorder(
              initalHotKey: recorded,
              onHotKeyRecorded: (hk) => setD(() => recorded = hk),
            ),
            const SizedBox(height: 12),
            Text(
              HotkeyService.format(recorded),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Theme.of(ctx).colorScheme.primary,
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(onPressed: () async {
              await svc.updateHotKey(recorded);
              if (mounted) setState(() {});
              if (ctx.mounted) Navigator.pop(ctx);
            }, child: const Text('Save')),
          ],
        ),
      ),
    );
  }
}
