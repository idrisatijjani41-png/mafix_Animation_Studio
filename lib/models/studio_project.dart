import 'dart:convert';

class StudioItem {
  StudioItem({
    required this.id,
    required this.name,
    required this.kind,
    required this.source,
    this.x = 0.5,
    this.y = 0.5,
    this.scale = 1,
    this.rotation = 0,
    this.motion = 'Idle',
    this.expression = 'Neutral',
    this.textColor = '#FFFFFF',
    this.textFontSize = 28,
    this.textBold = true,
    this.textOutline = true,
    this.textAlign = 'center',
    this.startMs = 0,
    this.durationMs = 5000,
    this.sourceStartMs = 0,
    this.sourceDurationMs = 0,
    this.visible = true,
    this.locked = false,
    this.renderTier = 'Studio',
    List<StudioKeyframe>? keyframes,
  }) : keyframes = keyframes ?? [];

  final String id;
  final String name;
  final String kind; // character, background, prop, text, video
  String source; // builtin key, local file path or text content
  double x;
  double y;
  double scale;
  double rotation;
  String motion;
  String expression;
  String textColor;
  double textFontSize;
  bool textBold;
  bool textOutline;
  String textAlign;
  int startMs;
  int durationMs;
  int sourceStartMs;
  int sourceDurationMs;
  bool visible;
  bool locked;
  String renderTier;
  final List<StudioKeyframe> keyframes;

  /// Returns the interpolated object pose at [timeMs]. The object's base pose
  /// is treated as a time-zero keyframe when its first explicit keyframe is
  /// later than zero.
  StudioKeyframe? poseAt(int timeMs) {
    if (keyframes.isEmpty) return null;
    final frames = [...keyframes]
      ..sort((a, b) => a.timeMs.compareTo(b.timeMs));
    if (frames.first.timeMs > 0) {
      frames.insert(
        0,
        StudioKeyframe(
          timeMs: 0,
          x: x,
          y: y,
          scale: scale,
          rotation: rotation,
          motion: motion,
          expression: expression,
        ),
      );
    }
    if (timeMs <= frames.first.timeMs) return frames.first;
    if (timeMs >= frames.last.timeMs) return frames.last;

    final rightIndex = frames.indexWhere((frame) => frame.timeMs >= timeMs);
    if (rightIndex <= 0) return frames.first;
    final start = frames[rightIndex - 1];
    final end = frames[rightIndex];
    final span = end.timeMs - start.timeMs;
    if (span <= 0) return end;
    final t = (timeMs - start.timeMs) / span;
    double lerp(double a, double b) => a + (b - a) * t;
    return StudioKeyframe(
      timeMs: timeMs,
      x: lerp(start.x, end.x),
      y: lerp(start.y, end.y),
      scale: lerp(start.scale, end.scale),
      rotation: lerp(start.rotation, end.rotation),
      motion: t < .5 ? start.motion : end.motion,
      expression: t < .5 ? start.expression : end.expression,
    );
  }

  void putKeyframe(StudioKeyframe frame) {
    keyframes.removeWhere((existing) => existing.timeMs == frame.timeMs);
    keyframes.add(frame);
    keyframes.sort((a, b) => a.timeMs.compareTo(b.timeMs));
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind,
        'source': source,
        'x': x,
        'y': y,
        'scale': scale,
        'rotation': rotation,
        'motion': motion,
        'expression': expression,
        'textColor': textColor,
        'textFontSize': textFontSize,
        'textBold': textBold,
        'textOutline': textOutline,
        'textAlign': textAlign,
        'startMs': startMs,
        'durationMs': durationMs,
        'sourceStartMs': sourceStartMs,
        'sourceDurationMs': sourceDurationMs,
        'visible': visible,
        'locked': locked,
        'renderTier': renderTier,
        'keyframes': keyframes.map((frame) => frame.toJson()).toList(),
      };

