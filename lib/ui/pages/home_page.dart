import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hotkey_manager/hotkey_manager.dart';
import '../../services/clipboard_service.dart';
import '../../services/audio_player.dart';
import '../../services/model_importer.dart';
import '../../services/audio_exporter.dart';
import '../../services/hotkey_service.dart';
import '../../services/tts_streamer.dart';
import '../../providers/tts_state.dart';

class HomePage extends StatefulWidget {
  final TtsState state;
  final HotkeyService? hotkeyService;

  HomePage({super.key, required this.state, this.hotkeyService});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _textController = TextEditingController();
  final _player = LinuxAudioPlayer();
  TtsStreamer? _streamer;
  int _chunkProgress = 0, _chunkTotal = 0;

  @override
  void initState() {
    super.initState();
    widget.state.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onStateChanged);
    _textController.dispose();
    _player.dispose();
    super.dispose();
  }

  void _onStateChanged() => mounted ? setState(() {}) : null;

  void _onReadAloud() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    final p = widget.state.provider;
    if (p == null || !p.isInitialized) return;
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
    _streamer?.stop();
    _player.stop();
    widget.state.stop();
    _chunkProgress = _chunkTotal = 0;
  }

  void _onSkip() => _streamer?.skip();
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

  Future<void> _onImport() async {
    final picked = await ModelImporter.pick();
    if (picked == null) return;
    try {
      final name = await ModelImporter.import(
          picked, '/home/jing/Documents/Projects/VoicTextAssistant/models');
      widget.state.scanModels();
      if (widget.state.models.isNotEmpty) await widget.state.loadSelectedModel();
      if (mounted) ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Imported: $name')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Import failed: $e')));
    }
  }

  Future<void> _onExport() async {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    final p = widget.state.provider;
    if (p == null || !p.isInitialized) return;
    final outPath = await AudioExporter.pickSavePath();
    if (outPath == null) return;
    try {
      final result = await p.speak(text);
      if (result.samples.isEmpty) return;
      final wavPath = await p.writeToWav(
          Float32List.fromList(result.samples), result.sampleRate);
      final saved = await AudioExporter.export(wavPath, outPath);
      if (saved != null && mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Saved: $saved')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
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
        title: const Text('VoicText Assistant'), centerTitle: true,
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
                  if (models.isEmpty) _emptyState(cs) else ...[
                    _modelRow(models, s, cs),
                    if (voices.length > 1) ...[
                      const SizedBox(height: 8), _voiceRow(voices, s, cs)],
                    const SizedBox(height: 8),
                    _speedRow(s, cs),
                    if (widget.hotkeyService != null) ...[
                      const SizedBox(height: 8), _hotkeyRow(cs)],
                  ],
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
                  s.isInitialized && !s.isSpeaking, _onReadAloud, cs),
              _iconBtn(Icons.stop, 'Stop', true, _onStop, cs),
              _iconBtn(Icons.skip_next, 'Skip', s.isSpeaking, _onSkip, cs),
              _iconBtn(Icons.paste, 'Paste', true, _onPaste, cs),
              _iconBtn(Icons.clear, 'Clear', true, _onClear, cs),
              _iconBtn(Icons.save_alt, 'Export', s.isInitialized, _onExport, cs),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _emptyState(ColorScheme cs) => Column(children: [
    Icon(Icons.record_voice_over, size: 36, color: cs.onSurfaceVariant),
    const SizedBox(height: 8),
    Text('No voice models found',
        style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
    const SizedBox(height: 8),
    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      FilledButton.icon(onPressed: _onImport,
          icon: const Icon(Icons.add, size: 18), label: const Text('Import')),
      const SizedBox(width: 8),
      OutlinedButton.icon(onPressed: () => widget.state.scanModels(),
          icon: const Icon(Icons.refresh, size: 18),
          label: const Text('Rescan')),
    ]),
  ]);

  Widget _modelRow(List<dynamic> models, TtsState s, ColorScheme cs) =>
      Row(children: [
        Icon(Icons.smart_toy_outlined, size: 18, color: cs.primary),
        const SizedBox(width: 8),
        Expanded(child: DropdownButtonFormField<int>(
          initialValue:
              s.selectedModelIndex >= 0 ? s.selectedModelIndex : null,
          hint: const Text('Select model'), isExpanded: true,
          style: TextStyle(fontSize: 13, color: cs.onSurface),
          decoration: InputDecoration(
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            isDense: true,
          ),
          items: models.asMap().entries.map((e) =>
              DropdownMenuItem<int>(value: e.key,
                  child: Text(e.value.name, overflow: TextOverflow.ellipsis)))
              .toList(),
          onChanged: (i) { if (i != null) s.selectModel(i); },
        )),
        const SizedBox(width: 4),
        IconButton(
            icon: Icon(Icons.refresh, size: 20, color: cs.onSurfaceVariant),
            tooltip: 'Rescan', onPressed: () => s.scanModels(),
            visualDensity: VisualDensity.compact),
        IconButton(
            icon: Icon(Icons.add_circle_outline, size: 20,
                color: cs.onSurfaceVariant),
            tooltip: 'Import model', onPressed: _onImport,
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
      Text(current.debugName, style: TextStyle(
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
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(onPressed: () {
              svc.save(recorded);
              svc.register(() {}, hotKey: recorded);
              setState(() {});
              Navigator.pop(ctx);
            }, child: const Text('Save')),
          ],
        ),
      ),
    );
  }
}
