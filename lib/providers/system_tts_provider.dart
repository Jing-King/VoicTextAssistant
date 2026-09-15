import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_tts/flutter_tts.dart';

import '../models/tts_voice.dart';
import 'tts_provider.dart';

/// TTS provider backed by the OS's built-in speech synthesis (flutter_tts).
///
/// On Windows this wraps the installed SAPI voices, on Android/iOS/macOS the
/// native engine. It plays audio directly, so no model download is required
/// and [speak] returns empty samples.
class SystemTtsProvider extends TtsProvider {
  final FlutterTts _tts = FlutterTts();
  List<TtsVoice> _voices = [];
  List<Map<String, String>> _rawVoices = [];
  double _speed = 1.0;
  int _currentVoiceId = 0;
  bool _initialized = false;

  /// True while an utterance is actively queued/playing. Guards against the
  /// completion/cancel events fired by our own internal `stop()` (which
  /// happens right before every new `speak`), which would otherwise
  /// prematurely reset the speaking state.
  bool _utteranceActive = false;

  /// Fired when a queued utterance finishes naturally (or is cancelled).
  void Function()? onComplete;

  void _handleSpeechEnd() {
    if (!_utteranceActive) return;
    _utteranceActive = false;
    onComplete?.call();
  }

  @override
  String get name => 'System voices';

  @override
  bool get isInitialized => _initialized;

  @override
  bool get isDirectPlayback => true;

  @override
  int? get currentVoiceId => _currentVoiceId;

  @override
  Future<void> initialize({required String modelPath}) async {
    // modelPath is unused — system voices are always available.
    _tts.setCompletionHandler(_handleSpeechEnd);
    _tts.setCancelHandler(_handleSpeechEnd);

    _voices = <TtsVoice>[];
    _rawVoices = <Map<String, String>>[];
    try {
      final raw = await _tts.getVoices;
      if (raw is List) {
        for (final v in raw) {
          if (v is Map) {
            final name = v['name']?.toString() ?? '';
            final locale = v['locale']?.toString();
            _rawVoices.add({'name': name, 'locale': locale ?? ''});
            _voices.add(TtsVoice(
                id: _voices.length, name: name, language: locale));
          }
        }
      }
    } catch (_) {
      // getVoices may be unsupported on some platforms; fall back to default.
    }

    if (_voices.isEmpty) {
      _voices = [const TtsVoice(id: 0, name: 'System default', language: null)];
      _rawVoices = [const {'name': '', 'locale': ''}];
    }

    _currentVoiceId = 0;
    await _tts.setSpeechRate(_rateForPlatform(_speed));
    _initialized = true;
  }

  @override
  Future<({List<double> samples, int sampleRate})> speak(String text) async {
    if (!_initialized) {
      throw StateError('System TTS not initialized.');
    }
    // SAPI returns failure if already speaking; clear any pending speech first.
    // The stop fires a cancel/completion event, but _utteranceActive is still
    // false here, so it's ignored.
    await _tts.stop();
    _utteranceActive = true;
    await _tts.speak(text);
    // Audio is played by the platform; no samples to return.
    return (samples: <double>[], sampleRate: 22050);
  }

  @override
  void stop() {
    _tts.stop();
  }

  @override
  List<TtsVoice> getVoices() => _voices;

  @override
  void setSpeed(double speed) {
    _speed = speed.clamp(0.5, 2.0);
    _tts.setSpeechRate(_rateForPlatform(_speed));
  }

  @override
  void setVoice(int id) {
    _currentVoiceId = id;
    if (id >= 0 && id < _rawVoices.length && _rawVoices[id]['name']!.isNotEmpty) {
      _tts.setVoice(_rawVoices[id]);
    }
  }

  @override
  void dispose() {
    _tts.stop();
  }

  /// flutter_tts's Windows backends treat 0.5 as the "normal" rate (SAPI maps
  /// `(rate - 0.5) * 15`, UWP maps `rate + 0.5`). Compensate so 1.0 = normal,
  /// matching the other platforms and the app's speed slider.
  double _rateForPlatform(double speed) {
    if (Platform.isWindows) return speed * 0.5;
    return speed;
  }

  // --- Export (Windows SAPI) ---
  //
  // flutter_tts 4.2.5's Windows plugin has no synthesizeToFile handler and
  // its playback path is direct-to-audio-device, so we can't reuse it to
  // capture audio. Instead we shell out to Windows PowerShell 5.1 (which
  // ships with .NET Framework and thus System.Speech), which gives us a
  // straightforward SAPI SetOutputToWaveFile pipeline. `pwsh.exe` (PS 7,
  // .NET Core) does not ship System.Speech and is deliberately avoided.

  @override
  bool get canExport => Platform.isWindows;

