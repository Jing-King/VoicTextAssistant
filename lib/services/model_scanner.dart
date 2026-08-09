import 'dart:io';

import '../models/tts_voice.dart';
import '../providers/sherpa_tts_provider.dart';

/// Information about a discovered model directory.
class ModelInfo {
  final String path;
  final String name;
  final String type;
  final List<TtsVoice> voices;

  const ModelInfo({
    required this.path,
    required this.name,
    required this.type,
    required this.voices,
  });
}

/// Scans a base directory for TTS model subdirectories.
class ModelScanner {
  static List<ModelInfo> scan(String basePath) {
    final dir = Directory(basePath);
    if (!dir.existsSync()) return [];

    final models = <ModelInfo>[];

    for (final entry in dir.listSync()) {
      if (entry is! Directory) continue;

      final onnxFiles = Directory(entry.path)
          .listSync()
          .where((e) => e is File && e.path.endsWith('.onnx'))
          .toList();
      final tokensFile = File('${entry.path}/tokens.txt');
      final dataDir = Directory('${entry.path}/espeak-ng-data');

      if (onnxFiles.isEmpty ||
          !tokensFile.existsSync() ||
          !dataDir.existsSync()) {
        continue;
      }

      final hasVoicesBin = File('${entry.path}/voices.bin').existsSync();
      final type = hasVoicesBin ? 'kokoro' : 'vits';
      final dirName = _basename(entry.path);

      if (type == 'kokoro') {
        models.add(ModelInfo(
          path: entry.path,
          name: 'Kokoro',
          type: type,
          voices: SherpaTtsProvider.kokoroVoices,
        ));
      } else {
        final voiceName = _voiceNameFromDir(dirName);
        models.add(ModelInfo(
          path: entry.path,
          name: modelDisplayName(dirName, type),
          type: type,
          voices: [TtsVoice(id: 0, name: voiceName)],
        ));
      }
    }

    return models;
  }

  static String _basename(String path) {
    return path.split(RegExp(r'[/\\]')).last;
  }

  static String _voiceNameFromDir(String dirName) {
    final parts = dirName.split('-');
    if (parts.length >= 2) {
      return parts.skip(1).join('-');
    }
    return dirName;
  }

  static String modelDisplayName(String dirName, String type) {
    if (type == 'kokoro') return 'Kokoro';

    var name = dirName
        .replaceAll('vits-piper-', '')
        .replaceAll('vits-', '')
        .replaceAll('matcha-', '')
        .replaceAll('kokoro-', '');

    final qualityMatch =
        RegExp(r'-(low|medium|high|int8|fp16)$').firstMatch(name);
    final quality = qualityMatch?.group(1);
    if (quality != null) {
      name = name.substring(0, qualityMatch!.start);
    }

    const accentMap = {
      'en_US': 'US',
      'en_GB': 'UK',
      'en-AU': 'AU',
    };

    String accent = '';
    for (final entry in accentMap.entries) {
      if (name.startsWith(entry.key)) {
        accent = entry.value;
        name = name.substring(entry.key.length);
        name = name.replaceFirst(RegExp(r'^[_-]'), '');
        break;
      }
    }

    final words = name
        .replaceAll('_', ' ')
        .replaceAll('-', ' ')
        .split(' ')
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');

    final parts = <String>[];
    if (accent.isNotEmpty) parts.add(accent);
    if (words.isNotEmpty) parts.add(words);
    final label = parts.join(': ');

    if (quality != null && quality != 'fp16' && quality != 'int8') {
      return '$label ($quality)';
    }
    return label;
  }
}
