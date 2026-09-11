import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

/// Service for importing model directories and archives into the app's
/// models folder.
class ModelImporter {
  /// Open a picker for folders or archive files.
  /// Returns the selected path, or null if the user cancels.
  static Future<String?> pick({BuildContext? context}) async {
    if (context != null && context.mounted) {
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Import TTS Model'),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'folder'),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.folder_open),
                    SizedBox(width: 12),
                    Text('Folder (already extracted)'),
                  ],
                ),
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'archive'),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.archive_outlined),
                    SizedBox(width: 12),
                    Text('Archive (.tar.bz2, .tar.gz, .zip)'),
                  ],
                ),
              ),
            ),
            const Divider(),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'download'),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(Icons.download, color: Colors.blue),
                    SizedBox(width: 12),
                    Text('Download Voices (GitHub / Hugging Face)...'),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

      if (choice == 'folder') {
        return await pickDirectory();
      } else if (choice == 'archive') {
        return await pickArchive();
      } else if (choice == 'download') {
        return 'download';
      }
      return null;
    }

    // Direct fallback if no context: try folder first, then archive
    final dir = await pickDirectory();
    if (dir != null) return dir;
    return await pickArchive();
  }

  /// Open a folder picker dialog.
  static Future<String?> pickDirectory() async {
    try {
      final dir = await getDirectoryPath();
      if (dir != null) return dir;
    } catch (_) {}

    if (Platform.isLinux) {
      try {
        final result = await Process.run('zenity', [
          '--file-selection',
          '--directory',
          '--title=Select a model folder',
        ]);
        if (result.exitCode == 0) {
          return (result.stdout as String).trim();
        }
      } catch (_) {}
    }
    return null;
  }

  /// Open an archive file picker dialog.
  static Future<String?> pickArchive() async {
    try {
      const group = XTypeGroup(
        label: 'Archives',
        extensions: ['tar.bz2', 'tar.gz', 'tgz', 'tar', 'zip'],
      );
      final file = await openFile(acceptedTypeGroups: [group]);
      if (file != null) return file.path;
    } catch (_) {}

    if (Platform.isLinux) {
      try {
        final result = await Process.run('zenity', [
          '--file-selection',
          '--title=Select a model archive',
          '--file-filter=Archives (*.tar.bz2 *.tar.gz *.tar *.zip) | *.tar.bz2 *.tar.gz *.tar *.zip',
        ]);
        if (result.exitCode == 0) {
          return (result.stdout as String).trim();
        }
      } catch (_) {}
    }
    return null;
  }

  /// Import a folder or archive into [modelsDir].
  /// Returns the name of the resulting model directory.
  static Future<String> import(String sourcePath, String modelsDir) async {
    if (Directory(sourcePath).existsSync()) {
      return _importFolder(sourcePath, modelsDir);
    } else if (File(sourcePath).existsSync()) {
      return _importArchive(sourcePath, modelsDir);
    }
    throw Exception('Not a valid file or directory: $sourcePath');
  }

  static Future<String> _importFolder(
    String sourceDir,
    String modelsDir,
  ) async {
    final name = sourceDir.split(RegExp(r'[/\\]')).last;
    final dest = '$modelsDir/$name';

    if (Directory(dest).existsSync()) {
      await Directory(dest).delete(recursive: true);
    }

    await _copyDirectory(Directory(sourceDir), Directory(dest));
    await _ensureModelOnnx(dest);
    return name;
  }

  static Future<String> _importArchive(
    String archivePath,
    String modelsDir,
  ) async {
    // Extract the archive into models/.
    await Directory(modelsDir).create(recursive: true);

    final bytes = await File(archivePath).readAsBytes();
    final Archive archive;
    if (archivePath.endsWith('.zip')) {
      archive = ZipDecoder().decodeBytes(bytes);
    } else if (archivePath.endsWith('.tar.bz2')) {
      final decompressed = BZip2Decoder().decodeBytes(bytes);
      archive = TarDecoder().decodeBytes(decompressed);
    } else if (archivePath.endsWith('.tar.gz') || archivePath.endsWith('.tgz')) {
      final decompressed = GZipDecoder().decodeBytes(bytes);
      archive = TarDecoder().decodeBytes(decompressed);
    } else if (archivePath.endsWith('.tar')) {
      archive = TarDecoder().decodeBytes(bytes);
    } else {
      throw Exception('Unsupported archive format: $archivePath');
    }

    await extractArchiveToDisk(archive, modelsDir);

    // Figure out what directory was created. Look for a subdirectory
    // containing an .onnx file.
    final modelsDirObj = Directory(modelsDir);
    String? extractedName;

    await for (final entry in modelsDirObj.list()) {
      if (entry is Directory) {
        final onnxFiles = Directory(entry.path)
            .listSync()
            .where((e) => e is File && e.path.endsWith('.onnx'))
            .toList();
        if (onnxFiles.isNotEmpty) {
          extractedName = entry.path.split(RegExp(r'[/\\]')).last;
          break;
        }
      }
    }

    // Fallback: if the archive extracted files directly (no subfolder),
    // check if model.onnx is now in modelsDir itself.
    if (extractedName == null) {
      if (File('$modelsDir/model.onnx').existsSync()) {
        final baseName = archivePath
            .split(RegExp(r'[/\\]'))
            .last
            .replaceAll('.tar.bz2', '')
            .replaceAll('.tar.gz', '')
            .replaceAll('.tgz', '')
            .replaceAll('.tar', '')
            .replaceAll('.zip', '');
        final wrapperDir = '$modelsDir/$baseName';
        await Directory(wrapperDir).create(recursive: true);

        await for (final entry in modelsDirObj.list()) {
          if (entry.path == wrapperDir) continue;
          final name = entry.path.split(RegExp(r'[/\\]')).last;
          if (entry is File) {
            await entry.rename('$wrapperDir/$name');
          } else if (entry is Directory) {
            await entry.rename('$wrapperDir/$name');
          }
        }
        extractedName = baseName;
      }
    }

    if (extractedName == null) {
      throw Exception('No model directory found after extraction.');
    }

    final extractedDir = '$modelsDir/$extractedName';
    await _ensureModelOnnx(extractedDir);

    return extractedName;
  }

  static Future<void> _ensureModelOnnx(String dirPath) async {
    final modelOnnx = File('$dirPath/model.onnx');
    if (modelOnnx.existsSync()) return;

    final onnxFiles = Directory(dirPath)
        .listSync()
        .where((e) => e is File && e.path.endsWith('.onnx'))
        .toList();

    if (onnxFiles.isNotEmpty) {
      final onnxPath = onnxFiles.first.path;
      final targetPath = '$dirPath/model.onnx';

      bool linked = false;
      try {
        final link = Link(targetPath);
        if (await link.exists()) await link.delete();
        await link.create(onnxPath);
        linked = true;
      } catch (_) {}

      if (!linked) {
        try {
          await File(onnxPath).copy(targetPath);
        } catch (e) {
          throw Exception('Failed to create model.onnx: $e');
        }
      }
    }
  }

  static Future<void> _copyDirectory(
    Directory source,
    Directory destination,
  ) async {
    await destination.create(recursive: true);

    await for (final entity in source.list()) {
      final basename = entity.path.split(RegExp(r'[/\\]')).last;
      final targetPath = '${destination.path}/$basename';

      if (entity is Directory) {
        await _copyDirectory(entity, Directory(targetPath));
      } else if (entity is File) {
        await entity.copy(targetPath);
      }
    }
  }
}