  factory StudioItem.fromJson(Map<String, dynamic> json) => StudioItem(
        id: json['id'] as String,
        name: json['name'] as String,
        kind: json['kind'] as String,
        source: json['source'] as String,
        x: (json['x'] as num?)?.toDouble() ?? .5,
        y: (json['y'] as num?)?.toDouble() ?? .5,
        scale: (json['scale'] as num?)?.toDouble() ?? 1,
        rotation: (json['rotation'] as num?)?.toDouble() ?? 0,
        motion: json['motion'] as String? ?? 'Idle',
        expression: json['expression'] as String? ?? 'Neutral',
        textColor: json['textColor'] as String? ?? '#FFFFFF',
        textFontSize: (json['textFontSize'] as num?)?.toDouble() ?? 28,
        textBold: json['textBold'] as bool? ?? true,
        textOutline: json['textOutline'] as bool? ?? true,
        textAlign: json['textAlign'] as String? ?? 'center',
        startMs: (json['startMs'] as num?)?.toInt() ?? 0,
        durationMs: (json['durationMs'] as num?)?.toInt() ?? 5000,
        sourceStartMs: (json['sourceStartMs'] as num?)?.toInt() ?? 0,
        sourceDurationMs: (json['sourceDurationMs'] as num?)?.toInt() ?? 0,
        visible: json['visible'] as bool? ?? true,
        locked: json['locked'] as bool? ?? false,
        renderTier: const {'Lite', 'Studio', 'Max'}.contains(json['renderTier'])
            ? json['renderTier'] as String : 'Studio',
        keyframes: (json['keyframes'] as List<dynamic>? ?? []).map((e) => StudioKeyframe.fromJson(e as Map<String, dynamic>)).toList(),
      );
}

class StudioScene {
  StudioScene({required this.id, required this.name, this.durationMs = 10000,
    this.fadeInMs = 0, this.fadeOutMs = 0})
      : items = <StudioItem>[];

  final String id;
  String name;
  int durationMs;
  int fadeInMs;
  int fadeOutMs;
  List<StudioItem> items;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'durationMs': durationMs,
        'fadeInMs': fadeInMs,
        'fadeOutMs': fadeOutMs,
        'items': items.map((item) => item.toJson()).toList(),
      };

  factory StudioScene.fromJson(Map<String, dynamic> json) {
    final scene = StudioScene(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Scene',
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 10000,
      fadeInMs: (json['fadeInMs'] as num?)?.toInt() ?? 0,
      fadeOutMs: (json['fadeOutMs'] as num?)?.toInt() ?? 0,
    );
    scene.items = (json['items'] as List<dynamic>? ?? [])
        .map((item) => StudioItem.fromJson(item as Map<String, dynamic>))
        .toList();
    return scene;
  }
}

class StudioProject {
  StudioProject({required this.id, required this.name, DateTime? updatedAt})
      : updatedAt = updatedAt ?? DateTime.now() {
    final first = StudioScene(id: '${id}_scene_1', name: 'Scene 1');
    scenes = [first];
    activeSceneId = first.id;
  }

  final String id;
  String name;
  DateTime updatedAt;
  List<StudioScene> scenes = [];
  String activeSceneId = '';
  List<StudioAudioClip> audioClips = [];

  /// Backward-compatible view used by the Phase 1–5 editor code.
  /// Existing callers continue to work against the currently selected scene.
  List<StudioItem> get items => activeScene.items;
  set items(List<StudioItem> value) => activeScene.items = value;

  StudioScene get activeScene {
    if (scenes.isEmpty) {
      final fallback = StudioScene(id: '${id}_scene_1', name: 'Scene 1');
      scenes = [fallback];
      activeSceneId = fallback.id;
    }
    return scenes.firstWhere(
      (scene) => scene.id == activeSceneId,
      orElse: () {
        activeSceneId = scenes.first.id;
        return scenes.first;
      },
    );
  }

  StudioScene addScene({String? name, int? durationMs}) {
    final number = scenes.length + 1;
    final scene = StudioScene(
      id: '${id}_scene_${DateTime.now().microsecondsSinceEpoch}',
      name: name ?? 'Scene $number',
      durationMs: durationMs ?? activeScene.durationMs,
    );
    scenes.add(scene);
    activeSceneId = scene.id;
    return scene;
  }

  StudioScene duplicateActiveScene() {
    final source = activeScene;
    final copy = StudioScene(
      id: '${id}_scene_${DateTime.now().microsecondsSinceEpoch}',
      name: '${source.name} copy',
      durationMs: source.durationMs,
      fadeInMs: source.fadeInMs,
      fadeOutMs: source.fadeOutMs,
    );
    copy.items = source.items.map((item) => StudioItem.fromJson(item.toJson())).toList();
    scenes.add(copy);
    activeSceneId = copy.id;
    return copy;
  }

  bool removeActiveScene() {
    if (scenes.length <= 1) return false;
    final index = scenes.indexWhere((scene) => scene.id == activeSceneId);
    if (index < 0) return false;
    scenes.removeAt(index);
    activeSceneId = scenes[index.clamp(0, scenes.length - 1).toInt()].id;
    return true;
  }

