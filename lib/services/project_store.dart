import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models/studio_project.dart';

class ProjectStore {
  Future<Directory> _directory() async {
    final root = await getApplicationDocumentsDirectory();
    final dir = Directory('${root.path}/mafix_projects');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<List<StudioProject>> listProjects() async {
    final dir = await _directory();
    final projects = <StudioProject>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File || !entity.path.endsWith('.mafix')) continue;
      try {
        projects.add(StudioProject.decode(await entity.readAsString()));
      } on FormatException {
        // Ignore damaged JSON without blocking access to other projects.
      } on TypeError {
        // Ignore incompatible project versions without crashing the library.
      }
    }
    projects.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return projects;
  }

  Future<void> save(StudioProject project) async {
    final dir = await _directory();
    project.updatedAt = DateTime.now();
    final safeName = project.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/$safeName.mafix');
    final temporary = File('${file.path}.tmp');
    final backup = File('${file.path}.bak');
    await temporary.writeAsString(jsonEncode(project.toJson()), flush: true);
    if (await backup.exists()) await backup.delete();
    final hadOriginal = await file.exists();
    if (hadOriginal) await file.rename(backup.path);
    try {
      await temporary.rename(file.path);
      if (await backup.exists()) await backup.delete();
    } catch (_) {
      if (hadOriginal && await backup.exists() && !(await file.exists())) {
        await backup.rename(file.path);
      }
      rethrow;
    }
  }

  Future<void> delete(String id) async {
    final dir = await _directory();
    final safeName = id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/$safeName.mafix');
    if (await file.exists()) await file.delete();
  }
}
