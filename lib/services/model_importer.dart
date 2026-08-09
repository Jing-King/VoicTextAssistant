import 'dart:io';

/// Service for importing model directories and archives into the app's
/// models folder.
class ModelImporter {
  /// Open a native picker for folders or archive files.
  /// Returns the selected path, or null if the user cancels.
  static Future<String?> pick() async {
    try {
      // First try a file picker that accepts archives and directories.
      // zenity can't do both in one dialog, so start with a question.
      final choice = await Process.run('zenity', [
        '--list',
        '--title=Import model',
        '--text=Choose import type:',
        '--column=Type',
        'Folder (already extracted)',
        'Archive (.tar.bz2, .tar.gz, .zip)',
        '--width=400',
        '--height=160',
      ]);
      if (choice.exitCode != 0) return null;

      final selection = (choice.stdout as String).trim();

      if (selection.contains('Folder')) {
        final result = await Process.run('zenity', [
          '--file-selection',
          '--directory',
          '--title=Select a model folder',
        ]);
        if (result.exitCode == 0) {
          return (result.stdout as String).trim();
        }
      } else if (selection.contains('Archive')) {
        final result = await Process.run('zenity', [
          '--file-selection',
          '--title=Select a model archive',
          '--file-filter=Archives (*.tar.bz2 *.tar.gz *.tar *.zip) | *.tar.bz2 *.tar.gz *.tar *.zip',
        ]);
        if (result.exitCode == 0) {
          return (result.stdout as String).trim();
        }
      }
    } catch (_) {
      // Fallback: just do a folder picker.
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
    return name;
  }

  static Future<String> _importArchive(
    String archivePath,
    String modelsDir,
  ) async {
    // Extract the archive into models/.
    await Directory(modelsDir).create(recursive: true);

    if (archivePath.endsWith('.tar.bz2')) {
      await Process.run('tar', ['xjf', archivePath, '-C', modelsDir]);
    } else if (archivePath.endsWith('.tar.gz') || archivePath.endsWith('.tgz')) {
      await Process.run('tar', ['xzf', archivePath, '-C', modelsDir]);
    } else if (archivePath.endsWith('.tar')) {
      await Process.run('tar', ['xf', archivePath, '-C', modelsDir]);
    } else if (archivePath.endsWith('.zip')) {
      await Process.run('unzip', ['-o', archivePath, '-d', modelsDir]);
    } else {
      throw Exception('Unsupported archive format: $archivePath');
    }

    // Figure out what directory was created. Look for a subdirectory
    // containing model.onnx (the most recently created one).
    final modelsDirObj = Directory(modelsDir);
    String? extractedName;

    await for (final entry in modelsDirObj.list()) {
      if (entry is Directory) {
        // Accept any .onnx file or model.onnx.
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
        // The archive was flat; wrap it in a named directory.
        final baseName = archivePath
            .split(RegExp(r'[/\\]'))
            .last
            .replaceAll('.tar.bz2', '')
            .replaceAll('.tar.gz', '')
            .replaceAll('.tgz', '')
            .replaceAll('.tar', '')
            .replaceAll('.zip', '');
        final wrapperDir = '$modelsDir/$baseName';
        await Directory(wrapperDir).create();

        await for (final entry in modelsDirObj.list()) {
          if (entry is File && entry.path != wrapperDir) {
            final name = entry.path.split(RegExp(r'[/\\]')).last;
            await entry.rename('$wrapperDir/$name');
          } else if (entry is Directory && entry.path != wrapperDir) {
            final name = entry.path.split(RegExp(r'[/\\]')).last;
            await entry.rename('$wrapperDir/$name');
          }
        }
        extractedName = baseName;
      }
    }

    if (extractedName == null) {
      throw Exception('No model directory found after extraction.');
    }

    // If the extracted onnx file has a custom name, symlink it to model.onnx.
    final extractedDir = '$modelsDir/$extractedName';
    if (!File('$extractedDir/model.onnx').existsSync()) {
      final onnxFiles =
          Directory(extractedDir)
              .listSync()
              .where((e) => e is File && e.path.endsWith('.onnx'))
              .toList();
      if (onnxFiles.isNotEmpty) {
        final onnxName = onnxFiles.first.path.split(RegExp(r'[/\\]')).last;
        // Use shell ln — Dart's Link.create() can fail silently.
        final result = await Process.run(
          'ln', ['-sf', onnxName, 'model.onnx'],
          workingDirectory: extractedDir,
        );
        if (result.exitCode != 0) {
          throw Exception('Failed to create model.onnx symlink: ${result.stderr}');
        }
      }
    }

    return extractedName;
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