  void selectScene(String sceneId) {
    if (scenes.any((scene) => scene.id == sceneId)) activeSceneId = sceneId;
  }

  /// Replaces editable project data while retaining this project's identity.
  void restoreFrom(StudioProject snapshot) {
    name = snapshot.name;
    updatedAt = snapshot.updatedAt;
    scenes = snapshot.scenes
        .map((scene) => StudioScene.fromJson(scene.toJson()))
        .toList();
    activeSceneId = snapshot.activeSceneId;
    audioClips = snapshot.audioClips
        .map((clip) => StudioAudioClip.fromJson(clip.toJson()))
        .toList();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'updatedAt': updatedAt.toIso8601String(),
        'scenes': scenes.map((scene) => scene.toJson()).toList(),
        'activeSceneId': activeSceneId,
        // Keep legacy fields so older app builds can still open this project.
        'items': items.map((item) => item.toJson()).toList(),
        'audioClips': audioClips.map((clip) => clip.toJson()).toList(),
      };

  factory StudioProject.fromJson(Map<String, dynamic> json) {
    final project = StudioProject(
      id: json['id'] as String,
      name: json['name'] as String,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? ''),
    );
    final savedScenes = json['scenes'] as List<dynamic>?;
    if (savedScenes != null && savedScenes.isNotEmpty) {
      project.scenes = savedScenes
          .map((scene) => StudioScene.fromJson(scene as Map<String, dynamic>))
          .toList();
      project.activeSceneId = json['activeSceneId'] as String? ?? project.scenes.first.id;
      // If activeSceneId is stale, activeScene safely selects the first scene.
      project.activeScene;
    } else {
      // Migrate projects created by Phase 1–5 into a single editable scene.
      project.items = (json['items'] as List<dynamic>? ?? [])
          .map((item) => StudioItem.fromJson(item as Map<String, dynamic>))
          .toList();
    }
    project.audioClips = (json['audioClips'] as List<dynamic>? ?? [])
        .map((clip) => StudioAudioClip.fromJson(clip as Map<String, dynamic>))
        .toList();
    return project;
  }

  String encode() => jsonEncode(toJson());
  static StudioProject decode(String value) =>
      StudioProject.fromJson(jsonDecode(value) as Map<String, dynamic>);
}

/// A saved pose/property snapshot at a point on the project timeline.
class StudioKeyframe {
  StudioKeyframe({required this.timeMs, required this.x, required this.y, required this.scale, required this.rotation, required this.motion, required this.expression});
  final int timeMs;
  final double x, y, scale, rotation;
  final String motion, expression;
  Map<String, dynamic> toJson() => {'timeMs': timeMs, 'x': x, 'y': y, 'scale': scale, 'rotation': rotation, 'motion': motion, 'expression': expression};
  factory StudioKeyframe.fromJson(Map<String, dynamic> j) => StudioKeyframe(
    timeMs: (j['timeMs'] as num).toInt(), x: (j['x'] as num).toDouble(), y: (j['y'] as num).toDouble(),
    scale: (j['scale'] as num).toDouble(), rotation: (j['rotation'] as num).toDouble(),
    motion: j['motion'] as String? ?? 'Idle', expression: j['expression'] as String? ?? 'Neutral');
}


/// Audio file placed on the project timeline. Paths point to app-private copies.
class StudioAudioClip {
  StudioAudioClip({required this.id, required this.name, required this.path, this.startMs = 0, this.durationMs = 0, this.volume = 1.0, this.sourceStartMs = 0, this.speed = 1.0});
  final String id;
  final String name;
  final String path;
  int startMs;
  int durationMs;
  double volume;
  int sourceStartMs;
  double speed;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'path': path, 'startMs': startMs, 'durationMs': durationMs, 'volume': volume, 'sourceStartMs': sourceStartMs, 'speed': speed};
  factory StudioAudioClip.fromJson(Map<String, dynamic> j) => StudioAudioClip(
    id: j['id'] as String, name: j['name'] as String, path: j['path'] as String,
    startMs: (j['startMs'] as num?)?.toInt() ?? 0, durationMs: (j['durationMs'] as num?)?.toInt() ?? 0,
    volume: (j['volume'] as num?)?.toDouble() ?? 1.0,
    sourceStartMs: (j['sourceStartMs'] as num?)?.toInt() ?? 0,
    speed: ((j['speed'] as num?)?.toDouble() ?? 1.0).clamp(.5, 2).toDouble());
}
