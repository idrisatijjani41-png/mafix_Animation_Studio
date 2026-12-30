import '../../models/studio_project.dart';
import '../commands/command.dart';
import '../commands/runtime.dart';
import '../extension/selection_state.dart';
import '../extension/visual_effects.dart';

/// Executes only commands that map to the current StudioProject data model.
/// It does not depend on, or modify, the editor widget.
class ProjectCommandRuntime implements StudioCommandRuntime {
  ProjectCommandRuntime({
    required this.project,
    this.onPersist,
    this.onSeek,
    this.onExport,
    SelectionState? selection,
    Map<String, VisualEffects>? effects,
  })  : selection = selection ?? SelectionState(),
        effects = effects ?? <String, VisualEffects>{};

  final StudioProject project;
  final Future<void> Function()? onPersist;
  final void Function(int timeMs)? onSeek;
  final Future<void> Function(Map<String, dynamic> params)? onExport;
  final SelectionState selection;
  final Map<String, VisualEffects> effects;

  String? _transactionSnapshot;
  Map<String, VisualEffects>? _effectsSnapshot;
  Set<String>? _selectionSnapshot;
  bool _transactionChanged = false;

  @override
  String get activeProjectId => project.id;

  /// Supplies the AI with a read-only, JSON-safe overview of the whole project.
  ///
  /// Every scene, item and keyframe is included so the agent can reason about
  /// the complete animation rather than only the currently selected scene.
  /// Local audio file paths are intentionally excluded from this context.
  @override
  Map<String, dynamic> get safeProjectContext {
    final scenes = project.scenes.map((scene) {
      return <String, dynamic>{
        'id': scene.id,
        'name': scene.name,
        'durationMs': scene.durationMs,
        'isActive': scene.id == project.activeSceneId,
        'objects': scene.items.map((item) {
          return <String, dynamic>{
            'id': item.id,
            'name': item.name,
            'kind': item.kind,
            'source': item.source,
            'x': item.x,
            'y': item.y,
            'scale': item.scale,
            'rotation': item.rotation,
            'motion': item.motion,
            'expression': item.expression,
            'keyframes': item.keyframes.map((frame) {
              return <String, dynamic>{
                'timeMs': frame.timeMs,
                'x': frame.x,
                'y': frame.y,
                'scale': frame.scale,
                'rotation': frame.rotation,
                'motion': frame.motion,
                'expression': frame.expression,
              };
            }).toList(growable: false),
          };
        }).toList(growable: false),
      };
    }).toList(growable: false);

    final audio = project.audioClips.map((clip) {
      return <String, dynamic>{
        'id': clip.id,
        'name': clip.name,
        'startMs': clip.startMs,
        'durationMs': clip.durationMs,
        'sourceStartMs': clip.sourceStartMs,
        'volume': clip.volume,
        'hasSourceFile': clip.path.isNotEmpty,
      };
    }).toList(growable: false);

    return <String, dynamic>{
      'schemaVersion': '1.0',
      'projectId': project.id,
      'projectName': project.name,
      'activeSceneId': project.activeSceneId,
      'sceneCount': project.scenes.length,
      'totalSceneDurationMs':
          project.scenes.fold<int>(0, (total, scene) => total + scene.durationMs),
      'scenes': scenes,
      'audioClips': audio,
      'selection': selection.selectedIds.toList(growable: false),
      'capabilities': <String, dynamic>{
        'supportsScenes': true,
        'supportsObjects': true,
        'supportsKeyframes': true,
        'supportsAudioTimeline': true,
        'supportsExportCallback': onExport != null,
      },
    };
  }

  @override
  Future<void> beginTransaction(String label) async {
    if (_transactionSnapshot != null) {
      throw StateError('A command transaction is already active.');
    }
    _transactionSnapshot = project.encode();
    _effectsSnapshot = Map<String, VisualEffects>.from(effects);
    _selectionSnapshot = selection.selectedIds;
    _transactionChanged = false;
  }

