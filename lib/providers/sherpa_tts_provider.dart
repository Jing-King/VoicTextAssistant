import 'dart:io';
import 'dart:typed_data';
import '../services/text_sanitizer.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../models/tts_voice.dart';
import 'tts_provider.dart';

/// Concrete TTS provider backed by sherpa-onnx.
///
/// Supports Kokoro (multi-voice, e.g. kokoro-en-v0_19) and VITS/Piper
/// (single-voice, e.g. en_US-lessac, en_GB-alan) models.
///
/// Manages the ONNX runtime lifecycle, converts text to PCM audio via the
/// configured model, and encodes the result as a playable WAV file.
class SherpaTtsProvider extends TtsProvider {
  sherpa.OfflineTts? _tts;
  double _speed = 1.0;
  int _currentVoiceId = 0;
  String? _tempDir;
  bool _stopped = false;
  List<TtsVoice> _voices = [];
  String _providerName = 'Kokoro Local';

  // Built-in voice list for Kokoro en-v0_19.
  static const kokoroVoices = <TtsVoice>[
    TtsVoice(id: 0, name: 'af', language: 'en-US'),
    TtsVoice(id: 1, name: 'af_bella', language: 'en-US'),
    TtsVoice(id: 2, name: 'af_nicole', language: 'en-US'),
    TtsVoice(id: 3, name: 'af_sarah', language: 'en-US'),
    TtsVoice(id: 4, name: 'af_sky', language: 'en-US'),
    TtsVoice(id: 5, name: 'am_adam', language: 'en-US'),
    TtsVoice(id: 6, name: 'am_michael', language: 'en-US'),
    TtsVoice(id: 7, name: 'bf_emma', language: 'en-GB'),
    TtsVoice(id: 8, name: 'bf_isabella', language: 'en-GB'),
    TtsVoice(id: 9, name: 'bm_george', language: 'en-GB'),
    TtsVoice(id: 10, name: 'bm_lewis', language: 'en-GB'),
  ];

  @override
  String get name => _providerName;

  @override
  bool get isInitialized => _tts != null;

  @override
  int? get currentVoiceId => _currentVoiceId;

  /// Initialize with a Kokoro model directory.
  /// The directory must contain model.onnx, voices.bin, tokens.txt,
  /// and espeak-ng-data/.
  Future<void> initializeKokoro({
    required String modelPath,
    String providerName = 'Kokoro Local',
    List<TtsVoice>? voices,
  }) async {
    _providerName = providerName;
    _voices = voices ?? kokoroVoices;
    _stopped = false;

    await _ensureModelOnnx(modelPath);
    sherpa.initBindings();

    final kokoro = sherpa.OfflineTtsKokoroModelConfig(
      model: '$modelPath/model.onnx',
      voices: '$modelPath/voices.bin',
      tokens: '$modelPath/tokens.txt',
      dataDir: '$modelPath/espeak-ng-data',
    );

    final modelConfig = sherpa.OfflineTtsModelConfig(
      kokoro: kokoro,
      numThreads: 4,
      debug: false,
      provider: 'cpu',
    );

    final config = sherpa.OfflineTtsConfig(
      model: modelConfig,
      maxNumSenetences: 1,
    );

    _tts?.free();
    _tts = sherpa.OfflineTts(config);
    _tempDir = (await getTemporaryDirectory()).path;
  }

