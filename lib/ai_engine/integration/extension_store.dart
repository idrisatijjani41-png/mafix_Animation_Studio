import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../extension/extension_bundle.dart';

/// Stores AI-only metadata separately from the legacy .mafix project JSON.
/// This keeps older project readers backward compatible.
class StudioExtensionStore {
  Future<Directory> _directory() async {
    final root = await getApplicationDocumentsDirectory();
    final directory = Directory('${root.path}/mafix_ai_extensions');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<File> _fileFor(String projectId) async {
    final safeId = projectId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final directory = await _directory();
    return File('${directory.path}/$safeId.ai-extension.json');
  }

  Future<StudioExtensionBundle?> load(String projectId) async {
    final file = await _fileFor(projectId);
    if (!await file.exists()) return null;
    try {
      return StudioExtensionBundle.decode(await file.readAsString());
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<void> save(String projectId, StudioExtensionBundle bundle) async {
    final file = await _fileFor(projectId);
    final temporary = File('${file.path}.tmp');
    final backup = File('${file.path}.bak');
    await temporary.writeAsString(bundle.encode(), flush: true);
    if (await backup.exists()) await backup.delete();
    final existed = await file.exists();
    if (existed) await file.rename(backup.path);
    try {
      await temporary.rename(file.path);
      if (await backup.exists()) await backup.delete();
    } catch (_) {
      if (existed && await backup.exists() && !await file.exists()) {
        await backup.rename(file.path);
      }
      rethrow;
    }
  }

  Future<void> delete(String projectId) async {
    final file = await _fileFor(projectId);
    if (await file.exists()) await file.delete();
  }
}