  @override
  Future<void> execute(StudioCommand command) async {
    if (_transactionSnapshot == null) {
      throw StateError('Commands must run inside a transaction.');
    }
    final p = command.params;
    switch (command.action) {
      case 'scene.create':
        project.addScene(
          name: _string(p, 'name', 'Scene ${project.scenes.length + 1}'),
          durationMs: _int(p, 'durationMs', project.activeScene.durationMs),
        );
        _changed();
        break;
      case 'scene.select':
        final id = _requiredString(p, 'sceneId');
        if (!project.scenes.any((scene) => scene.id == id)) {
          throw StateError('Scene not found: $id');
        }
        project.selectScene(id);
        selection.clear();
        _changed();
        break;
      case 'scene.duplicate':
        project.duplicateActiveScene();
        _changed();
        break;
      case 'scene.delete':
        if (!project.removeActiveScene()) {
          throw StateError('Cannot delete the only scene.');
        }
        selection.removeMissing(project.items.map((e) => e.id).toSet());
        _changed();
        break;
      case 'scene.set_duration':
        final duration = _int(p, 'durationMs', -1);
        if (duration < 100 || duration > 3600000) {
          throw ArgumentError('durationMs must be 100..3600000.');
        }
        project.activeScene.durationMs = duration;
        _changed();
        break;
      case 'object.add':
        final kind = _requiredString(p, 'kind');
        if (!const {'character', 'background', 'prop'}.contains(kind)) {
          throw ArgumentError('Unsupported object kind: $kind');
        }
        final item = StudioItem(
          id: _string(p, 'id', _newId('object')),
          name: _string(p, 'name', 'New $kind'),
          kind: kind,
          source: _requiredString(p, 'source'),
          x: _number(p, 'x', .5),
          y: _number(p, 'y', .5),
          scale: _number(p, 'scale', 1),
          rotation: _number(p, 'rotation', 0),
        );
        if (_findItem(item.id) != null) {
          throw StateError('Object ID already exists.');
        }
        project.items.add(item);
        selection.selectOnly(item.id);
        _changed();
        break;
      case 'object.remove':
        final item = _targetItem(command);
        project.items.remove(item);
        selection.removeMissing(project.items.map((e) => e.id).toSet());
        effects.remove(item.id);
        _changed();
        break;
      case 'object.select':
        final item = _targetItem(command);
        selection.selectOnly(item.id);
        break;
      case 'object.multi_select':
        final ids = p['targetIds'];
        if (ids is! List || ids.any((e) => e is! String)) {
          throw ArgumentError('targetIds must be a list of object IDs.');
        }
        final valid = project.items.map((e) => e.id).toSet();
        final requested = ids.cast<String>();
        if (requested.any((id) => !valid.contains(id))) {
          throw StateError('One or more selected objects do not exist.');
        }
        selection.selectMany(requested);
        break;
      case 'object.move':
        final item = _targetItem(command);
        item.x = _number(p, 'x', item.x).clamp(0, 1).toDouble();
        item.y = _number(p, 'y', item.y).clamp(0, 1).toDouble();
        _changed();
        break;
      case 'object.transform':
        final item = _targetItem(command);
        item.x = _number(p, 'x', item.x).clamp(0, 1).toDouble();
        item.y = _number(p, 'y', item.y).clamp(0, 1).toDouble();
        item.scale = _number(p, 'scale', item.scale).clamp(.1, 5).toDouble();
        item.rotation =
            _number(p, 'rotation', item.rotation).clamp(-3600, 3600).toDouble();
        _changed();
        break;
      case 'object.set_visual':
        final item = _targetItem(command);
        final old = effects[item.id] ?? const VisualEffects();
        effects[item.id] = VisualEffects(
          flipX: _bool(p, 'flipX', old.flipX),
          flipY: _bool(p, 'flipY', old.flipY),
          opacity: _number(p, 'opacity', old.opacity).clamp(0, 1).toDouble(),
          blur: _number(p, 'blur', old.blur).clamp(0, 100).toDouble(),
          brightness:
              _number(p, 'brightness', old.brightness).clamp(0, 2).toDouble(),
          rotation:
              _number(p, 'rotation', old.rotation).clamp(-3600, 3600).toDouble(),
          speed: _number(p, 'speed', old.speed).clamp(.1, 4).toDouble(),
          shadow: old.shadow,
          chromaKey: old.chromaKey,
          rimLight: old.rimLight,
        );
        _changed();
        break;
      case 'object.set_layer_order':
        final item = _targetItem(command);
        if (item.kind == 'background') {
          throw StateError('Background layer order is fixed.');
        }
        final direction = _requiredString(p, 'direction');
        if (!const {'forward', 'backward', 'front', 'back'}.contains(direction)) {
          throw ArgumentError(
              'direction must be forward, backward, front or back.');
        }
        final items = project.items;
        final current = items.indexOf(item);
        final nonBackground =
            items.where((e) => e.kind != 'background').toList();
        final order = nonBackground.indexOf(item);
        if (direction == 'front') {
          items.remove(item);
          items.add(item);
        } else if (direction == 'back') {
          items.remove(item);
          final firstNonBackground =
              items.indexWhere((e) => e.kind != 'background');
          items.insert(
              firstNonBackground < 0 ? items.length : firstNonBackground, item);
        } else {
          final next = order + (direction == 'forward' ? 1 : -1);
          if (next >= 0 && next < nonBackground.length) {
            final other = nonBackground[next];
            final otherIndex = items.indexOf(other);
            items[current] = other;
            items[otherIndex] = item;
          }
        }
        _changed();
        break;
      case 'animation.add_keyframe':
        final item = _targetItem(command);
        final time = _int(p, 'timeMs', -1);
        if (time < 0 || time > project.activeScene.durationMs) {
          throw ArgumentError('Keyframe time is outside the active scene.');
        }
        item.putKeyframe(StudioKeyframe(
          timeMs: time,
          x: _number(p, 'x', item.x),
          y: _number(p, 'y', item.y),
          scale: _number(p, 'scale', item.scale),
          rotation: _number(p, 'rotation', item.rotation),
          motion: _string(p, 'motion', item.motion),
          expression: _string(p, 'expression', item.expression),
        ));
        _changed();
        break;
      case 'animation.remove_keyframe':
        final item = _targetItem(command);
        final time = _int(p, 'timeMs', -1);
        final before = item.keyframes.length;
        item.keyframes.removeWhere((frame) => frame.timeMs == time);
        if (item.keyframes.length == before) {
          throw StateError('Keyframe not found.');
        }
        _changed();
        break;
      case 'animation.set_motion':
        final item = _targetItem(command);
        item.motion = _requiredString(p, 'motion');
        _changed();
        break;
      case 'animation.set_expression':
        final item = _targetItem(command);
        item.expression = _requiredString(p, 'expression');
        _changed();
        break;
      case 'animation.set_speed':
        throw UnsupportedError(
            'Per-object playback speed is not represented by the current project model.');
      case 'audio.add':
        final clip = StudioAudioClip(
          id: _string(p, 'id', _newId('audio')),
          name: _string(p, 'name', 'Audio'),
          path: _requiredString(p, 'path'),
          startMs: _int(p, 'startMs', 0),
          durationMs: _int(p, 'durationMs', 0),
          volume: _number(p, 'volume', 1).clamp(0, 1).toDouble(),
          sourceStartMs: _int(p, 'sourceStartMs', 0),
        );
        if (clip.startMs < 0 ||
            clip.sourceStartMs < 0 ||
            clip.durationMs <= 0) {
          throw ArgumentError(
              'Audio start/source must be non-negative and duration must be positive.');
        }
        if (project.audioClips.any((e) => e.id == clip.id)) {
          throw StateError('Audio clip ID already exists.');
        }
        project.audioClips.add(clip);
        _changed();
        break;
      case 'audio.update':
        final clip = _targetAudio(command);
        clip.startMs = _int(p, 'startMs', clip.startMs);
        clip.durationMs = _int(p, 'durationMs', clip.durationMs);
        clip.volume = _number(p, 'volume', clip.volume).clamp(0, 1).toDouble();
        clip.sourceStartMs = _int(p, 'sourceStartMs', clip.sourceStartMs);
        if (clip.startMs < 0 ||
            clip.sourceStartMs < 0 ||
            clip.durationMs <= 0) {
          throw ArgumentError(
              'Audio start/source must be non-negative and duration must be positive.');
        }
        _changed();
        break;
      case 'audio.split':
        final clip = _targetAudio(command);
        final splitAt = _int(p, 'splitAtMs', -1);
        final leftDuration = splitAt - clip.startMs;
        final rightDuration = clip.startMs + clip.durationMs - splitAt;
        if (clip.durationMs <= 0 ||
            leftDuration <= 0 ||
            rightDuration <= 0) {
          throw ArgumentError(
              'Split point must be inside an audio clip with a known duration.');
        }
        final rightId = _string(p, 'newId', _newId('audio'));
        if (project.audioClips.any((entry) => entry.id == rightId)) {
          throw StateError('Audio split ID already exists.');
        }
        clip.durationMs = leftDuration;
        project.audioClips.add(StudioAudioClip(
          id: rightId,
          name: '${clip.name} (split)',
          path: clip.path,
          startMs: splitAt,
          durationMs: rightDuration,
          volume: clip.volume,
          sourceStartMs: clip.sourceStartMs + leftDuration,
        ));
        _changed();
        break;
      case 'audio.remove':
        project.audioClips.remove(_targetAudio(command));
        _changed();
        break;
      case 'timeline.seek':
        final time = _int(p, 'timeMs', -1);
        if (time < 0 || time > project.activeScene.durationMs) {
          throw ArgumentError('Seek position is outside the active scene.');
        }
        onSeek?.call(time);
        break;
      case 'render.export':
        if (onExport == null) {
          throw UnsupportedError(
              'Export callback has not been connected by the editor.');
        }
        await onExport!(Map<String, dynamic>.unmodifiable(p));
        break;
      case 'project.undo':
      case 'project.redo':
        throw UnsupportedError(
            'Undo/redo is controlled by the editor history, not project data.');
      default:
        throw UnsupportedError('Unsupported command: ${command.action}');
    }
  }

