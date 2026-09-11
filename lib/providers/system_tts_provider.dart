import 'dart:io';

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
}
