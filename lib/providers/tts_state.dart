import 'package:flutter/foundation.dart';

import '../models/tts_voice.dart';
import '../services/model_scanner.dart';
import '../services/prefs_service.dart';
import 'google_tts_provider.dart';
import 'sherpa_tts_provider.dart';
import 'system_tts_provider.dart';
import 'tts_provider.dart';

/// Application-level state for TTS operations.
///
/// Owns the active [TtsProvider], scanned model list, and exposes
/// observable state for the UI. Persists model/voice/speed preferences.
class TtsState extends ChangeNotifier {
  TtsProvider? _provider;
  String _inputText = '';
  String _status = '';
  double _speed = 1.0;
  int _selectedVoiceIndex = 0;
  int _selectedModelIndex = -1;
  bool _isSpeaking = false;
  bool _useSystemVoice = false;
  bool _useGoogle = false;
  List<ModelInfo> _models = [];
  String _modelsPath = 'models';
  final List<VoidCallback> _stopListeners = [];

  TtsState() {
    _speed = PrefsService.speed;
  }

  TtsProvider? get provider => _provider;
  String get inputText => _inputText;
  String get status => _status;
  double get speed => _speed;
  int get selectedVoiceIndex => _selectedVoiceIndex;
  int get selectedModelIndex => _selectedModelIndex;
  bool get isSpeaking => _isSpeaking;
  bool get useSystemVoice => _useSystemVoice;
  bool get useGoogle => _useGoogle;
  String? get googleApiKey => PrefsService.googleApiKey;

  bool get isInitialized => _provider?.isInitialized ?? false;
  List<ModelInfo> get models => _models;

  List<TtsVoice> get voices {
    if (_provider?.isInitialized == true) {
      return _provider!.getVoices();
    }
    return [];
  }

  set inputText(String value) {
    _inputText = value;
    notifyListeners();
  }

  /// Scan for model directories under [modelsPath], or re-scan the last-used
  /// path if called without arguments.
  void scanModels({String? modelsPath}) {
    _modelsPath = modelsPath ?? _modelsPath;
    _models = ModelScanner.scan(_modelsPath);

    // Restore last model if it still exists.
    final lastIndex = PrefsService.selectedModelIndex;
    if (lastIndex != null && lastIndex < _models.length) {
      _selectedModelIndex = lastIndex;
    } else if (_models.isNotEmpty) {
      _selectedModelIndex = 0;
    } else {
      _selectedModelIndex = -1;
    }
    notifyListeners();
  }

  /// Load the model at [_selectedModelIndex].
  Future<void> loadSelectedModel() async {
    if (_selectedModelIndex < 0 || _selectedModelIndex >= _models.length) {
      return;
    }

    _useSystemVoice = false;
    _useGoogle = false;
    PrefsService.useSystemVoice = false;
    PrefsService.useGoogle = false;
    _provider?.dispose();
    final sherpa = SherpaTtsProvider();
    _provider = sherpa;

    final model = _models[_selectedModelIndex];
    _status = 'Loading ${model.name}...';
    notifyListeners();

    try {
      if (model.type == 'kokoro') {
        await sherpa.initializeKokoro(modelPath: model.path);
      } else {
        await sherpa.initializeVits(
          modelPath: model.path,
          voiceName: model.voices.first.name,
        );
      }

      // Restore saved voice index.
      _selectedVoiceIndex = 0;
      final savedVoice = PrefsService.selectedVoiceIndex;
      if (savedVoice != null && savedVoice < sherpa.getVoices().length) {
        _selectedVoiceIndex = savedVoice;
        sherpa.setVoice(savedVoice);
      }

      // Apply saved speed.
      sherpa.setSpeed(_speed);

      _status = 'Ready';
    } catch (e) {
      _status = 'Error: $e';
    }
    notifyListeners();
  }

  /// Switch to the OS's built-in voices (no model download required).
  Future<void> useSystemVoices() async {
    _useSystemVoice = true;
    _useGoogle = false;
    PrefsService.useSystemVoice = true;
    PrefsService.useGoogle = false;
    _provider?.dispose();

    final sp = SystemTtsProvider();
    _provider = sp;
    _status = 'Loading system voices...';
    notifyListeners();

    try {
      await sp.initialize(modelPath: '');
      sp.onComplete = () {
        _isSpeaking = false;
        _status = 'Ready';
        notifyListeners();
      };
      sp.setSpeed(_speed);
      // Restore the last-selected system voice.
      _selectedVoiceIndex = 0;
      final savedVoice = PrefsService.selectedSystemVoiceIndex;
      if (savedVoice != null && savedVoice < sp.getVoices().length) {
        _selectedVoiceIndex = savedVoice;
        sp.setVoice(savedVoice);
      }
      _status = 'Ready';
    } catch (e) {
      _status = 'Error: $e';
    }
    notifyListeners();
  }