  /// Initialize with a VITS/Piper single-voice model directory.
  /// The directory must contain model.onnx, tokens.txt, and espeak-ng-data/.
  Future<void> initializeVits({
    required String modelPath,
    required String voiceName,
    String language = 'en-US',
    String providerName = 'Piper VITS',
  }) async {
    _providerName = providerName;
    _voices = [TtsVoice(id: 0, name: voiceName, language: language)];
    _currentVoiceId = 0;
    _stopped = false;


    // Ensure model.onnx exists (symlink to the actual .onnx file if needed).
    await _ensureModelOnnx(modelPath);
    sherpa.initBindings();

    final vits = sherpa.OfflineTtsVitsModelConfig(
      model: '$modelPath/model.onnx',
      tokens: '$modelPath/tokens.txt',
      dataDir: '$modelPath/espeak-ng-data',
    );

    final modelConfig = sherpa.OfflineTtsModelConfig(
      vits: vits,
      numThreads: 4,
      debug: false,
      provider: 'cpu',
    );

    final config = sherpa.OfflineTtsConfig(
      model: modelConfig,
      maxNumSenetences: 1,
    );

    _tts?.free();
    _tts = sherpa.OfflineTts(config);
    _tempDir = (await getTemporaryDirectory()).path;
  }

  @override
  Future<void> initialize({required String modelPath}) async {
    // Default: try Kokoro first
    await initializeKokoro(modelPath: modelPath);
  }

  @override
  Future<({List<double> samples, int sampleRate})> speak(String text) async {
    if (_tts == null) {
      throw StateError(
        'SherpaTtsProvider not initialized. Call initialize() first.',
      );
    }

    // Reset the stop flag so a previous Stop/Skip doesn't silently blank
    // all future synthesis.
    _stopped = false;

    final cleaned = TextSanitizer.smart(text);

    final genConfig = sherpa.OfflineTtsGenerationConfig(
      sid: _currentVoiceId,
      speed: _speed,
    );

    final audio = _tts!.generateWithConfig(
      text: cleaned,
      config: genConfig,
    );

    if (_stopped) {
      return (samples: <double>[], sampleRate: audio.sampleRate);
    }

    return (
      samples: List<double>.from(audio.samples),
      sampleRate: audio.sampleRate,
    );
  }

  @override
  void stop() {
    _stopped = true;
  }

  @override
  List<TtsVoice> getVoices() => _voices;

  @override
  void setSpeed(double speed) {
    _speed = speed.clamp(0.5, 2.0);
  }

  @override
  void setVoice(int id) {
    _currentVoiceId = id;
  }

  /// Write PCM samples to a temporary WAV file.
  /// Returns the file path for playback.
  @override
  Future<String> writeToWav(Float32List samples, int sampleRate) async {
    if (_tempDir == null) {
      throw StateError('Provider not initialized.');
    }

    final path = '$_tempDir/tts_output.wav';
    if (!sherpa.writeWave(
      filename: path,
      samples: samples,
      sampleRate: sampleRate,
    )) {
      throw Exception('Failed to write WAV file.');
    }

    return path;
  }

  @override
  void dispose() {
    _tts?.free();
    _tts = null;
  }

  /// If model.onnx doesn't exist, find any .onnx file in [modelPath]
  /// and link (or copy) it to model.onnx.
  ///
  /// Uses Dart's native symlink support with a copy fallback, so it works
  /// cross-platform (the old `ln -sf` shell command is Unix-only and fails
  /// when the app runs as a native Windows process).
  static Future<void> _ensureModelOnnx(String modelPath) async {
    final modelFile = File('$modelPath/model.onnx');
    if (modelFile.existsSync()) return;

    final dir = Directory(modelPath);
    if (!dir.existsSync()) return;

    final onnxFiles = dir
        .listSync()
        .where((e) => e is File && e.path.endsWith('.onnx'))
        .toList();
    if (onnxFiles.isEmpty) return;

    final onnxPath = onnxFiles.first.path;

    // Try a symlink first (works on Windows with Developer Mode, and on
    // Linux/macOS). Fall back to copying the file.
    var linked = false;
    try {
      final link = Link('$modelPath/model.onnx');
      if (link.existsSync()) await link.delete();
      await link.create(onnxPath);
      linked = true;
    } catch (_) {}

    if (!linked) {
      try {
        await File(onnxPath).copy('$modelPath/model.onnx');
      } catch (_) {}
    }
  }
}