  @override
  Future<void> commitTransaction() async {
    if (_transactionSnapshot == null) {
      throw StateError('No active transaction.');
    }
    try {
      if (_transactionChanged) await onPersist?.call();
      _clearTransaction();
    } catch (_) {
      rethrow;
    }
  }

  @override
  Future<void> rollbackTransaction() async {
    final snapshot = _transactionSnapshot;
    if (snapshot == null) return;
    project.restoreFrom(StudioProject.decode(snapshot));
    effects
      ..clear()
      ..addAll(_effectsSnapshot ?? const <String, VisualEffects>{});
    selection.selectMany(_selectionSnapshot ?? const <String>{});
    selection.removeMissing(project.items.map((e) => e.id).toSet());
    _clearTransaction();
    await onPersist?.call();
  }

  StudioItem? _findItem(String id) {
    for (final item in project.items) {
      if (item.id == id) return item;
    }
    return null;
  }

  StudioItem _targetItem(StudioCommand command) {
    final id = command.targetId;
    if (id == null || id.isEmpty) {
      throw ArgumentError('targetId is required.');
    }
    return _findItem(id) ?? (throw StateError('Object not found: $id'));
  }

  StudioAudioClip _targetAudio(StudioCommand command) {
    final id = command.targetId;
    if (id == null || id.isEmpty) {
      throw ArgumentError('targetId is required.');
    }
    return project.audioClips.firstWhere(
      (clip) => clip.id == id,
      orElse: () => throw StateError('Audio clip not found: $id'),
    );
  }

