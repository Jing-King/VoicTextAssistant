import 'dart:typed_data';

import '../models/tts_voice.dart';

/// Abstract contract for text-to-speech providers.
///
/// Implementations manage engine lifecycle and convert text to audio samples.
/// The UI layer consumes this interface without knowledge of the underlying
/// engine (sherpa-onnx, system voices, cloud API, etc.).
abstract class TtsProvider {
  /// Provider display name shown in the engine selector.
  String get name;

  /// Whether the engine is loaded and ready to synthesize.
  bool get isInitialized;

  /// Currently selected voice index, or null if no voice is selected.
  int? get currentVoiceId;

  /// Whether this provider plays audio directly (no samples/WAV needed).
  /// Direct-playback engines (e.g. system TTS via flutter_tts) handle their
  /// own audio output and return empty samples from [speak].
  bool get isDirectPlayback => false;

  /// Whether this provider can render audio to a file for export. Sample-based
  /// providers can (via [speak] + [writeToWav]); direct-playback providers can
  /// only if they override [renderChunksToWav].
  bool get canExport => !isDirectPlayback;

  /// Render [chunks] to sequential 16-bit mono PCM WAV files at the paths
  /// supplied in [outPaths]. Reports 1-based chunk completion via [onProgress].
  ///
  /// Only implemented by direct-playback providers that expose an out-of-band
  /// rendering path (e.g. [SystemTtsProvider] on Windows uses SAPI). Sample-
  /// based providers should keep using [speak] + [writeToWav] instead.
  ///
  /// Implementations must honor cancellation cooperatively: register a
  /// cancel-callback in [onCancel] that the caller can invoke to abort.
  Future<void> renderChunksToWav({
    required List<String> chunks,
    required List<String> outPaths,
    required void Function(int done) onProgress,
    required void Function(void Function() cancel) onCancel,
  }) async {
    throw UnsupportedError('$name does not support chunked WAV rendering.');
  }

  /// Load the engine and prepare for synthesis.
  /// [modelPath] — directory containing model files (model.onnx, voices.bin,
  /// tokens.txt, espeak-ng-data/). Ignored by providers that need no model.
  Future<void> initialize({required String modelPath});

  /// Synthesize [text] into audio samples.
  /// Returns the raw PCM samples and sample rate.
  /// May throw if the engine is not initialized.
  Future<({List<double> samples, int sampleRate})> speak(String text);

  /// Halt any in-progress synthesis. Safe to call when idle.
  void stop();

  /// List voices supported by this provider.
  List<TtsVoice> getVoices();

  /// Set the speech rate. Range 0.5–2.0.
  void setSpeed(double speed);

  /// Select the active voice by its index.
  void setVoice(int id);

  /// Release native resources. Must be called before app termination.
  void dispose();

  /// Write PCM samples to a temporary WAV file.
  /// Only supported by sample-based engines (sherpa-onnx).
  Future<String> writeToWav(Float32List samples, int sampleRate) async {
    throw UnsupportedError('$name does not support WAV output.');
  }
}
