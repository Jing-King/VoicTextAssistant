import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/tts_voice.dart';
import '../services/text_sanitizer.dart';
import '../services/wav_writer.dart';
import 'tts_provider.dart';

/// TTS provider backed by the Google Cloud Text-to-Speech REST API.
///
/// Synthesizes text via `texttospeech.googleapis.com` using a user-supplied
/// API key, returning LINEAR16 PCM that is decoded to samples and played
/// through the normal sample-based path.
class GoogleTtsProvider extends TtsProvider {
  static const String _endpoint =
      'https://texttospeech.googleapis.com/v1/text:synthesize';

  String? _apiKey;
  double _speed = 1.0;
  int _currentVoiceId = 0;
  bool _initialized = false;
  bool _stopped = false;
  String? _tempDir;

  /// Curated list of the most common Neural2 voices. The full catalog is
  /// available from the `voices:list` endpoint; these cover the popular
  /// English voices.
  static const List<TtsVoice> googleVoices = <TtsVoice>[
    TtsVoice(id: 0, name: 'en-US-Neural2-A', language: 'en-US'),
    TtsVoice(id: 1, name: 'en-US-Neural2-C', language: 'en-US'),
    TtsVoice(id: 2, name: 'en-US-Neural2-D', language: 'en-US'),
    TtsVoice(id: 3, name: 'en-US-Neural2-F', language: 'en-US'),
    TtsVoice(id: 4, name: 'en-US-Neural2-G', language: 'en-US'),
    TtsVoice(id: 5, name: 'en-US-Neural2-H', language: 'en-US'),
    TtsVoice(id: 6, name: 'en-US-Neural2-I', language: 'en-US'),
    TtsVoice(id: 7, name: 'en-US-Neural2-J', language: 'en-US'),
    TtsVoice(id: 8, name: 'en-US-Neural2-K', language: 'en-US'),
    TtsVoice(id: 9, name: 'en-US-Neural2-L', language: 'en-US'),
    TtsVoice(id: 10, name: 'en-GB-Neural2-A', language: 'en-GB'),
    TtsVoice(id: 11, name: 'en-GB-Neural2-B', language: 'en-GB'),
    TtsVoice(id: 12, name: 'en-GB-Neural2-C', language: 'en-GB'),
    TtsVoice(id: 13, name: 'en-GB-Neural2-D', language: 'en-GB'),
    TtsVoice(id: 14, name: 'en-GB-Neural2-F', language: 'en-GB'),
    TtsVoice(id: 15, name: 'en-AU-Neural2-A', language: 'en-AU'),
    TtsVoice(id: 16, name: 'en-AU-Neural2-B', language: 'en-AU'),
    TtsVoice(id: 17, name: 'en-AU-Neural2-C', language: 'en-AU'),
    TtsVoice(id: 18, name: 'en-AU-Neural2-D', language: 'en-AU'),
  ];

  @override
  String get name => 'Google Cloud';

  @override
  bool get isInitialized => _initialized;

  @override
  int? get currentVoiceId => _currentVoiceId;

  /// Set the API key. The provider is only "initialized" once a non-empty key
  /// is present.
  void setApiKey(String key) {
    _apiKey = key.trim();
    _initialized = _apiKey!.isNotEmpty;
  }

  @override
  Future<void> initialize({required String modelPath}) async {
    // modelPath is unused — the voice list is fixed and synthesis is remote.
    _tempDir = (await getTemporaryDirectory()).path;
    _initialized = _apiKey != null && _apiKey!.isNotEmpty;
  }

  @override
  Future<({List<double> samples, int sampleRate})> speak(String text) async {
    if (_apiKey == null || _apiKey!.isEmpty) {
      throw StateError('Google Cloud API key not set.');
    }

    _stopped = false;
    const sampleRate = 24000;
    final voice = googleVoices[_currentVoiceId];
    final cleaned = TextSanitizer.smart(text);

    final body = <String, dynamic>{
      'input': {'text': cleaned},
      'voice': {'languageCode': voice.language, 'name': voice.name},
      'audioConfig': {
        'audioEncoding': 'LINEAR16',
        'sampleRateHertz': sampleRate,
        'speakingRate': _speed,
      },
    };

    final uri = Uri.parse('$_endpoint?key=${Uri.encodeQueryComponent(_apiKey!)}');
    final response = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );

    if (_stopped) {
      return (samples: <double>[], sampleRate: sampleRate);
    }

    if (response.statusCode != 200) {
      throw Exception(_formatError(response.statusCode, response.body));
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final audioContent = data['audioContent'] as String;
    final pcm = base64Decode(audioContent);
    return (samples: _pcm16ToDoubles(pcm), sampleRate: sampleRate);
  }

  @override
  void stop() {
    _stopped = true;
  }

  @override
  List<TtsVoice> getVoices() => googleVoices;

  @override
  void setSpeed(double speed) {
    _speed = speed.clamp(0.5, 2.0);
  }

  @override
  void setVoice(int id) {
    _currentVoiceId = id;
  }

  @override
  Future<String> writeToWav(Float32List samples, int sampleRate) async {
    if (_tempDir == null) {
      throw StateError('Provider not initialized.');
    }
    final path = '$_tempDir/tts_output.wav';
    WavWriter.write(path, samples, sampleRate);
    return path;
  }

  @override
  void dispose() {
    _stopped = true;
  }

  static List<double> _pcm16ToDoubles(Uint8List bytes) {
    final bd = ByteData.sublistView(bytes);
    final samples = <double>[];
    for (var i = 0; i + 1 < bd.lengthInBytes; i += 2) {
      samples.add(bd.getInt16(i, Endian.little) / 32768.0);
    }
    return samples;
  }

  static String _formatError(int status, String body) {
    var message = 'HTTP $status';
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final error = data['error'] as Map<String, dynamic>?;
      if (error != null && error['message'] is String) {
        message = error['message'] as String;
      }
    } catch (_) {
      // Keep the raw status if the body isn't JSON.
    }
    return 'Google TTS error: $message';
  }
}
