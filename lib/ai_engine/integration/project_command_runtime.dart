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
            'source': item.source.startsWith('file:') ? 'local_file' : item.source,
            'x': item.x,
            'y': item.y,
            'scale': item.scale,
            'rotation': item.rotation,
            'startMs': item.startMs,
            'durationMs': item.durationMs,
            'sourceStartMs': item.sourceStartMs,
            'sourceDurationMs': item.sourceDurationMs,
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
        'supportsVideoClips': true,
        'supportsVideoTracks': true,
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
        _syncLinkedVideoAudioOffsets();
        project.activeScene.fadeInMs = project.activeScene.fadeInMs.clamp(0, duration).toInt();
        project.activeScene.fadeOutMs = project.activeScene.fadeOutMs.clamp(0, duration).toInt();
        _changed();
        break;
      case 'scene.set_transition':
        final fadeIn = _int(p, 'fadeInMs', project.activeScene.fadeInMs);
        final fadeOut = _int(p, 'fadeOutMs', project.activeScene.fadeOutMs);
        if (fadeIn < 0 || fadeOut < 0 || fadeIn > project.activeScene.durationMs ||
            fadeOut > project.activeScene.durationMs) {
          throw ArgumentError('Fade durations must be within the scene duration.');
        }
        project.activeScene
          ..fadeInMs = fadeIn
          ..fadeOutMs = fadeOut;
        _changed();
        break;
      case 'object.add':
        final kind = _requiredString(p, 'kind');
        if (!const {'character', 'background', 'prop', 'text'}.contains(kind)) {
          throw ArgumentError('Unsupported object kind: $kind');
        }
        final item = StudioItem(
          id: _string(p, 'id', _newId('object')),
          name: _string(p, 'name', 'New $kind'),
          kind: kind,
          source: _requiredString(p, 'source'),
          renderTier: const {'Lite', 'Studio', 'Max'}.contains(p['renderTier'])
              ? p['renderTier'] as String : 'Studio',
          x: _number(p, 'x', .5),
          y: _number(p, 'y', .5),
          scale: _number(p, 'scale', 1),
          rotation: _number(p, 'rotation', 0),
          textColor: _string(p, 'textColor', '#FFFFFF'),
          textFontSize: _number(p, 'textFontSize', 28).clamp(8, 96).toDouble(),
          textBold: _bool(p, 'textBold', true),
          textOutline: _bool(p, 'textOutline', true),
          textAlign: const {'left', 'center', 'right'}.contains(p['textAlign'])
              ? p['textAlign'] as String : 'center',
          startMs: _int(p, 'startMs', 0).clamp(0, 3600000).toInt(),
          durationMs: _int(p, 'durationMs', 5000).clamp(1, 3600000).toInt(),
          sourceStartMs: _int(p, 'sourceStartMs', 0).clamp(0, 86400000).toInt(),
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
        if (item.kind == 'video') {
          project.audioClips.removeWhere((clip) => clip.id == '${item.id}_audio');
        }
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
      case 'object.set_quality':
        final item = _targetItem(command);
        if (item.kind != 'character' || item.source.startsWith('file:')) {
          throw StateError('Quality tiers are available for built-in characters.');
        }
        final tier = _requiredString(p, 'tier');
        if (!const {'Lite', 'Studio', 'Max'}.contains(tier)) {
          throw ArgumentError('tier must be Lite, Studio or Max.');
        }
        item.renderTier = tier;
        _changed();
        break;
      case 'object.set_state':
        final item = _targetItem(command);
        item.visible = _bool(p, 'visible', item.visible);
        item.locked = _bool(p, 'locked', item.locked);
        _changed();
        break;
      case 'object.set_video_clip':
        final item = _targetItem(command);
        if (item.kind != 'video') {
          throw StateError('object.set_video_clip requires a video layer.');
        }
        final startMs = _int(p, 'startMs', item.startMs);
        final sourceStartMs = _int(p, 'sourceStartMs', item.sourceStartMs);
        final durationMs = _int(p, 'durationMs', item.durationMs);
        final videoSpeed = (effects[item.id]?.speed ?? 1).clamp(.1, 4).toDouble();
        if (startMs < 0 || sourceStartMs < 0 || durationMs <= 0 ||
            startMs + durationMs > project.activeScene.durationMs ||
            sourceStartMs + durationMs * videoSpeed > 86400000 ||
            (item.sourceDurationMs > 0 && sourceStartMs + durationMs * videoSpeed > item.sourceDurationMs)) {
          throw ArgumentError('Video clip timing values are invalid.');
        }
        item
          ..startMs = startMs
          ..sourceStartMs = sourceStartMs
          ..durationMs = durationMs;
        var sceneOffsetMs = 0;
        for (final scene in project.scenes) {
          if (scene.id == project.activeSceneId) break;
          sceneOffsetMs += scene.durationMs.clamp(1000, 120000).toInt();
        }
        for (final audio in project.audioClips.where((clip) => clip.id == '${item.id}_audio')) {
          audio
            ..startMs = sceneOffsetMs + startMs
            ..sourceStartMs = sourceStartMs
            ..durationMs = durationMs;
        }
        _changed();
        break;
      case 'object.set_text':
        final item = _targetItem(command);
        if (item.kind != 'text') {
          throw StateError('object.set_text requires a text layer.');
        }
        item.source = _string(p, 'text', item.source);
        item.textColor = _string(p, 'textColor', item.textColor);
        item.textFontSize = _number(p, 'textFontSize', item.textFontSize)
            .clamp(8, 96).toDouble();
        item.textBold = _bool(p, 'textBold', item.textBold);
        item.textOutline = _bool(p, 'textOutline', item.textOutline);
        final align = p['textAlign'];
        if (align != null && const {'left', 'center', 'right'}.contains(align)) {
          item.textAlign = align as String;
        }
        item.startMs = _int(p, 'startMs', item.startMs).clamp(0, 3600000).toInt();
        item.durationMs = _int(p, 'durationMs', item.durationMs).clamp(1, 3600000).toInt();
        _changed();
        break;
      case 'object.set_visual':
        final item = _targetItem(command);
        final old = effects[item.id] ?? const VisualEffects();
        final requestedSpeed = _number(p, 'speed', old.speed);
        final nextSpeed = item.kind == 'video'
            ? requestedSpeed.clamp(.5, 2).toDouble()
            : requestedSpeed.clamp(.1, 4).toDouble();
        effects[item.id] = VisualEffects(
          flipX: _bool(p, 'flipX', old.flipX),
          flipY: _bool(p, 'flipY', old.flipY),
          opacity: _number(p, 'opacity', old.opacity).clamp(0, 1).toDouble(),
          blur: _number(p, 'blur', old.blur).clamp(0, 100).toDouble(),
          brightness:
              _number(p, 'brightness', old.brightness).clamp(0, 2).toDouble(),
          saturation:
              _number(p, 'saturation', old.saturation).clamp(0, 2).toDouble(),
          contrast:
              _number(p, 'contrast', old.contrast).clamp(0, 2).toDouble(),
          temperature:
              _number(p, 'temperature', old.temperature).clamp(-1, 1).toDouble(),
          tint: _number(p, 'tint', old.tint).clamp(-1, 1).toDouble(),
          scaleX: _number(p, 'scaleX', old.scaleX).clamp(.1, 4).toDouble(),
          scaleY: _number(p, 'scaleY', old.scaleY).clamp(.1, 4).toDouble(),
          cropWidth: _number(p, 'cropWidth', old.cropWidth).clamp(.2, 1).toDouble(),
          cropHeight: _number(p, 'cropHeight', old.cropHeight).clamp(.2, 1).toDouble(),
          maskType: const {'none', 'circle', 'rounded'}.contains(p['maskType'])
              ? p['maskType'] as String : old.maskType,
          rotation:
              _number(p, 'rotation', old.rotation).clamp(-3600, 3600).toDouble(),
          speed: nextSpeed,
          shadow: ShadowEffect(
            enabled: _bool(p, 'shadowEnabled', old.shadow.enabled),
            color: old.shadow.color,
            opacity: _number(p, 'shadowOpacity', old.shadow.opacity).clamp(0, 1).toDouble(),
            blur: _number(p, 'shadowBlur', old.shadow.blur).clamp(0, 100).toDouble(),
            offsetX: _number(p, 'shadowOffsetX', old.shadow.offsetX).clamp(-100, 100).toDouble(),
            offsetY: _number(p, 'shadowOffsetY', old.shadow.offsetY).clamp(-100, 100).toDouble(),
          ),
          chromaKey: ChromaKeyEffect(
            enabled: _bool(p, 'chromaKeyEnabled', old.chromaKey.enabled),
            color: _string(p, 'chromaKeyColor', old.chromaKey.color),
            similarity: _number(p, 'chromaKeySimilarity', old.chromaKey.similarity).clamp(0, 1).toDouble(),
            smoothness: _number(p, 'chromaKeySmoothness', old.chromaKey.smoothness).clamp(.001, 1).toDouble(),
            spill: _number(p, 'chromaKeySpill', old.chromaKey.spill).clamp(0, 1).toDouble(),
          ),
          rimLight: old.rimLight,
        );
        if (item.kind == 'video') {
          if (item.sourceDurationMs > 0) {
            final availableSourceMs = (item.sourceDurationMs - item.sourceStartMs).clamp(0, item.sourceDurationMs);
            final maxTimelineMs = (availableSourceMs / nextSpeed).floor();
            if (maxTimelineMs <= 0) throw StateError('Video source trim leaves no frames at this speed.');
            if (item.durationMs > maxTimelineMs) item.durationMs = maxTimelineMs;
          }
          for (final audio in project.audioClips.where((clip) => clip.id == '${item.id}_audio')) {
            audio
              ..speed = nextSpeed.clamp(.5, 2).toDouble()
              ..durationMs = item.durationMs;
          }
        }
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
        clip.speed = _number(p, 'speed', clip.speed).clamp(.5, 2).toDouble();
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
          sourceStartMs: clip.sourceStartMs + (leftDuration * clip.speed).round(),
          speed: clip.speed,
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

  void _syncLinkedVideoAudioOffsets() {
    var sceneOffsetMs = 0;
    for (final scene in project.scenes) {
      final sceneDurationMs = scene.durationMs.clamp(1000, 120000).toInt();
      for (final item in scene.items.where((entry) => entry.kind == 'video')) {
        if (item.startMs >= sceneDurationMs) item.startMs = sceneDurationMs - 1;
        final remainingSceneMs = sceneDurationMs - item.startMs;
        var maximumDurationMs = remainingSceneMs;
        if (item.sourceDurationMs > 0) {
          final sourceRemainingMs = (item.sourceDurationMs - item.sourceStartMs).clamp(1, item.sourceDurationMs);
          final speed = (effects[item.id]?.speed ?? 1).clamp(.5, 2).toDouble();
          final maximumBySource = (sourceRemainingMs / speed).floor();
          if (maximumBySource < maximumDurationMs) maximumDurationMs = maximumBySource;
        }
        if (maximumDurationMs < 1) maximumDurationMs = 1;
        if (item.durationMs > maximumDurationMs) item.durationMs = maximumDurationMs;
        for (final audio in project.audioClips.where((clip) => clip.id == '${item.id}_audio')) {
          audio
            ..startMs = sceneOffsetMs + item.startMs
            ..sourceStartMs = item.sourceStartMs
            ..durationMs = item.durationMs;
        }
      }
      sceneOffsetMs += sceneDurationMs;
    }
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