  void _changed() => _transactionChanged = true;

  void _clearTransaction() {
    _transactionSnapshot = null;
    _effectsSnapshot = null;
    _selectionSnapshot = null;
    _transactionChanged = false;
  }

  static String _newId(String prefix) =>
      '${prefix}_${DateTime.now().microsecondsSinceEpoch}';

  static String _requiredString(Map<String, dynamic> p, String key) {
    final value = p[key];
    if (value is! String || value.trim().isEmpty) {
      throw ArgumentError('$key is required.');
    }
    return value.trim();
  }

  static String _string(Map<String, dynamic> p, String key, String fallback) {
    final value = p[key];
    return value is String && value.trim().isNotEmpty ? value.trim() : fallback;
  }

  static int _int(Map<String, dynamic> p, String key, int fallback) {
    final value = p[key];
    if (value == null) return fallback;
    if (value is! num || !value.isFinite || value % 1 != 0) {
      throw ArgumentError('$key must be an integer.');
    }
    return value.toInt();
  }

  static double _number(Map<String, dynamic> p, String key, double fallback) {
    final value = p[key];
    if (value == null) return fallback;
    if (value is! num || !value.isFinite) {
      throw ArgumentError('$key must be numeric.');
    }
    return value.toDouble();
  }

  static bool _bool(Map<String, dynamic> p, String key, bool fallback) {
    final value = p[key];
    if (value == null) return fallback;
    if (value is! bool) throw ArgumentError('$key must be boolean.');
    return value;
  }
}