  /// Switch to model at [index] and load it.
  Future<void> selectModel(int index) async {
    if (index == _selectedModelIndex && !_useSystemVoice && !_useGoogle) return;
    _selectedModelIndex = index;
    PrefsService.selectedModelIndex = index;
    await loadSelectedModel();
  }

  /// Switch to Google Cloud TTS. [apiKey] is saved if provided.
  Future<void> useGoogleVoices({String? apiKey}) async {
    _useGoogle = true;
    _useSystemVoice = false;
    PrefsService.useGoogle = true;
    PrefsService.useSystemVoice = false;
    if (apiKey != null && apiKey.isNotEmpty) {
      PrefsService.googleApiKey = apiKey;
    }
    _provider?.dispose();

    final gp = GoogleTtsProvider();
    gp.setApiKey(PrefsService.googleApiKey ?? '');
    _provider = gp;
    _status = gp.isInitialized ? 'Loading Google voices...' : 'Google API key required';
    notifyListeners();

    try {
      await gp.initialize(modelPath: '');
      gp.setSpeed(_speed);
      // Restore the last-selected Google voice.
      _selectedVoiceIndex = 0;
      final savedVoice = PrefsService.selectedGoogleVoiceIndex;
      if (savedVoice != null && savedVoice < gp.getVoices().length) {
        _selectedVoiceIndex = savedVoice;
        gp.setVoice(savedVoice);
      }
      _status = gp.isInitialized ? 'Ready' : 'Google API key required';
    } catch (e) {
      _status = 'Error: $e';
    }
    notifyListeners();
  }

  /// Manually set speaking state (used by UI when bypassing state.speak).
  void setSpeaking(bool speaking) {
    _isSpeaking = speaking;
    _status = speaking ? 'Speaking...' : 'Ready';
    notifyListeners();
  }

  /// Begin speaking the text from the input field.
  Future<String?> speak(String text) async {
    if (_provider == null || !_provider!.isInitialized) {
      _status = 'Engine not initialized.';
      notifyListeners();
      return null;
    }

    _isSpeaking = true;
    _status = 'Speaking...';
    notifyListeners();
    try {
      final audio = await _provider!.speak(text);
      _isSpeaking = false;
      _status = 'Ready';
      notifyListeners();
      return audio.samples.isNotEmpty ? null : null;
    } catch (e) {
      _isSpeaking = false;
      _status = 'Error: $e';
      notifyListeners();
      return null;
    }
  }

  /// Triggered by the global hotkey: read highlighted text and speak it.
  Future<void> speakFromClipboard(String text) async {
    if (text.isEmpty) return;
    _status = 'Speaking clipboard text...';
    notifyListeners();
    await speak(text);
  }

  /// Register a callback invoked whenever playback is stopped (hotkey, tray
  /// Stop, or the UI Stop button). Used to stop audio players and streamers
  /// that live outside this class.
  void addStopListener(VoidCallback callback) => _stopListeners.add(callback);

  void removeStopListener(VoidCallback callback) =>
      _stopListeners.remove(callback);

  /// Stop playback and synthesis.
  void stop() {
    _provider?.stop();
    for (final cb in List.of(_stopListeners)) {
      cb();
    }
    _isSpeaking = false;
    _status = 'Stopped.';
    notifyListeners();
  }

  /// Select a voice by index.
  void selectVoice(int index) {
    _selectedVoiceIndex = index;
    _provider?.setVoice(index);
    if (_useSystemVoice) {
      PrefsService.selectedSystemVoiceIndex = index;
    } else if (_useGoogle) {
      PrefsService.selectedGoogleVoiceIndex = index;
    } else {
      PrefsService.selectedVoiceIndex = index;
    }
    notifyListeners();
  }

  /// Adjust speech rate.
  void setSpeed(double speed) {
    _speed = speed.clamp(0.5, 2.0);
    _provider?.setSpeed(_speed);
    PrefsService.speed = _speed;
    notifyListeners();
  }

  @override
  void dispose() {
    _provider?.dispose();
    super.dispose();
  }
}
