import 'package:flutter/foundation.dart';

import '../models/tts_voice.dart';
import '../services/model_scanner.dart';
import '../services/prefs_service.dart';
import 'sherpa_tts_provider.dart';
import 'tts_provider.dart';

/// Application-level state for TTS operations.
///
/// Owns the active [TtsProvider], scanned model list, and exposes
/// observable state for the UI. Persists model/voice/speed preferences.
class TtsState extends ChangeNotifier {
  SherpaTtsProvider? _provider;
  String _inputText = '';
  String _status = '';
  double _speed = 1.0;
  int _selectedVoiceIndex = 0;
  int _selectedModelIndex = -1;
  bool _isSpeaking = false;
  List<ModelInfo> _models = [];
  String _modelsPath = 'models';

  TtsState() {
    _speed = PrefsService.speed;
  }

  SherpaTtsProvider? get provider => _provider;
  String get inputText => _inputText;
  String get status => _status;
  double get speed => _speed;
  int get selectedVoiceIndex => _selectedVoiceIndex;
  int get selectedModelIndex => _selectedModelIndex;
  bool get isSpeaking => _isSpeaking;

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

    _provider?.dispose();
    _provider = SherpaTtsProvider();

    final model = _models[_selectedModelIndex];
    _status = 'Loading ${model.name}...';
    notifyListeners();

    try {
      if (model.type == 'kokoro') {
        await _provider!.initializeKokoro(modelPath: model.path);
      } else {
        await _provider!.initializeVits(
          modelPath: model.path,
          voiceName: model.voices.first.name,
        );
      }

      // Restore saved voice index.
      final savedVoice = PrefsService.selectedVoiceIndex;
      if (savedVoice != null &&
          savedVoice < _provider!.getVoices().length) {
        _selectedVoiceIndex = savedVoice;
        _provider!.setVoice(savedVoice);
      }

      // Apply saved speed.
      _provider!.setSpeed(_speed);

      _status = 'Ready';
    } catch (e) {
      _status = 'Error: $e';
    }
    notifyListeners();
  }

  /// Switch to model at [index] and load it.
  Future<void> selectModel(int index) async {
    if (index == _selectedModelIndex) return;
    _selectedModelIndex = index;
    PrefsService.selectedModelIndex = index;
    await loadSelectedModel();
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

  /// Stop playback and synthesis.
  void stop() {
    _provider?.stop();
    _isSpeaking = false;
    _status = 'Stopped.';
    notifyListeners();
  }

  /// Select a voice by index.
  void selectVoice(int index) {
    _selectedVoiceIndex = index;
    _provider?.setVoice(index);
    PrefsService.selectedVoiceIndex = index;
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