  @override
  Future<void> renderChunksToWav({
    required List<String> chunks,
    required List<String> outPaths,
    required void Function(int done) onProgress,
    required void Function(void Function() cancel) onCancel,
  }) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('System-voice export is only supported on Windows.');
    }
    if (chunks.length != outPaths.length) {
      throw ArgumentError('chunks and outPaths length mismatch.');
    }
    if (chunks.isEmpty) return;

    // Stage inputs in a scratch dir so text with newlines/quotes doesn't need
    // command-line escaping. Layout:
    //   <workdir>/render.ps1
    //   <workdir>/manifest.tsv     one line per chunk: <out_wav>\t<text_file>
    //   <workdir>/chunk_<n>.txt    the raw chunk text (UTF-8, no BOM)
    final workDir = await Directory.systemTemp.createTemp('voictext_sapi_');
    final scriptFile = File('${workDir.path}${Platform.pathSeparator}render.ps1');
    final manifestFile = File('${workDir.path}${Platform.pathSeparator}manifest.tsv');

    try {
      final manifestLines = <String>[];
      for (var i = 0; i < chunks.length; i++) {
        final txtFile = File('${workDir.path}${Platform.pathSeparator}chunk_$i.txt');
        await txtFile.writeAsString(chunks[i], encoding: utf8, flush: true);
        manifestLines.add('${outPaths[i]}\t${txtFile.path}');
      }
      await manifestFile.writeAsString(
        manifestLines.join('\n'),
        encoding: utf8,
        flush: true,
      );
      await scriptFile.writeAsString(_sapiRenderScript, encoding: utf8, flush: true);

      final voiceName = _currentVoiceId >= 0 &&
              _currentVoiceId < _rawVoices.length
          ? (_rawVoices[_currentVoiceId]['name'] ?? '')
          : '';
      final rate = _speedToSapiRate(_speed);

      final proc = await Process.start('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy', 'Bypass',
        '-File', scriptFile.path,
        '-Manifest', manifestFile.path,
        '-Voice', voiceName,
        '-Rate', '$rate',
      ]);

      var cancelled = false;
      onCancel(() {
        cancelled = true;
        try { proc.kill(ProcessSignal.sigterm); } catch (_) {}
      });

      final stderrBuf = StringBuffer();
      final stderrSub = proc.stderr
          .transform(utf8.decoder)
          .listen(stderrBuf.write);

      var completed = 0;
      final stdoutDone = proc.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
        if (line.startsWith('PROGRESS ')) {
          completed++;
          onProgress(completed);
        }
      }).asFuture<void>();

      final exitCode = await proc.exitCode;
      await stdoutDone;
      await stderrSub.asFuture<void>();

      if (cancelled) {
        throw _ExportCancelled();
      }
      if (exitCode != 0) {
        throw Exception(
          'SAPI render failed (exit $exitCode): ${stderrBuf.toString().trim()}',
        );
      }
    } finally {
      try {
        await workDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Map the app's 0.5–2.0 speed to SAPI's -10..10 Rate (integer, log-scaled
  /// so 1.0 = 0, 2.0 ≈ +10, 0.5 ≈ -10). SAPI's rate scale is roughly ±3x per
  /// step of 10, so log2 keeps the scaling perceptually similar to playback.
  static int _speedToSapiRate(double speed) {
    if (speed <= 0) return 0;
    final r = (10 * (math.log(speed) / math.ln2)).round();
    return r.clamp(-10, 10);
  }

  /// PowerShell script executed by [renderChunksToWav]. Reads a TSV manifest
  /// (`<out_wav>\t<text_file>` per line) and renders each chunk with SAPI,
  /// printing `PROGRESS <index>` after every completed chunk so the Dart side
  /// can update UI progress. Uses `[Console]::Out.Flush()` to force line
  /// delivery — PowerShell's stdout is block-buffered when redirected.
  static const String _sapiRenderScript = r'''
param(
  [Parameter(Mandatory=$true)][string]$Manifest,
  [string]$Voice = '',
  [int]$Rate = 0
)
$ErrorActionPreference = 'Stop'
try {
  Add-Type -AssemblyName System.Speech
} catch {
  [Console]::Error.WriteLine("Failed to load System.Speech: $_")
  exit 2
}
$synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
try {
  if ($Voice -ne '') {
    try { $synth.SelectVoice($Voice) } catch { }
  }
  $synth.Rate = [Math]::Max(-10, [Math]::Min(10, $Rate))
  $lines = Get-Content -LiteralPath $Manifest -Encoding UTF8
  $i = 0
  foreach ($line in $lines) {
    $tab = $line.IndexOf("`t")
    if ($tab -lt 0) { continue }
    $wav = $line.Substring(0, $tab)
    $txt = $line.Substring($tab + 1)
    $text = [System.IO.File]::ReadAllText($txt, [System.Text.Encoding]::UTF8)
    $synth.SetOutputToWaveFile($wav)
    $synth.Speak($text)
    $synth.SetOutputToNull()
    $i++
    [Console]::Out.WriteLine("PROGRESS $i")
    [Console]::Out.Flush()
  }
  [Console]::Out.WriteLine("DONE")
  [Console]::Out.Flush()
} catch {
  [Console]::Error.WriteLine("SAPI render error: $_")
  exit 3
} finally {
  $synth.Dispose()
}
''';
}

/// Marker thrown when a chunked render is cancelled via the onCancel callback.
class _ExportCancelled implements Exception {
  @override
  String toString() => 'Export cancelled';
}
