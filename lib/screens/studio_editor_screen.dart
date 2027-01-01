import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:video_player/video_player.dart';
import 'package:ffmpeg_kit_flutter_new_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_full/return_code.dart';

import '../services/video_export_service.dart';
import '../models/studio_project.dart';
import '../services/project_store.dart';
import '../widgets/asset_artwork.dart';
import '../widgets/chroma_key_artwork.dart';
import '../widgets/text_overlay_artwork.dart';
import '../widgets/downloaded_video_preview.dart';
import '../widgets/character_rig_artwork.dart';
import '../ai_engine/commands/command.dart';
import '../ai_engine/extension/extension_bundle.dart';
import '../ai_engine/extension/timeline_models.dart';
import '../ai_engine/extension/visual_effects.dart';
import '../ai_engine/integration/extension_store.dart';
import '../ai_engine/integration/project_command_runtime.dart';
import '../ai_engine/integration/studio_ai_assistant_sheet.dart';
import '../ai_engine/render/effects_renderer.dart';
import '../ai_engine/timeline/timeline_editing_engine.dart';
import '../ai_engine/timeline/timeline_validator.dart';

class _AssetDef {
  const _AssetDef(this.name, this.kind, this.source, {
    this.category = 'Humans',
    this.gender = 'All',
  });

  final String name;
  final String kind;
  final String source;
  final String category;
  final String gender;
}

const _characters = [
  _AssetDef('Man', 'character', 'char_man', gender: 'Male'),
  _AssetDef('Woman', 'character', 'char_woman', gender: 'Female'),
  _AssetDef('Dog', 'character', 'animal_dog', category: 'Animals'),
  _AssetDef('Cat', 'character', 'animal_cat', category: 'Animals'),
  _AssetDef('Parrot', 'character', 'bird_parrot', category: 'Birds'),
  _AssetDef('Eagle', 'character', 'bird_eagle', category: 'Birds'),
  _AssetDef('Robot', 'character', 'creature_robot', category: 'Creatures'),
  _AssetDef('Monster', 'character', 'creature_monster', category: 'Creatures'),
];

const _backgrounds = [
  _AssetDef('Sunny park', 'background', 'bg_park'),
  _AssetDef('Night scene', 'background', 'bg_night'),
];

const _props = [
  _AssetDef('Wooden table', 'prop', 'prop_table'),
];

class StudioEditorScreen extends StatefulWidget {
  const StudioEditorScreen({super.key, required this.project});

  final StudioProject project;

  @override
  State<StudioEditorScreen> createState() => _StudioEditorScreenState();
}

class _StudioEditorScreenState extends State<StudioEditorScreen>
    with SingleTickerProviderStateMixin {
  final _store = ProjectStore();
  final _picker = ImagePicker();

  // Phase 2/3 editor integration state.
  final StudioExtensionStore _extensionStore = StudioExtensionStore();
  final Map<String, VisualEffects> _visualEffects = <String, VisualEffects>{};
  final TimelineEditingEngine _timelineEngine = const TimelineEditingEngine();
  final TimelineValidator _timelineValidator = const TimelineValidator();
  late final ProjectCommandRuntime _commandRuntime;
  bool _extensionsLoaded = false;

  String _libraryTab = 'Characters';
  String _characterCategory = 'Humans';
  String _characterGender = 'All';
  String _characterTier = 'Studio';
  String? _selectedId;

  bool _saving = false;
  Future<void>? _saveFuture;
  int _editRevision = 0;
  int _savedRevision = 0;
  Timer? _autoSaveTimer;
  final List<String> _undoHistory = [];
  final List<String> _redoHistory = [];
  final List<String> _undoEffectHistory = [];
  final List<String> _redoEffectHistory = [];
  DateTime? _lastUndoCapture;
  bool _showLibrary = true;
  bool _previewing = false;
  bool _landscapeCanvas = false;
  bool _multiSelectMode = false;
  bool _showMotionPath = true;
  double _timelineZoom = 1;
  final Set<String> _multiSelectedIds = <String>{};

  double _playheadMs = 0;

  double get _timelineDurationMs =>
      widget.project.activeScene.durationMs.clamp(1000, 120000).toDouble();

  double get _projectDurationMs => widget.project.scenes.fold<double>(
        0,
        (total, scene) => total +
            scene.durationMs.clamp(1000, 120000).toDouble(),
      );

  int get _activeSceneStartOffsetMs {
    var offset = 0;
    for (final scene in widget.project.scenes) {
      if (scene.id == widget.project.activeSceneId) break;
      offset += scene.durationMs.clamp(1000, 120000).toInt();
    }
    return offset;
  }

  double get _sceneTransitionOpacity {
    final scene = widget.project.activeScene;
    final time = _playheadMs.clamp(0, _timelineDurationMs).toDouble();
    var opacity = 1.0;
    if (scene.fadeInMs > 0) {
      opacity = opacity < time / scene.fadeInMs ? opacity : time / scene.fadeInMs;
    }
    if (scene.fadeOutMs > 0) {
      final remaining = (_timelineDurationMs - time) / scene.fadeOutMs;
      opacity = opacity < remaining ? opacity : remaining;
    }
    return opacity.clamp(0.0, 1.0).toDouble();
  }

  List<_AssetDef> get _projectImageAssets {
    final assets = <String, _AssetDef>{};
    for (final scene in widget.project.scenes) {
      for (final item in scene.items) {
        if (item.source.startsWith('file:') && item.kind != 'video') {
          assets.putIfAbsent(
            item.source,
            () => _AssetDef(item.name, item.kind, item.source),
          );
        }
      }
    }
    return assets.values.toList(growable: false);
  }

  late final AnimationController _previewController;

  static const MethodChannel _mediaChannel =
      MethodChannel('com.mafix.studio/media_store');

  final AudioPlayer _audioPlayer = AudioPlayer();
  final GlobalKey _stageCaptureKey = GlobalKey();
  final VideoExportService _videoExporter = VideoExportService();
  final Map<String, VideoPlayerController> _videoControllers = <String, VideoPlayerController>{};
  final Map<String, int> _lastVideoSeekMs = <String, int>{};
  bool _videoSyncInProgress = false;

  bool _exporting = false;
  double _exportProgress = 0;

  String? _activeAudioId;

  bool _audioPlaying = false;
  int _audioPositionMs = 0;
  int _audioDurationMs = 0;

  static const _motions = [
    'Idle',
    'Walk',
    'Run',
    'Jump',
    'Sit',
    'Stand',
    'Talk',
    'Laugh',
    'Cry',
  ];

  static const _expressions = [
    'Neutral',
    'Happy',
    'Sad',
    'Angry',
    'Surprised',
  ];

  @override
  void initState() {
    super.initState();

    _commandRuntime = ProjectCommandRuntime(
      project: widget.project,
      effects: _visualEffects,
      onPersist: () async {
        await _persistProject();
        await _saveAiExtensions();
      },
      onSeek: (timeMs) {
        if (!mounted) return;
        setState(() => _playheadMs = timeMs.toDouble());
      },
    );
    _loadAiExtensions();
    _loadProjectVideos();

    _previewController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _timelineDurationMs.round()),
    )..addListener(_onPreviewTick);

    _autoSaveTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => _autoSave(),
    );

    _audioPlayer.positionStream.listen((position) {
      if (!mounted) return;
      final clip = _activeAudio;
      final relative = clip == null
          ? position.inMilliseconds
          : ((position.inMilliseconds - clip.sourceStartMs) /
                  clip.speed.clamp(.5, 2).toDouble())
              .round();
      if (clip != null && clip.durationMs > 0 &&
          relative >= clip.durationMs && _audioPlayer.playing) {
        _audioPlayer.pause();
        _audioPlayer.seek(Duration(
          milliseconds: clip.sourceStartMs +
              (clip.durationMs * clip.speed).round(),
        ));
      }
      setState(() {
        _audioPositionMs = relative.clamp(0, clip?.durationMs ?? 86400000).toInt();
      });
    });

    _audioPlayer.durationStream.listen((duration) {
      if (!mounted || duration == null) return;

      final clip = _activeAudio;
      setState(() {
        _audioDurationMs = clip != null && clip.durationMs > 0
            ? clip.durationMs
            : duration.inMilliseconds;
      });
    });

    _audioPlayer.playerStateStream.listen((state) {
      if (!mounted) return;

      setState(() {
        _audioPlaying = state.playing;
      });
    });
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    _previewController.removeListener(_onPreviewTick);
    _previewController.removeStatusListener(_handlePreviewStatus);
    _previewController.dispose();

    _audioPlayer.dispose();
    for (final controller in _videoControllers.values) {
      controller.dispose();
    }

    super.dispose();
  }

  void _onPreviewTick() {
    if (!mounted || !_previewing || _exporting) return;

    final next = _previewController.value * _timelineDurationMs;

    setState(() {
      _playheadMs = next;
    });
    _syncVideoPreview(next.round());
  }

  Future<void> _loadProjectVideos({StudioScene? scene}) async {
    final targetScene = scene ?? widget.project.activeScene;
    final targetIds = targetScene.items
        .where((entry) => entry.kind == 'video')
        .map((entry) => entry.id)
        .toSet();
    final inactiveIds = _videoControllers.keys
        .where((id) => !targetIds.contains(id))
        .toList(growable: false);
    for (final id in inactiveIds) {
      final controller = _videoControllers.remove(id);
      _lastVideoSeekMs.remove(id);
      await controller?.dispose();
    }

    for (final item in targetScene.items.where((entry) => entry.kind == 'video')) {
      if (_videoControllers.containsKey(item.id) || !item.source.startsWith('file:')) continue;
      final file = File(item.source.substring(5));
      if (!await file.exists()) continue;
      VideoPlayerController? pendingController;
      try {
        pendingController = VideoPlayerController.file(file);
        await pendingController.initialize();
        await pendingController.setVolume(0);
        if (!mounted) {
          await pendingController.dispose();
          return;
        }
        _videoControllers[item.id] = pendingController;
        pendingController = null;
      } catch (_) {
        await pendingController?.dispose();
        // Keep the project open even if a source video is missing or unsupported.
      }
    }
    if (mounted) setState(() {});
    await _syncVideoPreview(_playheadMs.round());
  }

  Future<void> _syncVideoPreview(int timelineMs) async {
    if (_videoSyncInProgress || _exporting || !mounted) return;
    _videoSyncInProgress = true;
    try {
      for (final item in widget.project.items.where((entry) => entry.kind == 'video')) {
        final controller = _videoControllers[item.id];
        if (controller == null || !controller.value.isInitialized) continue;
        final active = item.visible && timelineMs >= item.startMs &&
            timelineMs < item.startMs + item.durationMs;
        if (!active) {
          if (controller.value.isPlaying) await controller.pause();
          continue;
        }
        final clipSpeed = (_visualEffects[item.id]?.speed ?? 1).clamp(.1, 4).toDouble();
        final relative = (((timelineMs - item.startMs) * clipSpeed) + item.sourceStartMs)
            .clamp(0, controller.value.duration.inMilliseconds).toInt();
        final previous = _lastVideoSeekMs[item.id];
        if (previous == null || (relative - previous).abs() >= 160) {
          await controller.pause();
          await controller.seekTo(Duration(milliseconds: relative));
          _lastVideoSeekMs[item.id] = relative;
        }
      }
    } catch (_) {
      // A preview seek can be interrupted by a scene change or disposal.
    } finally {
      _videoSyncInProgress = false;
    }
  }

  Future<void> _seekVideosForExport(StudioScene scene, int timelineMs) async {
    for (final item in scene.items.where((entry) => entry.kind == 'video')) {
      final controller = _videoControllers[item.id];
      if (controller == null || !controller.value.isInitialized) continue;
      final active = item.visible && timelineMs >= item.startMs &&
          timelineMs < item.startMs + item.durationMs;
      if (!active) continue;
      final clipSpeed = (_visualEffects[item.id]?.speed ?? 1).clamp(.1, 4).toDouble();
      final relative = (((timelineMs - item.startMs) * clipSpeed) + item.sourceStartMs)
          .clamp(0, controller.value.duration.inMilliseconds).toInt();
      await controller.pause();
      await controller.seekTo(Duration(milliseconds: relative));
      _lastVideoSeekMs[item.id] = relative;
    }
  }

  void _togglePreview() {
    if (_previewing) {
      _previewController.removeStatusListener(_handlePreviewStatus);
      _previewController.stop();

      setState(() {
        _previewing = false;
      });
    } else {
      _previewController.duration = Duration(
        milliseconds: _timelineDurationMs.round(),
      );
      setState(() {
        _previewing = true;
      });

      _previewController.forward(from: 0);
      _previewController.addStatusListener(_handlePreviewStatus);
    }
  }

  void _handlePreviewStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      _previewController.removeStatusListener(_handlePreviewStatus);

      setState(() {
        _previewing = false;
      });
    }
  }

  TimelineDocument _timelineFromProject() {
    final tracks = <TimelineTrack>[
      const TimelineTrack(id: 'mafix_background_track', name: 'BG', kind: TimelineTrackKind.video),
      const TimelineTrack(id: 'mafix_video_v1', name: 'V1', kind: TimelineTrackKind.video),
      const TimelineTrack(id: 'mafix_video_v2', name: 'V2', kind: TimelineTrackKind.video),
      const TimelineTrack(id: 'mafix_video_v3', name: 'V3', kind: TimelineTrackKind.video),
      const TimelineTrack(id: 'mafix_video_v4', name: 'V4', kind: TimelineTrackKind.video),
      const TimelineTrack(id: 'mafix_text_track', name: 'Text', kind: TimelineTrackKind.effect),
      const TimelineTrack(id: 'mafix_audio_track', name: 'Audio', kind: TimelineTrackKind.audio),
    ];
    final clips = <TimelineClip>[];
    var visualIndex = 0;
    for (final item in widget.project.items) {
      if (item.kind == 'background') {
        clips.add(TimelineClip(
          id: item.id,
          trackId: 'mafix_background_track',
          assetId: item.id,
          startMs: 0,
          durationMs: _timelineDurationMs.round(),
        ));
        continue;
      }
      if (item.kind == 'text') {
        clips.add(TimelineClip(
          id: item.id,
          trackId: 'mafix_text_track',
          assetId: item.id,
          startMs: item.startMs,
          durationMs: item.durationMs.clamp(1, 3600000).toInt(),
        ));
      } else {
        final trackId = 'mafix_video_v${(visualIndex % 4) + 1}';
        visualIndex++;
        clips.add(TimelineClip(
          id: item.id,
          trackId: trackId,
          assetId: item.id,
          startMs: item.startMs,
          durationMs: item.kind == 'video'
              ? item.durationMs.clamp(1, 3600000).toInt()
              : _timelineDurationMs.round(),
          sourceStartMs: item.sourceStartMs,
          speed: _visualEffects[item.id]?.speed ?? 1,
        ));
      }
    }
    for (final clip in widget.project.audioClips) {
      clips.add(TimelineClip(
        id: clip.id,
        trackId: 'mafix_audio_track',
        assetId: clip.path,
        startMs: clip.startMs,
        durationMs: clip.durationMs > 0 ? clip.durationMs : 1,
        sourceStartMs: clip.sourceStartMs,
        speed: clip.speed,
        volume: clip.volume,
      ));
    }
    return TimelineDocument(tracks: tracks, clips: clips);
  }

  Future<void> _loadAiExtensions() async {
    try {
      final bundle = await _extensionStore.load(widget.project.id);
      if (!mounted) return;
      _visualEffects
        ..clear()
        ..addAll(bundle?.effects ?? const <String, VisualEffects>{});
      setState(() => _extensionsLoaded = true);
    } catch (error) {
      if (mounted) {
        setState(() => _extensionsLoaded = true);
        _message('AI extension data could not be loaded: $error');
      }
    }
  }

  Future<void> _saveAiExtensions() async {
    final previous = await _extensionStore.load(widget.project.id);
    await _extensionStore.save(
      widget.project.id,
      StudioExtensionBundle(
        effects: _visualEffects,
        selections: previous?.selections,
        timeline: _timelineFromProject(),
      ),
    );
  }

  Future<void> _runEditorCommand(StudioCommand command) async {
    _recordUndo(force: true);
    try {
      await _commandRuntime.beginTransaction('Editor action: ${command.action}');
      await _commandRuntime.execute(command);
      await _commandRuntime.commitTransaction();
      if (mounted) {
        setState(() {});
        await _syncVideoPreview(_playheadMs.round());
      }
    } catch (error) {
      await _commandRuntime.rollbackTransaction();
      if (mounted) {
        setState(() {});
        _message('Action failed: $error');
      }
    }
  }

  Future<void> _editSelectedEffects() async {
    final item = _selected;
    if (item == null) {
      _message('Select an object first.');
      return;
    }
    final current = _visualEffects[item.id] ?? const VisualEffects();
    var flipX = current.flipX;
    var flipY = current.flipY;
    var opacity = current.opacity;
    var blur = current.blur;
    var brightness = current.brightness;
    var saturation = current.saturation;
    var contrast = current.contrast;
    var temperature = current.temperature;
    var tint = current.tint;
    var effectScaleX = current.scaleX;
    var effectScaleY = current.scaleY;
    var cropWidth = current.cropWidth;
    var cropHeight = current.cropHeight;
    var rotation = current.rotation;
    var animationSpeed = current.speed;
    var maskType = current.maskType;
    var shadowEnabled = current.shadow.enabled;
    var shadowOpacity = current.shadow.opacity;
    var shadowBlur = current.shadow.blur;
    var shadowX = current.shadow.offsetX;
    var shadowY = current.shadow.offsetY;
    var chromaEnabled = current.chromaKey.enabled;
    var chromaColor = current.chromaKey.color;
    var chromaSimilarity = current.chromaKey.similarity;
    var chromaSmoothness = current.chromaKey.smoothness;
    var chromaSpill = current.chromaKey.spill;
    final apply = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Effects · ${item.name}'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwitchListTile(title: const Text('Flip horizontally'), value: flipX,
                    onChanged: (v) => setDialogState(() => flipX = v)),
                  SwitchListTile(title: const Text('Flip vertically'), value: flipY,
                    onChanged: (v) => setDialogState(() => flipY = v)),
                  _effectSlider('Opacity', opacity, 0, 1,
                    (v) => setDialogState(() => opacity = v)),
                  _effectSlider('Blur', blur, 0, 20,
                    (v) => setDialogState(() => blur = v)),
                  _effectSlider('Brightness', brightness, 0, 2,
                    (v) => setDialogState(() => brightness = v)),
                  const Divider(),
                  const Align(alignment: Alignment.centerLeft,
                    child: Text('COLOR GRADING', style: TextStyle(fontWeight: FontWeight.bold))),
                  _effectSlider('Saturation', saturation, 0, 2,
                    (v) => setDialogState(() => saturation = v)),
                  _effectSlider('Contrast', contrast, 0, 2,
                    (v) => setDialogState(() => contrast = v)),
                  _effectSlider('Temperature', temperature, -1, 1,
                    (v) => setDialogState(() => temperature = v)),
                  _effectSlider('Tint', tint, -1, 1,
                    (v) => setDialogState(() => tint = v)),
                  _effectSlider('Scale X', effectScaleX, .1, 4,
                    (v) => setDialogState(() => effectScaleX = v)),
                  _effectSlider('Scale Y', effectScaleY, .1, 4,
                    (v) => setDialogState(() => effectScaleY = v)),
                  _effectSlider('Crop width', cropWidth, .2, 1,
                    (v) => setDialogState(() => cropWidth = v)),
                  _effectSlider('Crop height', cropHeight, .2, 1,
                    (v) => setDialogState(() => cropHeight = v)),
                  _effectSlider('Effect rotation', rotation, -180, 180,
                    (v) => setDialogState(() => rotation = v)),
                  _effectSlider(item.kind == 'video' ? 'Video playback speed' : 'Object animation speed', animationSpeed, item.kind == 'video' ? .5 : .1, item.kind == 'video' ? 2 : 4,
                    (v) => setDialogState(() => animationSpeed = v)),
                  const Divider(),
                  const Align(alignment: Alignment.centerLeft,
                    child: Text('MASK', style: TextStyle(fontWeight: FontWeight.bold))),
                  DropdownButtonFormField<String>(
                    value: maskType,
                    decoration: const InputDecoration(labelText: 'Mask shape'),
                    items: const [
                      DropdownMenuItem(value: 'none', child: Text('None')),
                      DropdownMenuItem(value: 'circle', child: Text('Circle / Oval')),
                      DropdownMenuItem(value: 'rounded', child: Text('Rounded rectangle')),
                    ],
                    onChanged: (value) => setDialogState(() => maskType = value ?? 'none'),
                  ),
                  const Divider(),
                  const Align(alignment: Alignment.centerLeft,
                    child: Text('DROP SHADOW', style: TextStyle(fontWeight: FontWeight.bold))),
                  SwitchListTile(title: const Text('Enable shadow'), value: shadowEnabled,
                    onChanged: (v) => setDialogState(() => shadowEnabled = v)),
                  _effectSlider('Shadow opacity', shadowOpacity, 0, 1,
                    (v) => setDialogState(() => shadowOpacity = v)),
                  _effectSlider('Shadow blur', shadowBlur, 0, 100,
                    (v) => setDialogState(() => shadowBlur = v)),
                  _effectSlider('Shadow X offset', shadowX, -50, 50,
                    (v) => setDialogState(() => shadowX = v)),
                  _effectSlider('Shadow Y offset', shadowY, -50, 50,
                    (v) => setDialogState(() => shadowY = v)),
                  if (item.source.startsWith('file:') && item.kind != 'video') ...[
                    const Divider(),
                    const Align(alignment: Alignment.centerLeft,
                      child: Text('CHROMA KEY', style: TextStyle(fontWeight: FontWeight.bold))),
                    SwitchListTile(title: const Text('Remove key color'), value: chromaEnabled,
                      onChanged: (v) => setDialogState(() => chromaEnabled = v)),
                    TextFormField(
                      key: ValueKey(chromaColor),
                      initialValue: chromaColor,
                      decoration: const InputDecoration(labelText: 'Key color (HEX)', hintText: '#00FF00'),
                      onChanged: (v) => chromaColor = v.trim(),
                    ),
                    _effectSlider('Threshold / similarity', chromaSimilarity, 0, 1,
                      (v) => setDialogState(() => chromaSimilarity = v)),
                    _effectSlider('Edge smoothness', chromaSmoothness, .001, 1,
                      (v) => setDialogState(() => chromaSmoothness = v)),
                    _effectSlider('Spill suppression', chromaSpill, 0, 1,
                      (v) => setDialogState(() => chromaSpill = v)),
                  ] else
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('Chroma Key is available for uploaded image layers.',
                        style: TextStyle(fontSize: 11, color: Colors.white60)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            TextButton(onPressed: () => setDialogState(() {
              flipX = false; flipY = false; opacity = 1; blur = 0; brightness = 1;
              saturation = 1; contrast = 1; temperature = 0; tint = 0; rotation = 0;
              maskType = 'none'; animationSpeed = 1;
              effectScaleX = 1; effectScaleY = 1; cropWidth = 1; cropHeight = 1;
              shadowEnabled = false; shadowOpacity = .6; shadowBlur = 12;
              shadowX = 4; shadowY = 4;
              chromaEnabled = false; chromaColor = '#00FF00';
              chromaSimilarity = .25; chromaSmoothness = .1; chromaSpill = 0;
            }), child: const Text('Reset')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Apply')),
          ],
        ),
      ),
    );
    if (apply != true || !mounted) return;
    if (chromaEnabled && !RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(chromaColor)) {
      _message('Chroma Key color must be a 6-digit HEX value, e.g. #00FF00.');
      return;
    }
    await _runEditorCommand(StudioCommand(
      action: 'object.set_visual',
      targetId: item.id,
      params: <String, dynamic>{
        'flipX': flipX, 'flipY': flipY, 'opacity': opacity,
        'blur': blur, 'brightness': brightness, 'saturation': saturation,
        'contrast': contrast, 'temperature': temperature, 'tint': tint,
        'rotation': rotation, 'maskType': maskType, 'speed': animationSpeed,
        'scaleX': effectScaleX, 'scaleY': effectScaleY,
        'cropWidth': cropWidth, 'cropHeight': cropHeight,
        'shadowEnabled': shadowEnabled, 'shadowOpacity': shadowOpacity,
        'shadowBlur': shadowBlur, 'shadowOffsetX': shadowX, 'shadowOffsetY': shadowY,
        'chromaKeyEnabled': chromaEnabled, 'chromaKeyColor': chromaColor,
        'chromaKeySimilarity': chromaSimilarity,
        'chromaKeySmoothness': chromaSmoothness, 'chromaKeySpill': chromaSpill,
      },
    ));
  }

  Widget _effectSlider(String label, double value, double min, double max,
      ValueChanged<double> onChanged) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [Expanded(child: Text(label)), Text(value.toStringAsFixed(2))]),
        Slider(value: value.clamp(min, max).toDouble(), min: min, max: max, onChanged: onChanged),
      ],
    );
  }

  TimelineDocument _currentAudioTimeline() => _timelineFromProject();

  Future<void> _applyAudioTimeline(TimelineDocument document) async {
    final validation = _timelineValidator.validate(document, maximumDurationMs: 3600000);
    if (!validation.isValid) {
      _message('Timeline error: ${validation.errors.first.message}');
      return;
    }
    _recordUndo(force: true);
    final oldById = {for (final clip in widget.project.audioClips) clip.id: clip};
    final updated = <StudioAudioClip>[];
    for (final clip in document.clips.where((entry) => entry.trackId == 'mafix_audio_track')) {
      final old = oldById[clip.id];
      updated.add(StudioAudioClip(
        id: clip.id,
        name: old?.name ?? 'Audio split',
        path: clip.assetId,
        startMs: clip.startMs,
        durationMs: clip.durationMs,
        volume: clip.volume,
        sourceStartMs: clip.sourceStartMs,
        speed: clip.speed,
      ));
    }
    setState(() {
      widget.project.audioClips
        ..clear()
        ..addAll(updated);
    });
    await _persistProject();
    await _saveAiExtensions();
    if (_activeAudioId != null) {
      final active = _activeAudio;
      if (active != null) await _loadAudio(active);
    }
  }

  Future<void> _editAudioTimelineClip(StudioAudioClip clip) async {
    final start = TextEditingController(text: '${clip.startMs}');
    final source = TextEditingController(text: '${clip.sourceStartMs}');
    final duration = TextEditingController(text: '${clip.durationMs}');
    var volume = clip.volume;
    var speed = clip.speed;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Edit audio · ${clip.name}'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: start, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Timeline start (ms)')),
            TextField(controller: source, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Source start / trim (ms)')),
            TextField(controller: duration, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Duration (ms)')),
            _effectSlider('Volume', volume, 0, 1, (v) => setDialogState(() => volume = v)),
            _effectSlider('Playback speed', speed, .5, 2, (v) => setDialogState(() => speed = v)),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (result == true && mounted) {
      final startMs = int.tryParse(start.text);
      final sourceMs = int.tryParse(source.text);
      final durationMs = int.tryParse(duration.text);
      if (startMs == null || sourceMs == null || durationMs == null ||
          startMs < 0 || sourceMs < 0 || durationMs <= 0) {
        _message('Enter valid non-negative start/source and positive duration values.');
      } else {
        try {
          var timeline = _timelineEngine.trimClip(
            _currentAudioTimeline(), clipId: clip.id,
            startMs: startMs, sourceStartMs: sourceMs, durationMs: durationMs,
          );
          timeline = _timelineEngine.setAudioVolume(timeline, clipId: clip.id, volume: volume);
          timeline = _timelineEngine.setAudioSpeed(timeline, clipId: clip.id, speed: speed);
          await _applyAudioTimeline(timeline);
        } catch (error) {
          _message('Audio edit failed: $error');
        }
      }
    }
    start.dispose(); source.dispose(); duration.dispose();
  }

  Future<void> _splitAudioAtPlayhead(StudioAudioClip clip) async {
    try {
      final rightId = 'audio_${DateTime.now().microsecondsSinceEpoch}';
      final split = _timelineEngine.splitClip(
        _currentAudioTimeline(), clipId: clip.id,
        splitAtMs: _playheadMs.round(), rightClipId: rightId,
      );
      await _applyAudioTimeline(split);
      _message('Audio clip split at ${_playheadMs.round()} ms.');
    } catch (error) {
      _message('Cannot split here: $error');
    }
  }

  Widget _audioTimelinePanel() {
    if (widget.project.audioClips.isEmpty) return const SizedBox.shrink();
    return Container(
      color: const Color(0xFF111820),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('AUDIO TIMELINE · MOVE / TRIM / SPLIT / VOLUME',
          style: TextStyle(fontSize: 9, color: Colors.white70, fontWeight: FontWeight.bold)),
        for (final clip in widget.project.audioClips)
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Row(children: [
              Expanded(child: SizedBox(height: 28, child: LayoutBuilder(builder: (context, constraints) {
                final width = constraints.maxWidth;
                final total = _projectDurationMs.clamp(1000.0, 3600000.0).toDouble();
                final left = (clip.startMs / total * width).clamp(0.0, width).toDouble();
                final barWidth = (clip.durationMs / total * width)
                    .clamp(0.0, (width - left).clamp(0.0, width)).toDouble();
                return Stack(fit: StackFit.expand, children: [
                  if (barWidth > 0)
                    Positioned(left: left, top: 5, bottom: 5, width: barWidth,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        decoration: BoxDecoration(color: const Color(0xFF5B7044), borderRadius: BorderRadius.circular(4)),
                        alignment: Alignment.centerLeft,
                        child: Text('${clip.name} · ${clip.speed.toStringAsFixed(2)}×', maxLines: 1,
                          overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 8, color: Colors.white)),
                      )),
                ]);
              }))),
              IconButton(tooltip: 'Move / trim / volume', visualDensity: VisualDensity.compact,
                onPressed: _exporting ? null : () => _editAudioTimelineClip(clip),
                icon: const Icon(Icons.tune, size: 17)),
              IconButton(tooltip: 'Split at playhead', visualDensity: VisualDensity.compact,
                onPressed: _exporting ? null : () => _splitAudioAtPlayhead(clip),
                icon: const Icon(Icons.content_cut, size: 17)),
            ]),
          ),
      ]),
    );
  }

  Future<void> _setCharacterMotion(String? value) async {
    final item = _selected;

    if (item == null || value == null) return;

    setState(() {
      _writePose(item, motion: value);
    });

    await _persistProject();
  }

  Future<void> _setCharacterExpression(String? value) async {
    final item = _selected;

    if (item == null || value == null) return;

    setState(() {
      _writePose(item, expression: value);
    });

    await _persistProject();
  }

  StudioItem? get _selected {
    for (final item in widget.project.items) {
      if (item.id == _selectedId) {
        return item;
      }
    }

    return null;
  }

  String _encodeEffects() => jsonEncode(_visualEffects.map((id, effect) => MapEntry(id, effect.toJson())));

  void _restoreEffects(String encoded) {
    final raw = jsonDecode(encoded);
    _visualEffects.clear();
    if (raw is Map) {
      for (final entry in raw.entries) {
        if (entry.key is String && entry.value is Map) {
          _visualEffects[entry.key as String] = VisualEffects.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }
  }

  void _recordUndo({bool force = false}) {
    _editRevision++;
    final now = DateTime.now();
    final previous = _lastUndoCapture;
    if (!force && previous != null &&
        now.difference(previous) < const Duration(milliseconds: 350)) {
      return;
    }
    _undoHistory.add(widget.project.encode());
    _undoEffectHistory.add(_encodeEffects());
    if (_undoHistory.length > 30) _undoHistory.removeAt(0);
    if (_undoEffectHistory.length > 30) _undoEffectHistory.removeAt(0);
    _redoHistory.clear();
    _redoEffectHistory.clear();
    _lastUndoCapture = now;
  }

  Future<void> _undo() async {
    if (_undoHistory.isEmpty || _exporting) return;
    _redoHistory.add(widget.project.encode());
    _redoEffectHistory.add(_encodeEffects());
    final snapshot = StudioProject.decode(_undoHistory.removeLast());
    if (_undoEffectHistory.isNotEmpty) _restoreEffects(_undoEffectHistory.removeLast());
    setState(() {
      widget.project.restoreFrom(snapshot);
      _selectedId = null;
      _multiSelectedIds.clear();
      _commandRuntime.selection.clear();
      _playheadMs = 0;
      _activeAudioId = null;
      _audioPlaying = false;
    });
    await _audioPlayer.stop();
    _previewController.duration = Duration(milliseconds: _timelineDurationMs.round());
    await _loadProjectVideos();
    await _persistProject();
    await _saveAiExtensions();
  }

  Future<void> _redo() async {
    if (_redoHistory.isEmpty || _exporting) return;
    _undoHistory.add(widget.project.encode());
    _undoEffectHistory.add(_encodeEffects());
    final effectSnapshot = _redoEffectHistory.isNotEmpty ? _redoEffectHistory.removeLast() : null;
    final snapshot = StudioProject.decode(_redoHistory.removeLast());
    if (effectSnapshot != null) _restoreEffects(effectSnapshot);
    setState(() {
      widget.project.restoreFrom(snapshot);
      _selectedId = null;
      _multiSelectedIds.clear();
      _commandRuntime.selection.clear();
      _playheadMs = 0;
      _activeAudioId = null;
      _audioPlaying = false;
    });
    await _audioPlayer.stop();
    _previewController.duration = Duration(milliseconds: _timelineDurationMs.round());
    await _loadProjectVideos();
    await _persistProject();
    await _saveAiExtensions();
  }

  void _moveSelectedLayer(int direction) {
    final item = _selected;
    if (item == null || item.kind == 'background' || item.locked) return;
    final foreground = widget.project.items
        .where((entry) => entry.kind != 'background')
        .toList();
    final index = foreground.indexWhere((entry) => entry.id == item.id);
    final nextIndex = index + direction;
    if (index < 0 || nextIndex < 0 || nextIndex >= foreground.length) return;
    final other = foreground[nextIndex];
    _recordUndo(force: true);
    setState(() {
      final items = widget.project.items;
      final itemIndex = items.indexOf(item);
      final otherIndex = items.indexOf(other);
      items[itemIndex] = other;
      items[otherIndex] = item;
    });
    _persistProject();
  }

  Future<void> _switchScene(String? sceneId) async {
    if (sceneId == null || sceneId == widget.project.activeSceneId) return;
    if (_previewing) {
      _previewController.stop();
    }
    await _audioPlayer.stop();
    widget.project.selectScene(sceneId);
    if (!mounted) return;
    setState(() {
      _selectedId = null;
      _multiSelectedIds.clear();
      _commandRuntime.selection.clear();
      _playheadMs = 0;
      _previewing = false;
      _activeAudioId = null;
    });
    _previewController.duration = Duration(milliseconds: _timelineDurationMs.round());
    await _loadProjectVideos();
    await _save();
  }

  Future<void> _addScene() async {
    _recordUndo(force: true);
    final scene = widget.project.addScene();
    if (!mounted) return;
    setState(() {
      _selectedId = null;
      _multiSelectedIds.clear();
      _commandRuntime.selection.clear();
      _playheadMs = 0;
      _previewing = false;
    });
    _previewController.duration = Duration(milliseconds: _timelineDurationMs.round());
    await _save();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${scene.name} an ƙara')),
    );
  }

  Future<void> _duplicateScene() async {
    _recordUndo(force: true);
    final scene = widget.project.duplicateActiveScene();
    if (!mounted) return;
    setState(() {
      _selectedId = null;
      _multiSelectedIds.clear();
      _commandRuntime.selection.clear();
      _playheadMs = 0;
      _previewing = false;
    });
    _previewController.duration = Duration(milliseconds: _timelineDurationMs.round());
    await _save();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${scene.name} an kwafa')),
    );
  }

  Future<void> _deleteScene() async {
    if (widget.project.scenes.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dole ne a bar aƙalla scene guda ɗaya.')),
      );
      return;
    }
    final sceneName = widget.project.activeScene.name;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete scene?'),
        content: Text('Kana son goge "$sceneName" da duk abubuwan da ke cikinsa?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _recordUndo(force: true);
    widget.project.removeActiveScene();
    setState(() {
      _selectedId = null;
      _multiSelectedIds.clear();
      _commandRuntime.selection.clear();
      _playheadMs = 0;
      _previewing = false;
    });
    _previewController.duration = Duration(milliseconds: _timelineDurationMs.round());
    await _save();
  }

  void _syncLinkedVideoAudioOffsets() {
    var sceneOffsetMs = 0;
    for (final scene in widget.project.scenes) {
      final sceneDurationMs = scene.durationMs.clamp(1000, 120000).toInt();
      for (final item in scene.items.where((entry) => entry.kind == 'video')) {
        if (item.startMs >= sceneDurationMs) item.startMs = sceneDurationMs - 1;
        final remainingSceneMs = sceneDurationMs - item.startMs;
        var maximumDurationMs = remainingSceneMs;
        if (item.sourceDurationMs > 0) {
          final sourceRemainingMs = (item.sourceDurationMs - item.sourceStartMs).clamp(1, item.sourceDurationMs);
          final speed = (_visualEffects[item.id]?.speed ?? 1).clamp(.5, 2).toDouble();
          final maximumBySource = (sourceRemainingMs / speed).floor();
          if (maximumBySource < maximumDurationMs) maximumDurationMs = maximumBySource;
        }
        if (maximumDurationMs < 1) maximumDurationMs = 1;
        if (item.durationMs > maximumDurationMs) item.durationMs = maximumDurationMs;
        for (final audio in widget.project.audioClips.where((clip) => clip.id == '${item.id}_audio')) {
          audio
            ..startMs = sceneOffsetMs + item.startMs
            ..sourceStartMs = item.sourceStartMs
            ..durationMs = item.durationMs;
        }
      }
      sceneOffsetMs += sceneDurationMs;
    }
  }

  Future<void> _editSceneDuration() async {
    final scene = widget.project.activeScene;
    final controller = TextEditingController(
      text: (scene.durationMs / 1000).toStringAsFixed(1),
    );
    final seconds = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Scene duration'),
        content: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Seconds (1–120)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final value = double.tryParse(controller.text.trim());
              if (value == null || !value.isFinite || value < 1 || value > 120) {
                return;
              }
              Navigator.pop(dialogContext, value);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (seconds == null || !mounted) return;
    _recordUndo(force: true);
    setState(() {
      scene.durationMs = (seconds * 1000).round();
      scene.fadeInMs = scene.fadeInMs.clamp(0, scene.durationMs).toInt();
      scene.fadeOutMs = scene.fadeOutMs.clamp(0, scene.durationMs).toInt();
      _syncLinkedVideoAudioOffsets();
      _playheadMs = _playheadMs.clamp(0, _timelineDurationMs).toDouble();
      _previewController.duration = Duration(
          milliseconds: scene.durationMs.clamp(1000, 120000).toInt(),
        );
    });
    await _save();
  }

  Future<void> _editSceneTransitions() async {
    final scene = widget.project.activeScene;
    var fadeIn = scene.fadeInMs.toDouble();
    var fadeOut = scene.fadeOutMs.toDouble();
    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Scene transitions'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _effectSlider('Fade in (ms)', fadeIn, 0, 3000,
                (v) => setDialogState(() => fadeIn = v)),
              _effectSlider('Fade out (ms)', fadeOut, 0, 3000,
                (v) => setDialogState(() => fadeOut = v)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Apply')),
          ],
        ),
      ),
    );
    if (save != true || !mounted) return;
    _recordUndo(force: true);
    setState(() {
      scene.fadeInMs = fadeIn.round().clamp(0, scene.durationMs).toInt();
      scene.fadeOutMs = fadeOut.round().clamp(0, scene.durationMs).toInt();
    });
    await _save();
  }

  Widget _sceneBar() {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      color: const Color(0xFF171C24),
      child: Row(
        children: [
          const Icon(Icons.movie_filter_outlined, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButton<String>(
              value: widget.project.activeSceneId,
              isExpanded: true,
              underline: const SizedBox.shrink(),
              items: widget.project.scenes.map((scene) => DropdownMenuItem(
                value: scene.id,
                child: Text(
                  '${scene.name}  ·  ${scene.items.length} items',
                  overflow: TextOverflow.ellipsis,
                ),
              )).toList(),
              onChanged: _switchScene,
            ),
          ),
          IconButton(
            tooltip: 'Set scene duration',
            visualDensity: VisualDensity.compact,
            onPressed: _exporting ? null : _editSceneDuration,
            icon: const Icon(Icons.timer_outlined, size: 19),
          ),
          IconButton(
            tooltip: 'Scene transitions',
            visualDensity: VisualDensity.compact,
            onPressed: _exporting ? null : _editSceneTransitions,
            icon: const Icon(Icons.animation, size: 19),
          ),
          IconButton(
            tooltip: 'Add scene',
            visualDensity: VisualDensity.compact,
            onPressed: _exporting ? null : _addScene,
            icon: const Icon(Icons.add_box_outlined, size: 20),
          ),
          IconButton(
            tooltip: 'Duplicate scene',
            visualDensity: VisualDensity.compact,
            onPressed: _exporting ? null : _duplicateScene,
            icon: const Icon(Icons.content_copy, size: 18),
          ),
          IconButton(
            tooltip: 'Delete scene',
            visualDensity: VisualDensity.compact,
            onPressed: _exporting || widget.project.scenes.length <= 1
                ? null
                : _deleteScene,
            icon: const Icon(Icons.delete_outline, size: 19),
          ),
        ],
      ),
    );
  }

  Future<void> _persistProject() async {
    while (true) {
      final inFlight = _saveFuture;
      if (inFlight != null) {
        await inFlight;
        continue;
      }

      final revisionBeingSaved = _editRevision;
      final operation = _store.save(widget.project);
      _saveFuture = operation;
      try {
        await operation;
        _savedRevision = revisionBeingSaved;
      } finally {
        if (identical(_saveFuture, operation)) _saveFuture = null;
      }

      if (_savedRevision == _editRevision) return;
    }
  }

  Future<void> _autoSave() async {
    if (!mounted || _exporting || _savedRevision == _editRevision) return;
    try {
      await _persistProject();
    } catch (error) {
      if (mounted) _message('Autosave failed: $error');
    }
  }

  Future<void> _save() async {
    if (!mounted) return;

    setState(() {
      _saving = true;
    });

    try {
      await _persistProject();

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Project saved on this device'),
        ),
      );
    } catch (error) {
      if (mounted) {
        _message('Could not save project: $error');
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Future<void> _addBuiltin(_AssetDef asset) async {
    final item = StudioItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: asset.name,
      kind: asset.kind,
      source: asset.source,
      x: .5,
      y: asset.kind == 'background' ? .5 : .65,
      scale: asset.kind == 'background' ? 1 : .75,
      renderTier: asset.kind == 'character' ? _characterTier : 'Studio',
    );

    _recordUndo(force: true);
    setState(() {
      if (asset.kind == 'background') {
        widget.project.items.removeWhere(
          (element) => element.kind == 'background',
        );

        widget.project.items.insert(0, item);
      } else {
        widget.project.items.add(item);
      }

      _selectedId = item.id;
    });

    await _persistProject();
  }

  Future<void> _editTextOverlay([StudioItem? existing]) async {
    final text = TextEditingController(text: existing?.source ?? 'Your text');
    final color = TextEditingController(text: existing?.textColor ?? '#FFFFFF');
    final start = TextEditingController(
      text: ((existing?.startMs ?? 0) / 1000).toStringAsFixed(1),
    );
    final duration = TextEditingController(
      text: ((existing?.durationMs ?? 5000) / 1000).toStringAsFixed(1),
    );
    var fontSize = existing?.textFontSize ?? 28.0;
    var bold = existing?.textBold ?? true;
    var outline = existing?.textOutline ?? true;
    var align = existing?.textAlign ?? 'center';
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Add text / subtitle' : 'Edit text'),
          content: SizedBox(
            width: 360,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: text,
                    minLines: 2,
                    maxLines: 5,
                    decoration: const InputDecoration(labelText: 'Text / subtitle'),
                  ),
                  TextField(
                    controller: color,
                    decoration: const InputDecoration(labelText: 'Text color (HEX)'),
                  ),
                  _effectSlider('Font size', fontSize, 8, 96,
                    (v) => setDialogState(() => fontSize = v)),
                  SwitchListTile(
                    title: const Text('Bold'), value: bold,
                    onChanged: (v) => setDialogState(() => bold = v),
                  ),
                  SwitchListTile(
                    title: const Text('Black outline'), value: outline,
                    onChanged: (v) => setDialogState(() => outline = v),
                  ),
                  DropdownButtonFormField<String>(
                    value: align,
                    decoration: const InputDecoration(labelText: 'Alignment'),
                    items: const [
                      DropdownMenuItem(value: 'left', child: Text('Left')),
                      DropdownMenuItem(value: 'center', child: Text('Center')),
                      DropdownMenuItem(value: 'right', child: Text('Right')),
                    ],
                    onChanged: (v) => setDialogState(() => align = v ?? 'center'),
                  ),
                  TextField(
                    controller: start,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Start time (seconds)'),
                  ),
                  TextField(
                    controller: duration,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Duration (seconds)'),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final textValue = text.text.trim();
    final colorValue = color.text.trim();
    final startValue = double.tryParse(start.text.trim());
    final durationValue = double.tryParse(duration.text.trim());
    text.dispose();
    color.dispose();
    start.dispose();
    duration.dispose();
    if (result != true || !mounted) return;
    if (textValue.isEmpty ||
        !RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(colorValue) ||
        startValue == null || !startValue.isFinite || startValue < 0 ||
        durationValue == null || !durationValue.isFinite || durationValue <= 0) {
      _message('Enter text, a valid HEX color, start time and positive duration.');
      return;
    }
    _recordUndo(force: true);
    setState(() {
      if (existing != null) {
        existing
          ..source = textValue
          ..textColor = colorValue.startsWith('#') ? colorValue : '#$colorValue'
          ..textFontSize = fontSize
          ..textBold = bold
          ..textOutline = outline
          ..textAlign = align
          ..startMs = (startValue * 1000).round()
          ..durationMs = (durationValue * 1000).round();
        _selectedId = existing.id;
      } else {
        final item = StudioItem(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          name: 'Text / Subtitle',
          kind: 'text',
          source: textValue,
          x: .5,
          y: .82,
          textColor: colorValue.startsWith('#') ? colorValue : '#$colorValue',
          textFontSize: fontSize,
          textBold: bold,
          textOutline: outline,
          textAlign: align,
          startMs: (startValue * 1000).round(),
          durationMs: (durationValue * 1000).round(),
        );
        widget.project.items.add(item);
        _selectedId = item.id;
      }
    });
    await _persistProject();
    await _saveAiExtensions();
  }

  Future<void> _copyPickedFile(PlatformFile picked, File target) async {
    final sourcePath = picked.path;
    if (sourcePath != null && sourcePath.isNotEmpty) {
      final source = File(sourcePath);
      if (await source.exists()) {
        await source.copy(target.path);
        return;
      }
    }
    final sink = target.openWrite();
    try {
      await for (final chunk in picked.readAsByteStream()) {
        sink.add(chunk);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (!await target.exists() || await target.length() == 0) {
      throw StateError('The selected file could not be copied into app storage.');
    }
  }

  Future<void> _importImage() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
      );

      if (picked == null || !mounted) return;

      final root = await getApplicationDocumentsDirectory();

      if (!mounted) return;

      final dir = Directory('${root.path}/mafix_assets');

      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      if (!mounted) return;

      final ext = picked.path.contains('.')
          ? picked.path.split('.').last
          : 'png';

      final target = File(
        '${dir.path}/${DateTime.now().microsecondsSinceEpoch}.$ext',
      );

      await File(picked.path).copy(target.path);

      if (!mounted) return;

      final kind = switch (_libraryTab) {
        'Scenes' => 'background',
        'Props' => 'prop',
        _ => 'character',
      };

      final item = StudioItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: picked.name,
        kind: kind,
        source: 'file:${target.path}',
        scale: kind == 'background' ? 1 : .7,
        y: kind == 'background' ? .5 : .65,
      );

      _recordUndo(force: true);
      setState(() {
        if (kind == 'background') {
          widget.project.items.removeWhere(
            (element) => element.kind == 'background',
          );

          widget.project.items.insert(0, item);
        } else {
          widget.project.items.add(item);
        }

        _selectedId = item.id;
      });

      await _persistProject();
    } catch (error) {
      if (mounted) {
        _message('Could not import image: $error');
      }
    }
  }

  Future<void> _importVideo() async {
    VideoPlayerController? pendingController;
    try {
      final files = await FilePicker.pickFiles(type: FileType.video, allowMultiple: false);
      if (files.isEmpty || !mounted) return;
      final picked = files.single;
      final root = await getApplicationDocumentsDirectory();
      final directory = Directory('${root.path}/mafix_assets');
      await directory.create(recursive: true);
      final extension = picked.extension ?? (picked.name.contains('.') ? picked.name.split('.').last : 'mp4');
      final target = File('${directory.path}/${DateTime.now().microsecondsSinceEpoch}.$extension');
      await _copyPickedFile(picked, target);
      final controller = VideoPlayerController.file(target);
      pendingController = controller;
      await controller.initialize();
      await controller.setVolume(0);
      final sourceDurationMs = controller.value.duration.inMilliseconds;
      if (sourceDurationMs <= 0) {
        throw StateError('The selected video has no readable duration.');
      }
      final availableMs = (_timelineDurationMs.round() - _playheadMs.round()).clamp(1, 120000).toInt();
      final durationMs = sourceDurationMs < availableMs ? sourceDurationMs : availableMs;
      final item = StudioItem(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: picked.name,
        kind: 'video',
        source: 'file:${target.path}',
        x: .5,
        y: .5,
        scale: .85,
        startMs: _playheadMs.round(),
        durationMs: durationMs,
        sourceDurationMs: sourceDurationMs,
      );
      _recordUndo(force: true);
      _videoControllers[item.id] = controller;
      pendingController = null;
      _lastVideoSeekMs.remove(item.id);
      String? extractedAudioPath;
      final audioFile = File('${directory.path}/${item.id}_audio.m4a');
      try {
        final audioSession = await FFmpegKit.executeWithArguments(<String>[
          '-y', '-hide_banner', '-loglevel', 'error', '-i', target.path,
          '-map', '0:a:0', '-vn', '-c:a', 'aac', '-b:a', '128k', audioFile.path,
        ]);
        final audioCode = await audioSession.getReturnCode();
        if (ReturnCode.isSuccess(audioCode) && await audioFile.exists() && await audioFile.length() > 0) {
          extractedAudioPath = audioFile.path;
        } else if (await audioFile.exists()) {
          await audioFile.delete();
        }
      } catch (_) {
        if (await audioFile.exists()) await audioFile.delete();
      }
      if (!mounted) {
        _videoControllers.remove(item.id);
        await controller.dispose();
        return;
      }
      setState(() {
        widget.project.items.add(item);
        if (extractedAudioPath != null) {
          widget.project.audioClips.add(StudioAudioClip(
            id: '${item.id}_audio',
            name: '${picked.name} audio',
            path: extractedAudioPath,
            startMs: _activeSceneStartOffsetMs + item.startMs,
            durationMs: durationMs,
          ));
        }
        _selectedId = item.id;
      });
      await _persistProject();
      await _saveAiExtensions();
      await _syncVideoPreview(_playheadMs.round());
      _message(extractedAudioPath == null
          ? 'Video added. No audio stream was found in this video.'
          : 'Video and its extracted audio added to editable timeline tracks.');
    } catch (error) {
      await pendingController?.dispose();
      if (mounted) _message('Could not import video: $error');
    }
  }

  Future<void> _splitVideoAtPlayhead(StudioItem item) async {
    final splitAt = _playheadMs.round();
    final leftDuration = splitAt - item.startMs;
    final rightDuration = item.startMs + item.durationMs - splitAt;
    if (leftDuration <= 0 || rightDuration <= 0) {
      _message('Move the playhead inside the selected video clip before splitting.');
      return;
    }
    final speed = (_visualEffects[item.id]?.speed ?? 1).clamp(.1, 4).toDouble();
    final newId = 'video_${DateTime.now().microsecondsSinceEpoch}';
    final right = StudioItem.fromJson(<String, dynamic>{
      ...item.toJson(),
      'id': newId,
      'name': '${item.name} (split)',
      'startMs': splitAt,
      'durationMs': rightDuration,
      'sourceStartMs': item.sourceStartMs + (leftDuration * speed).round(),
    });
    final sourceFile = File(item.source.substring(5));
    final nextController = VideoPlayerController.file(sourceFile);
    try {
      await nextController.initialize();
      await nextController.setVolume(0);
      if (!mounted) {
        await nextController.dispose();
        return;
      }
      _recordUndo(force: true);
      StudioAudioClip? linkedAudio;
      for (final clip in widget.project.audioClips) {
        if (clip.id == '${item.id}_audio') { linkedAudio = clip; break; }
      }
      final audioToSplit = linkedAudio;
      setState(() {
        item.durationMs = leftDuration;
        widget.project.items.add(right);
        if (audioToSplit != null) {
          final rightAudio = StudioAudioClip(
            id: '${newId}_audio',
            name: '${audioToSplit.name} (split)',
            path: audioToSplit.path,
            startMs: _activeSceneStartOffsetMs + splitAt,
            durationMs: rightDuration,
            sourceStartMs: audioToSplit.sourceStartMs + (leftDuration * audioToSplit.speed).round(),
            volume: audioToSplit.volume,
            speed: audioToSplit.speed,
          );
          audioToSplit.durationMs = leftDuration;
          widget.project.audioClips.add(rightAudio);
        }
        _videoControllers[newId] = nextController;
        _visualEffects[newId] = _visualEffects[item.id] ?? const VisualEffects();
        _selectedId = newId;
        _multiSelectedIds..clear()..add(newId);
      });
      await _persistProject();
      await _saveAiExtensions();
      await _syncVideoPreview(_playheadMs.round());
      _message('Video clip split into two editable clips.');
    } catch (error) {
      await nextController.dispose();
      if (mounted) _message('Could not split video: $error');
    }
  }

  Future<void> _editVideoClipTiming(StudioItem item) async {
    final controller = _videoControllers[item.id];
    if (controller == null || !controller.value.isInitialized) {
      _message('Video source is unavailable. Re-import the video to edit it.');
      return;
    }
    final start = TextEditingController(text: (item.startMs / 1000).toStringAsFixed(2));
    final source = TextEditingController(text: (item.sourceStartMs / 1000).toStringAsFixed(2));
    final duration = TextEditingController(text: (item.durationMs / 1000).toStringAsFixed(2));
    final values = await showDialog<List<double>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Video clip timing'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: start, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Timeline start (seconds)')),
          TextField(controller: source, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Source in-point (seconds)')),
          TextField(controller: duration, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Clip duration (seconds)')),
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('Source duration: ${(controller.value.duration.inMilliseconds / 1000).toStringAsFixed(2)}s', style: const TextStyle(fontSize: 11, color: Colors.white60))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            final a = double.tryParse(start.text.trim());
            final b = double.tryParse(source.text.trim());
            final c = double.tryParse(duration.text.trim());
            if (a == null || b == null || c == null || !a.isFinite || !b.isFinite || !c.isFinite || a < 0 || b < 0 || c <= 0 || (a + c) * 1000 > _timelineDurationMs + 1 || (b + c * (_visualEffects[item.id]?.speed ?? 1)) * 1000 > controller.value.duration.inMilliseconds + 1) return;
            Navigator.pop(dialogContext, <double>[a, b, c]);
          }, child: const Text('Apply')),
        ],
      ),
    );
    start.dispose(); source.dispose(); duration.dispose();
    if (values == null || !mounted) return;
    _recordUndo(force: true);
    setState(() {
      item
        ..startMs = (values[0] * 1000).round()
        ..sourceStartMs = (values[1] * 1000).round()
        ..durationMs = (values[2] * 1000).round();
      for (final audio in widget.project.audioClips.where((clip) => clip.id == '${item.id}_audio')) {
        audio
          ..startMs = _activeSceneStartOffsetMs + item.startMs
          ..sourceStartMs = item.sourceStartMs
          ..durationMs = item.durationMs;
      }
      _lastVideoSeekMs.remove(item.id);
    });
    await _persistProject();
    await _syncVideoPreview(_playheadMs.round());
  }

  Future<void> _resetSelectedTransform() async {
    final item = _selected;
    if (item == null || item.locked) return;
    _recordUndo(force: true);
    setState(() {
      item
        ..x = .5
        ..y = .5
        ..scale = 1
        ..rotation = 0
        ..motion = 'Idle'
        ..expression = 'Neutral'
        ..keyframes.clear();
    });
    await _persistProject();
  }

  Future<void> _removeSelected() async {
    final removedId = _selectedId;
    if (removedId == null) return;
    _recordUndo(force: true);

    setState(() {
      widget.project.items.removeWhere(
        (item) => item.id == _selectedId,
      );

      _selectedId = null;
      _multiSelectedIds.remove(removedId);
      _commandRuntime.selection.removeMissing(
        widget.project.items.map((item) => item.id).toSet(),
      );
    });

    _visualEffects.remove(removedId);
    _lastVideoSeekMs.remove(removedId);
    widget.project.audioClips.removeWhere((clip) => clip.id == '${removedId}_audio');
    await _persistProject();
    await _saveAiExtensions();
  }

  int _objectTimeMs(StudioItem item) =>
      (_playheadMs * (_visualEffects[item.id]?.speed ?? 1)).round();

  StudioKeyframe? _poseAt(StudioItem item, int time) {
    return item.poseAt(time);
  }

  StudioKeyframe _currentPose(StudioItem item) {
    final objectTime = _objectTimeMs(item);
    return _poseAt(item, objectTime) ??
        StudioKeyframe(
          timeMs: objectTime,
          x: item.x,
          y: item.y,
          scale: item.scale,
          rotation: item.rotation,
          motion: item.motion,
          expression: item.expression,
        );
  }

  void _writePose(
    StudioItem item, {
    double? x,
    double? y,
    double? scale,
    double? rotation,
    String? motion,
    String? expression,
  }) {
    _recordUndo();
    final current = _currentPose(item);

    final objectTime = _objectTimeMs(item);
    final next = StudioKeyframe(
      timeMs: objectTime,
      x: x ?? current.x,
      y: y ?? current.y,
      scale: scale ?? current.scale,
      rotation: rotation ?? current.rotation,
      motion: motion ?? current.motion,
      expression: expression ?? current.expression,
    );

    if (item.keyframes.isEmpty && objectTime == 0) {
      item.x = next.x;
      item.y = next.y;
      item.scale = next.scale;
      item.rotation = next.rotation;
      item.motion = next.motion;
      item.expression = next.expression;

      return;
    }

    item.putKeyframe(next);
  }

  Future<void> _addKeyframe() async {
    final item = _selected;

    if (item == null) {
      _message('Select a character or object first.');
      return;
    }

    final pose = _currentPose(item);
    _recordUndo(force: true);

    final frame = StudioKeyframe(
      timeMs: _objectTimeMs(item),
      x: pose.x,
      y: pose.y,
      scale: pose.scale,
      rotation: pose.rotation,
      motion: pose.motion,
      expression: pose.expression,
    );

    item.putKeyframe(frame);

    await _persistProject();

    if (!mounted) return;

    setState(() {});

    _message(
      'Keyframe added at ${(_playheadMs / 1000).toStringAsFixed(2)}s',
    );
  }

  Future<void> _deleteKeyframe(
    StudioItem item,
    StudioKeyframe frame,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete keyframe?'),
        content: Text(
          'Remove keyframe at '
          '${(frame.timeMs / 1000).toStringAsFixed(2)} seconds?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    _recordUndo(force: true);

    setState(() {
      item.keyframes.removeWhere(
        (candidate) => candidate.timeMs == frame.timeMs,
      );
    });

    await _persistProject();
  }

  void _seekTimeline(double value) {
    if (_previewing && !_exporting) {
      _previewController.removeStatusListener(_handlePreviewStatus);
      _previewController.stop();

      setState(() {
        _previewing = false;
      });
    }

    setState(() {
      _playheadMs = value.clamp(0, _timelineDurationMs).toDouble();
    });
    _syncVideoPreview(_playheadMs.round());
  }

  void _changeScale(double value) {
    final item = _selected;

    if (item == null) return;

    setState(() {
      _writePose(item, scale: value);
    });
  }

  void _changeRotation(double value) {
    final item = _selected;

    if (item == null) return;

    setState(() {
      _writePose(item, rotation: value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () async {
            await _save();

            if (!context.mounted) return;

            Navigator.pop(context);
          },
        ),
        title: Text(
          widget.project.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'MAFIX AI Agent',
            onPressed: _exporting || !_extensionsLoaded
                ? null
                : () => StudioAiAssistantSheet.show(
                      context,
                      runtime: _commandRuntime,
                      beforeApply: () => _recordUndo(force: true),
                      afterApply: () {
                        if (!mounted) return;
                        final selectedIds = _commandRuntime.selection.selectedIds;
                        setState(() {
                          _multiSelectedIds
                            ..clear()
                            ..addAll(selectedIds);
                          _selectedId = selectedIds.isEmpty ? null : selectedIds.first;
                          _playheadMs = _playheadMs.clamp(0, _timelineDurationMs).toDouble();
                        });
                        _previewController.duration =
                            Duration(milliseconds: _timelineDurationMs.round());
                      },
                    ),
            icon: const Icon(Icons.auto_awesome, color: Colors.tealAccent),
          ),
          IconButton(
            tooltip: 'Undo',
            onPressed: _undoHistory.isEmpty || _exporting ? null : _undo,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: _redoHistory.isEmpty || _exporting ? null : _redo,
            icon: const Icon(Icons.redo),
          ),
          IconButton(
            tooltip: 'Downloads',
            onPressed: _exporting ? null : _showDownloads,
            icon: const Icon(Icons.download_for_offline_outlined),
          ),
          IconButton(
            tooltip: 'Export MP4',
            onPressed: _exporting || !_extensionsLoaded ? null : _showExportOptions,
            icon: const Icon(Icons.movie_creation_outlined),
          ),
          IconButton(
            tooltip: 'Save',
            onPressed: _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                    ),
                  )
                : const Icon(Icons.save_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          _sceneBar(),
          _topTools(),
          if (_exporting)
            LinearProgressIndicator(value: _exportProgress),
          Expanded(
            child: Row(
              children: [
                if (_showLibrary)
                  SizedBox(
                    width: 116,
                    child: _libraryPanel(),
                  ),
                Expanded(
                  child: _stageArea(),
                ),
              ],
            ),
          ),
          // Panels scroll in their own half so they never squeeze the canvas
          // to zero. Hidden while exporting to give the canvas the full space.
          if (!_exporting)
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _bottomPanel(selected),
                    _audioPanel(),
                    _audioTimelinePanel(),
                    _timelinePanel(selected),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _topTools() {
    return Container(
      color: const Color(0xFF1A2029),
      padding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 6,
      ),
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Toggle library',
            onPressed: () {
              setState(() {
                _showLibrary = !_showLibrary;
              });
            },
            icon: const Icon(Icons.dashboard_customize_outlined),
          ),
          const SizedBox(width: 4),
          const Text(
            'SCENE 1',
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 1,
              color: Colors.white70,
            ),
          ),
          const Spacer(),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _previewing
                ? 'Stop animation preview'
                : 'Play animation preview',
            onPressed: _exporting ? null : _togglePreview,
            icon: Icon(
              _previewing
                  ? Icons.stop_circle_outlined
                  : Icons.play_circle_outline,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Add text / subtitle',
            onPressed: _exporting ? null : () => _editTextOverlay(),
            icon: const Icon(Icons.text_fields),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Add image',
            onPressed: _importImage,
            icon: const Icon(Icons.add_photo_alternate_outlined),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Import video clip',
            onPressed: _exporting ? null : _importVideo,
            icon: const Icon(Icons.video_library_outlined),
          ),
        ],
      ),
    );
  }

  Widget _libraryPanel() {
    final List<_AssetDef> assets = switch (_libraryTab) {
      'Scenes' => _backgrounds,
      'Props' => _props,
      'My Assets' => _projectImageAssets,
      _ => _characters.where((asset) =>
          asset.category == _characterCategory &&
          (_characterCategory != 'Humans' || _characterGender == 'All' ||
              asset.gender == _characterGender)).toList(growable: false),
    };

    return Container(
      color: const Color(0xFF171C24),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(6),
            child: Column(
              children: [
                _tabButton('Characters', Icons.people_alt_outlined),
                _tabButton('Scenes', Icons.landscape_outlined),
                _tabButton('My Assets', Icons.folder_open_outlined),
                _tabButton('Props', Icons.chair_outlined),
              ],
            ),
          ),
          if (_libraryTab == 'Characters')
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(
                children: [
                  Wrap(
                    spacing: 3,
                    runSpacing: 2,
                    children: ['Humans', 'Animals', 'Birds', 'Creatures'].map((category) =>
                      ChoiceChip(
                        label: Text(category, style: const TextStyle(fontSize: 8)),
                        selected: _characterCategory == category,
                        onSelected: (_) => setState(() {
                          _characterCategory = category;
                          _characterGender = 'All';
                        }),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ).toList(),
                  ),
                  if (_characterCategory == 'Humans')
                    Wrap(
                      spacing: 2,
                      children: ['All', 'Male', 'Female'].map((gender) =>
                        ChoiceChip(
                          label: Text(gender, style: const TextStyle(fontSize: 8)),
                          selected: _characterGender == gender,
                          onSelected: (_) => setState(() => _characterGender = gender),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ).toList(),
                    ),
                  Wrap(
                    spacing: 2,
                    children: ['Lite', 'Studio', 'Max'].map((tier) => ChoiceChip(
                      label: Text(tier, style: const TextStyle(fontSize: 8)),
                      selected: _characterTier == tier,
                      onSelected: (_) => setState(() => _characterTier = tier),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    )).toList(),
                  ),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(6),
              children: [
                if (assets.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      _libraryTab == 'My Assets'
                          ? 'Your imported images will appear here.'
                          : 'No assets in this category yet.',
                      style: const TextStyle(fontSize: 10, color: Colors.white54),
                    ),
                  ),
                ...assets.map(
                  (asset) => InkWell(
                    onTap: () => _addBuiltin(asset),
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF252D38),
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Column(
                        children: [
                          SizedBox(
                            height: 72,
                            width: double.infinity,
                            child: ClipRRect(
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(9),
                              ),
                              child: asset.kind == 'character' && !asset.source.startsWith('file:')
                                  ? CharacterRigArtwork(
                                      source: asset.source,
                                      motion: 'Idle',
                                      expression: 'Neutral',
                                      phase: 0,
                                      qualityLevel: _characterTier,
                                    )
                                  : AssetArtwork(source: asset.source),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.all(5),
                            child: Text(
                              asset.name,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 10),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _importImage,
                  icon: const Icon(
                    Icons.upload_file,
                    size: 15,
                  ),
                  label: const Text(
                    'Import',
                    style: TextStyle(fontSize: 11),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 8,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabButton(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: () {
          setState(() {
            _libraryTab = title;
          });
        },
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(
            vertical: 8,
            horizontal: 4,
          ),
          decoration: BoxDecoration(
            color: _libraryTab == title
                ? const Color(0xFF145F59)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Column(
            children: [
              Icon(icon, size: 19),
              const SizedBox(height: 3),
              Text(
                title,
                style: const TextStyle(fontSize: 9),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String poseMotion(StudioItem item, int time) {
    return _poseAt(item, time)?.motion ?? item.motion;
  }

  String poseExpression(StudioItem item, int time) {
    return _poseAt(item, time)?.expression ?? item.expression;
  }

  Widget _stageArea() {
    return Container(
      color: const Color(0xFF0D1015),
      padding: const EdgeInsets.all(10),
      child: Center(
        child: AspectRatio(
          aspectRatio: _landscapeCanvas ? 16 / 9 : 9 / 16,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final h = constraints.maxHeight;

              return AnimatedBuilder(
                animation: _previewController,
                builder: (context, _) {
                  final backgrounds = widget.project.items.where(
                    (item) => item.kind == 'background',
                  );

                  final bg = backgrounds.isEmpty || !backgrounds.first.visible
                      ? null
                      : backgrounds.first;

                  final foreground = widget.project.items.where((item) {
                    if (item.kind == 'background' || !item.visible) return false;
                    if (item.kind == 'video') {
                      final time = _playheadMs.round();
                      return time >= item.startMs && time < item.startMs + item.durationMs;
                    }
                    if (item.kind == 'text') {
                      final time = _playheadMs.round();
                      return time >= item.startMs &&
                          time < item.startMs + item.durationMs;
                    }
                    return true;
                  }).toList();
                  final selectedForPath = _selected;
                  final pathFrames = selectedForPath == null
                      ? <StudioKeyframe>[]
                      : (List<StudioKeyframe>.from(selectedForPath.keyframes)
                        ..sort((a, b) => a.timeMs.compareTo(b.timeMs)));
                  final pathPoints = <Offset>[];
                  if (selectedForPath != null && selectedForPath.visible && pathFrames.isNotEmpty) {
                    if (pathFrames.first.timeMs > 0) {
                      pathPoints.add(Offset(selectedForPath.x * w, selectedForPath.y * h));
                    }
                    pathPoints.addAll(pathFrames.map((frame) => Offset(frame.x * w, frame.y * h)));
                  }

                  return RepaintBoundary(
                    key: _stageCaptureKey,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: Opacity(
                        opacity: _sceneTransitionOpacity,
                        child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (bg != null)
                            EffectsRenderer.apply(
                              child: (_visualEffects[bg.id]?.chromaKey.enabled == true &&
                                      bg.source.startsWith('file:'))
                                  ? ChromaKeyArtwork(
                                      source: bg.source,
                                      effect: _visualEffects[bg.id]!.chromaKey,
                                    )
                                  : AssetArtwork(source: bg.source),
                              effects: _visualEffects[bg.id] ?? const VisualEffects(),
                            )
                          else
                            const _BlankStage(),
                          if (bg == null)
                            const Positioned(
                              left: 8,
                              top: 8,
                              child: Text(
                                'Add a background',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ...foreground.map((item) {
                            final visualEffects =
                                _visualEffects[item.id] ?? const VisualEffects();
                            final objectTimeMs =
                                (_playheadMs * visualEffects.speed).round();
                            final isBuiltinCharacter =
                                item.kind == 'character' &&
                                !item.source.startsWith('file:');
                            final audioDrivesMouth =
                                _audioPlaying ||
                                (_exporting && _activeAudio != null);

                            final videoController = _videoControllers[item.id];
                            final artwork = item.kind == 'video'
                                ? (videoController != null && videoController.value.isInitialized
                                    ? VideoPlayer(videoController)
                                    : const Center(child: Icon(Icons.video_file_outlined)))
                                : item.kind == 'text'
                                ? TextOverlayArtwork(item: item)
                                : isBuiltinCharacter
                                ? CharacterRigArtwork(
                                    source: item.source,
                                    motion: audioDrivesMouth &&
                                            const ['Idle', 'Stand'].contains(
                                                poseMotion(item, objectTimeMs))
                                        ? 'Talk'
                                        : poseMotion(item, objectTimeMs),
                                    expression: poseExpression(item, objectTimeMs),
                                    phase: !_exporting && _audioPlaying
                                        ? ((_audioPositionMs % 1200) / 1200.0)
                                        : ((objectTimeMs % 1200) / 1200.0),
                                    qualityLevel: item.renderTier,
                                  )
                                : AssetArtwork(source: item.source);
                            final renderedArtwork = item.kind != 'text' &&
                                    item.kind != 'video' &&
                                    !isBuiltinCharacter &&
                                    item.source.startsWith('file:') &&
                                    visualEffects.chromaKey.enabled
                                ? ChromaKeyArtwork(
                                    source: item.source,
                                    effect: visualEffects.chromaKey,
                                  )
                                : artwork;

                            final pose = _poseAt(item, objectTimeMs);

                            final px = pose?.x ?? item.x;
                            final py = pose?.y ?? item.y;
                            final ps = pose?.scale ?? item.scale;
                            final pr = pose?.rotation ?? item.rotation;

                            final displayWidth = item.kind == 'text'
                                ? w * .9 * ps
                                : item.kind == 'video'
                                    ? w * .75 * ps
                                    : item.source.startsWith('file:')
                                    ? w * .42 * ps
                                    : w * .34 * ps;

                            final displayHeight = item.kind == 'text'
                                ? h * .18 * ps
                                : item.kind == 'video'
                                    ? h * .55 * ps
                                    : h * .35 * ps;

                            return Positioned(
                              left: px * w - displayWidth / 2,
                              top: py * h - displayHeight / 2,
                              width: displayWidth,
                              height: displayHeight,
                              child: GestureDetector(
                                onTap: () {
                                  setState(() {
                                    _selectedId = item.id;
                                  });
                                },
                                onPanUpdate: item.locked ? null : (details) {
                                  setState(() {
                                    final currentPose =
                                        _currentPose(item);

                                    _writePose(
                                      item,
                                      x: (currentPose.x +
                                              details.delta.dx / w)
                                          .clamp(.02, .98)
                                          .toDouble(),
                                      y: (currentPose.y +
                                              details.delta.dy / h)
                                          .clamp(.02, .98)
                                          .toDouble(),
                                    );

                                    _selectedId = item.id;
                                  });
                                },
                                child: EffectsRenderer.apply(
                                  effects: visualEffects,
                                  itemRotationDegrees: pr,
                                  child: Container(
                                    decoration: !_exporting && _selectedId == item.id
                                        ? BoxDecoration(
                                            border: Border.all(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                              width: 1.5,
                                            ),
                                          )
                                        : null,
                                    child: renderedArtwork,
                                  ),
                                ),
                              ),
                            );
                          }),
                          if (!_exporting && _showMotionPath && pathPoints.length > 1)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: CustomPaint(
                                  painter: _MotionPathPainter(points: pathPoints),
                                ),
                              ),
                            ),
                        ],
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _showDownloads() async {
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory('${documents.path}/MAFIX_Exports');
    if (!await directory.exists()) {
      _message('No exported videos yet.');
      return;
    }
    Future<List<File>> loadFiles() async {
      final files = <File>[];
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is File && entity.path.toLowerCase().endsWith('.mp4')) {
          files.add(entity);
        }
      }
      files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      return files;
    }

    var files = await loadFiles();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Downloads'),
          content: SizedBox(
            width: 420,
            height: 360,
            child: files.isEmpty
                ? const Center(child: Text('No exported videos yet.'))
                : ListView.separated(
                    itemCount: files.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final file = files[index];
                      final sizeMb = file.lengthSync() / (1024 * 1024);
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.video_file_outlined),
                        title: Text(file.uri.pathSegments.last,
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${sizeMb.toStringAsFixed(1)} MB'),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) => AlertDialog(
                            title: Text(file.uri.pathSegments.last,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                            content: SizedBox(
                              width: 320,
                              child: DownloadedVideoPreview(file: file),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Close'),
                              ),
                            ],
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: 'Delete app-storage copy (Gallery copy remains)',
                          icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                          onPressed: () async {
                            await file.delete();
                            files = await loadFiles();
                            setDialogState(() {});
                          },
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
          ],
        ),
      ),
    );
  }

  Future<void> _showExportOptions() async {
    var quality = 720;
    var landscape = false;

    final selected = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Export MP4'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${landscape ? 'Landscape 16:9' : 'Portrait 9:16'} · 24 FPS · '
                '${widget.project.scenes.length} scenes · all audio tracks mixed',
              ),
              const SizedBox(height: 10),
              RadioGroup<bool>(
                groupValue: landscape,
                onChanged: (value) {
                  if (value != null) setDialogState(() => landscape = value);
                },
                child: const Column(
                  children: [
                    RadioListTile<bool>(
                      value: false,
                      title: Text('Portrait 9:16'),
                      dense: true,
                    ),
                    RadioListTile<bool>(
                      value: true,
                      title: Text('Landscape 16:9'),
                      dense: true,
                    ),
                  ],
                ),
              ),
              const Divider(),
              RadioGroup<int>(
                groupValue: quality,
                onChanged: (value) {
                  if (value != null) setDialogState(() => quality = value);
                },
                child: const Column(
                  children: [
                    RadioListTile<int>(
                      value: 720,
                      title: Text('720p (recommended)'),
                      dense: true,
                    ),
                    RadioListTile<int>(
                      value: 1080,
                      title: Text('1080p (slower, more storage)'),
                      dense: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, {
                'quality': quality,
                'landscape': landscape,
              }),
              child: const Text('Export'),
            ),
          ],
        ),
      ),
    );

    if (selected != null && mounted) {
      await _exportMp4(
        selected['quality'] as int,
        landscape: selected['landscape'] as bool,
      );
    }
  }

  Future<void> _exportMp4(int quality, {required bool landscape}) async {
    if (_exporting) return;

    final oldLandscape = _landscapeCanvas;
    setState(() {
      _exporting = true;
      _exportProgress = 0;
      _previewing = false;
      _landscapeCanvas = landscape;
    });
    _previewController.removeStatusListener(_handlePreviewStatus);
    _previewController.stop();
    await WidgetsBinding.instance.endOfFrame;

    final boundary = _stageCaptureKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) {
      if (mounted) {
        setState(() {
          _exporting = false;
          _landscapeCanvas = oldLandscape;
        });
        _message('Animation canvas is not ready.');
      }
      return;
    }

    final oldPlayhead = _playheadMs;
    final oldSceneId = widget.project.activeSceneId;
    final scenesToExport = List<StudioScene>.from(widget.project.scenes);

    Directory? frames;

    try {
      // Pre-process keyed image assets before frame capture so exported frames
      // never capture the temporary unprocessed preview.
      for (final scene in scenesToExport) {
        for (final item in scene.items) {
          final effect = _visualEffects[item.id]?.chromaKey;
          if (effect != null && effect.enabled && item.kind != 'video' && item.source.startsWith('file:')) {
            await ChromaKeyArtwork.prepare(item.source, effect);
          }
        }
      }

      frames = await _videoExporter.createFrameDirectory();
      await _videoExporter.begin();

      const fps = 24;
      final framesPerScene = scenesToExport
          .map((scene) => (scene.durationMs.clamp(1000, 120000) / 1000 * fps).round())
          .toList(growable: false);
      final frameCount = framesPerScene.fold<int>(0, (sum, count) => sum + count);

      final outputWidth = landscape ? (quality * 16 / 9).round() : quality;
      final outputHeight = landscape ? quality : (quality * 16 / 9).round();
      final canvas = _stageCaptureKey.currentContext?.findRenderObject();
      if (canvas is! RenderRepaintBoundary ||
          !canvas.size.width.isFinite ||
          canvas.size.width < 1) {
        throw StateError('Canvas is too small to export. Close the keyboard and try again.');
      }
      final pixelRatio = outputWidth / canvas.size.width;

      var exportedFrames = 0;
      for (var sceneIndex = 0; sceneIndex < scenesToExport.length; sceneIndex++) {
        final scene = scenesToExport[sceneIndex];
        final sceneFrames = framesPerScene[sceneIndex];
        if (widget.project.activeSceneId != scene.id) {
          widget.project.selectScene(scene.id);
          if (mounted) setState(() {});
          await WidgetsBinding.instance.endOfFrame;
        }
        await _loadProjectVideos(scene: scene);
        _previewController.duration = Duration(
          milliseconds: scene.durationMs.clamp(1000, 120000).toInt(),
        );
        for (var sceneFrame = 0; sceneFrame < sceneFrames; sceneFrame++) {
          if (!mounted) return;
          final frameTimeMs = (sceneFrame * 1000 / fps).round();
          setState(() {
            _playheadMs = frameTimeMs.toDouble();
          });
          _previewController.value = sceneFrame / sceneFrames;
          await _seekVideosForExport(scene, frameTimeMs);
          await WidgetsBinding.instance.endOfFrame;

        final current =
            _stageCaptureKey.currentContext?.findRenderObject();
        if (current is! RenderRepaintBoundary) {
          throw StateError('Canvas capture surface is unavailable.');
        }
        final image = await current.toImage(pixelRatio: pixelRatio);
        final sourceWidth = image.width;
        final sourceHeight = image.height;
        ByteData? bytes;
        try {
          bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        } finally {
          image.dispose();
        }
        if (bytes == null) {
          throw StateError('Could not capture animation frame ${exportedFrames + 1}.');
        }
        await _videoExporter.addFrame(
          directory: frames,
          rgba: bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
          sourceWidth: sourceWidth,
          sourceHeight: sourceHeight,
          width: outputWidth,
          height: outputHeight,
          fps: fps,
        );
          exportedFrames++;
          if (exportedFrames % 3 == 0 || exportedFrames == frameCount) {
            if (mounted) {
              setState(() {
                _exportProgress = (exportedFrames / frameCount) * 0.9;
              });
            }
          }
        }
      }

      if (mounted) {
        setState(() {
          _exportProgress = 0.95;
        });
      }

      final audioTracks = <StudioAudioClip>[];
      for (final clip in widget.project.audioClips) {
        if (await File(clip.path).exists()) audioTracks.add(clip);
      }

      final output = await _videoExporter.encodeMp4(
        framesDirectory: frames,
        frameCount: frameCount,
        width: outputWidth,
        height: outputHeight,
        fps: fps,
        audioPaths: audioTracks.map((clip) => clip.path).toList(),
        audioStartOffsetsMs: audioTracks.map((clip) => clip.startMs).toList(),
        audioVolumes: audioTracks.map((clip) => clip.volume).toList(),
        audioSourceOffsetsMs: audioTracks.map((clip) => clip.sourceStartMs).toList(),
        audioDurationsMs: audioTracks.map((clip) => clip.durationMs).toList(),
        audioSpeeds: audioTracks.map((clip) => clip.speed).toList(),
      );

      if (mounted) {
        try {
          final galleryUri =
              await _mediaChannel.invokeMethod<String>(
            'saveVideoToGallery',
            {'path': output.path},
          );

          if (!mounted) return;

          if (galleryUri != null && galleryUri.isNotEmpty) {
            _message(
              'Video saved to Gallery → Movies/MAFIX Animation Studio',
            );
          } else {
            _message(
              'Video exported to app storage: ${output.path}',
            );
          }
        } catch (error) {
          if (mounted) {
            _message(
              'Video exported, but Gallery copy failed: '
              '$error. File: ${output.path}',
            );
          }
        }
      }
    } catch (error) {
      if (mounted) {
        _message('Export failed: $error');
      }
    } finally {
      if (frames != null) {
        try {
          await _videoExporter.deleteFrames(frames);
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          widget.project.selectScene(oldSceneId);
          _playheadMs = oldPlayhead;
          _exporting = false;
          _exportProgress = 0;
          _landscapeCanvas = oldLandscape;
          _previewing = false;
        });
        await WidgetsBinding.instance.endOfFrame;
        await _loadProjectVideos();
      }
    }
  }

  // UPDATED: Compatible with the newer file_picker API.
  Future<void> _importAudio() async {
    try {
      final files = await FilePicker.pickFiles(
  type: FileType.audio,
  allowMultiple: false,
);

if (files.isEmpty || !mounted) {
  return;
}

final picked = files.single;

      final root = await getApplicationDocumentsDirectory();

      if (!mounted) return;

      final dir = Directory('${root.path}/mafix_audio');

      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final ext = picked.extension ?? 'audio';

      final target = File(
        '${dir.path}/${DateTime.now().microsecondsSinceEpoch}.$ext',
      );

      await _copyPickedFile(picked, target);

      if (!mounted) return;

      final clip = StudioAudioClip(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: picked.name,
        path: target.path,
      );

      _recordUndo(force: true);
      setState(() {
        widget.project.audioClips.add(clip);
        _activeAudioId = clip.id;
      });

      await _loadAudio(clip);
      await _persistProject();
      await _saveAiExtensions();
    } catch (error) {
      if (mounted) {
        _message('Could not import audio: $error');
      }
    }
  }

  Future<void> _loadAudio(StudioAudioClip clip) async {
    try {
      await _audioPlayer.stop();

      await _audioPlayer.setFilePath(clip.path);

      await _audioPlayer.setVolume(
        clip.volume.clamp(0.0, 1.0).toDouble(),
      );
      await _audioPlayer.setSpeed(clip.speed.clamp(.5, 2).toDouble());

      final sourceDuration =
          _audioPlayer.duration?.inMilliseconds ?? clip.durationMs;
      final availableDuration = ((sourceDuration - clip.sourceStartMs) /
              clip.speed.clamp(.5, 2).toDouble())
          .clamp(1, 86400000).toInt();
      if (clip.durationMs <= 0) {
        clip.durationMs = availableDuration;
      } else {
        clip.durationMs = clip.durationMs.clamp(1, availableDuration).toInt();
      }
      await _audioPlayer.seek(Duration(milliseconds: clip.sourceStartMs));

      if (mounted) {
        setState(() {
          _activeAudioId = clip.id;
          _audioDurationMs = clip.durationMs;
          _audioPositionMs = 0;
        });
      }

      await _persistProject();
      await _saveAiExtensions();
    } catch (e) {
      if (mounted) {
        _message('Could not open audio: $e');
      }
    }
  }

  StudioAudioClip? get _activeAudio {
    for (final clip in widget.project.audioClips) {
      if (clip.id == _activeAudioId) {
        return clip;
      }
    }

    return widget.project.audioClips.isEmpty
        ? null
        : widget.project.audioClips.first;
  }

  Future<void> _toggleAudio() async {
    final clip = _activeAudio;

    if (clip == null) {
      _message('Import an audio file first.');
      return;
    }

    if (_audioPlayer.processingState == ProcessingState.idle ||
        _activeAudioId != clip.id) {
      await _loadAudio(clip);
    }

    if (_audioPlayer.playing) {
      await _audioPlayer.pause();
    } else {
      await _audioPlayer.play();
    }
  }

  Future<void> _removeAudio(StudioAudioClip clip) async {
    if (_activeAudioId == clip.id) {
      await _audioPlayer.stop();

      if (!mounted) return;

      setState(() {
        _activeAudioId = null;
        _audioPlaying = false;
      });
    }

    if (!mounted) return;
    _recordUndo(force: true);

    setState(() {
      widget.project.audioClips.removeWhere(
        (c) => c.id == clip.id,
      );
    });

    await _persistProject();
    await _saveAiExtensions();
  }

  Future<void> _updateAudioClip(
    StudioAudioClip clip, {
    double? volume,
  }) async {
    if (volume != null && _activeAudioId == clip.id) {
      await _audioPlayer.setVolume(volume.clamp(0.0, 1.0).toDouble());
    }
    await _persistProject();
    await _saveAiExtensions();
  }

  Widget _audioPanel() {
    return Container(
      color: const Color(0xFF151B23),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.graphic_eq,
                size: 16,
                color: Colors.tealAccent,
              ),
              const SizedBox(width: 6),
              const Text(
                'AUDIO STUDIO',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _importAudio,
                icon: const Icon(
                  Icons.audio_file,
                  size: 16,
                ),
                label: const Text(
                  'Import audio',
                  style: TextStyle(fontSize: 10),
                ),
              ),
            ],
          ),
          if (widget.project.audioClips.isEmpty)
            const Text(
              'Import MP3, M4A, WAV or another Android-supported audio file.',
              style: TextStyle(
                fontSize: 9,
                color: Colors.white54,
              ),
            )
          else ...[
            for (final clip in widget.project.audioClips) ...[
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _loadAudio(clip),
                      child: Text(
                        clip.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: _activeAudioId == clip.id
                              ? Colors.tealAccent
                              : Colors.white,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    'Start ${(clip.startMs / 1000).toStringAsFixed(1)}s',
                    style: const TextStyle(fontSize: 9, color: Colors.white60),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: () => _removeAudio(clip),
                    icon: const Icon(Icons.close, color: Colors.redAccent),
                  ),
                ],
              ),
              Row(
                children: [
                  const SizedBox(width: 4),
                  const Text('Offset', style: TextStyle(fontSize: 9)),
                  Expanded(
                    child: Slider(
                      value: clip.startMs.clamp(0, _projectDurationMs).toDouble(),
                      min: 0,
                      max: _projectDurationMs > 0 ? _projectDurationMs : 1000,
                      onChanged: (value) {
                        _recordUndo();
                        setState(() {
                          clip.startMs = value.round();
                        });
                      },
                      onChangeEnd: (_) async {
                        await _persistProject();
                        await _saveAiExtensions();
                      },
                    ),
                  ),
                  const Text('Vol', style: TextStyle(fontSize: 9)),
                  SizedBox(
                    width: 88,
                    child: Slider(
                      value: clip.volume.clamp(0.0, 1.0).toDouble(),
                      min: 0,
                      max: 1,
                      onChanged: (value) {
                        _recordUndo();
                        setState(() {
                          clip.volume = value;
                          if (_activeAudioId == clip.id) {
                            _audioPlayer.setVolume(value);
                          }
                        });
                      },
                      onChangeEnd: (_) => _updateAudioClip(clip),
                    ),
                  ),
                ],
              ),
            ],
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _toggleAudio,
                  icon: Icon(
                    _audioPlaying
                        ? Icons.pause_circle
                        : Icons.play_circle,
                    color: Colors.tealAccent,
                  ),
                ),
                Expanded(
                  child: Slider(
                    value: _audioPositionMs
                        .clamp(
                          0,
                          _audioDurationMs > 0
                              ? _audioDurationMs
                              : 1,
                        )
                        .toDouble(),
                    min: 0,
                    max: (_audioDurationMs > 0
                            ? _audioDurationMs
                            : 1)
                        .toDouble(),
                    onChanged: (v) {
                      final clip = _activeAudio;
                      _audioPlayer.seek(Duration(
                        milliseconds: (clip?.sourceStartMs ?? 0) +
                            (v * (clip?.speed ?? 1)).round(),
                      ));
                    },
                  ),
                ),
                Text(
                  '${(_audioPositionMs / 1000).toStringAsFixed(1)}s',
                  style: const TextStyle(
                    fontSize: 9,
                    color: Colors.white60,
                  ),
                ),
              ],
            ),
            const Text(
              'Set an offset and volume for each clip. MP4 export mixes all tracks; preview plays the selected clip independently.',
              style: TextStyle(
                fontSize: 9,
                color: Colors.white54,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _setLayerVisibility(StudioItem item, bool visible) async {
    _recordUndo(force: true);
    setState(() => item.visible = visible);
    await _persistProject();
  }

  Future<void> _setLayerLocked(StudioItem item, bool locked) async {
    _recordUndo(force: true);
    setState(() => item.locked = locked);
    await _persistProject();
  }

  Future<void> _removeMultiSelected() async {
    if (_multiSelectedIds.length < 2) return;
    final ids = Set<String>.from(_multiSelectedIds);
    _recordUndo(force: true);
    setState(() {
      widget.project.items.removeWhere((item) => ids.contains(item.id));
      for (final id in ids) {
        _visualEffects.remove(id);
        widget.project.audioClips.removeWhere((clip) => clip.id == '${id}_audio');
      }
      _multiSelectedIds.clear();
      _selectedId = null;
      _commandRuntime.selection.removeMissing(
        widget.project.items.map((item) => item.id).toSet(),
      );
    });
    for (final id in ids) {
      _lastVideoSeekMs.remove(id);
    }
    await _persistProject();
    await _saveAiExtensions();
  }

  void _selectTimelineItem(StudioItem item) {
    setState(() {
      if (_multiSelectMode) {
        if (!_multiSelectedIds.add(item.id)) {
          _multiSelectedIds.remove(item.id);
          _selectedId = _multiSelectedIds.isEmpty ? null : _multiSelectedIds.last;
        } else {
          _selectedId = item.id;
        }
      } else {
        _selectedId = item.id;
        _multiSelectedIds..clear()..add(item.id);
      }
      _commandRuntime.selection.selectMany(_multiSelectedIds);
    });
  }

  Widget _timelinePanel(StudioItem? selected) {
    return Container(
      color: const Color(0xFF10151C),
      padding: const EdgeInsets.fromLTRB(12, 7, 12, 9),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'TIMELINE',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1,
                  fontWeight: FontWeight.bold,
                ),
              ),
              TextButton.icon(
                onPressed: () => setState(() {
                  _multiSelectMode = !_multiSelectMode;
                  _multiSelectedIds.clear();
                  _selectedId = null;
                  _commandRuntime.selection.clear();
                }),
                icon: Icon(_multiSelectMode ? Icons.check_box : Icons.check_box_outline_blank, size: 14),
                label: Text(_multiSelectMode ? 'Multi ON' : 'Multi Select', style: const TextStyle(fontSize: 9)),
              ),
              IconButton(
                tooltip: _showMotionPath ? 'Hide motion path' : 'Show motion path',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _showMotionPath = !_showMotionPath),
                icon: Icon(Icons.route, size: 16,
                  color: _showMotionPath ? Colors.tealAccent : Colors.white54),
              ),
              if (_multiSelectedIds.length > 1)
                IconButton(
                  tooltip: 'Delete selected layers',
                  visualDensity: VisualDensity.compact,
                  onPressed: _removeMultiSelected,
                  icon: const Icon(Icons.delete_sweep_outlined, size: 17, color: Colors.redAccent),
                ),
              const Spacer(),
              Text(
                '${(_playheadMs / 1000).toStringAsFixed(2)}s / ${(_timelineDurationMs / 1000).toStringAsFixed(2)}s',
                style: const TextStyle(
                  fontSize: 10,
                  color: Colors.white60,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Add keyframe',
                onPressed: selected == null || selected.locked ? null : _addKeyframe,
                icon: const Icon(
                  Icons.add_box_outlined,
                  color: Colors.tealAccent,
                ),
              ),
            ],
          ),
          Slider(
            value: _playheadMs
                .clamp(0, _timelineDurationMs)
                .toDouble(),
            min: 0,
            max: _timelineDurationMs,
            onChanged: _seekTimeline,
          ),
          Row(
            children: [
              const Text('Zoom', style: TextStyle(fontSize: 9, color: Colors.white60)),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 15,
                tooltip: 'Zoom out',
                onPressed: () => setState(() => _timelineZoom = (_timelineZoom - .1).clamp(.5, 2.5).toDouble()),
                icon: const Icon(Icons.zoom_out),
              ),
              Expanded(
                child: Slider(
                  value: _timelineZoom,
                  min: .5,
                  max: 2.5,
                  onChanged: (value) => setState(() => _timelineZoom = value),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                iconSize: 15,
                tooltip: 'Zoom in',
                onPressed: () => setState(() => _timelineZoom = (_timelineZoom + .1).clamp(.5, 2.5).toDouble()),
                icon: const Icon(Icons.zoom_in),
              ),
              SizedBox(width: 28, child: Text('${_timelineZoom.toStringAsFixed(1)}×', style: const TextStyle(fontSize: 9))),
            ],
          ),
          SizedBox(
            height: 35,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final item in widget.project.items)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 8 * _timelineZoom,
                      ),
                      decoration: BoxDecoration(
                        color: _selectedId == item.id
                            ? const Color(0xFF145F59)
                            : const Color(0xFF252D38),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            item.kind == 'text' || item.kind == 'video'
                                ? '${item.name} · ${(item.startMs / 1000).toStringAsFixed(1)}–${((item.startMs + item.durationMs) / 1000).toStringAsFixed(1)}s'
                                : item.name,
                            style: const TextStyle(fontSize: 10),
                          ),
                          const SizedBox(width: 6),
                          ...item.keyframes.map(
                            (f) => InkWell(
                              onTap: () {
                                _seekTimeline(f.timeMs / (_visualEffects[item.id]?.speed ?? 1));
                              },
                              onLongPress: () {
                                _deleteKeyframe(item, f);
                              },
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 2 * _timelineZoom,
                                ),
                                child: Icon(
                                  Icons.diamond,
                                  size: 13 * _timelineZoom,
                                  color: Colors.amber,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (widget.project.items.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 110),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.project.items.length,
                itemBuilder: (context, index) {
                  final item = widget.project.items[index];
                  final visualTrackNumber = widget.project.items
                      .take(index + 1)
                      .where((entry) => entry.kind != 'background' && entry.kind != 'text')
                      .length;
                  final track = item.kind == 'background'
                      ? 'BG'
                      : item.kind == 'text'
                          ? 'T'
                          : 'V${((visualTrackNumber - 1) % 4) + 1}';
                  final selectedRow = _selectedId == item.id || _multiSelectedIds.contains(item.id);
                  return Container(
                    height: 28,
                    margin: const EdgeInsets.only(bottom: 2),
                    decoration: BoxDecoration(
                      color: selectedRow ? const Color(0xFF174D49) : const Color(0xFF202833),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Row(children: [
                      SizedBox(width: 28, child: Text(track, textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 9, color: Colors.white70))),
                      IconButton(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        iconSize: 14,
                        tooltip: item.visible ? 'Hide layer' : 'Show layer',
                        onPressed: () => _setLayerVisibility(item, !item.visible),
                        icon: Icon(item.visible ? Icons.visibility : Icons.visibility_off,
                          color: item.visible ? Colors.white70 : Colors.orangeAccent),
                      ),
                      IconButton(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        iconSize: 14,
                        tooltip: item.locked ? 'Unlock layer' : 'Lock layer',
                        onPressed: () => _setLayerLocked(item, !item.locked),
                        icon: Icon(item.locked ? Icons.lock : Icons.lock_open,
                          color: item.locked ? Colors.orangeAccent : Colors.white70),
                      ),
                      Expanded(child: LayoutBuilder(
                        builder: (context, constraints) {
                          final width = constraints.maxWidth;
                          final totalMs = _timelineDurationMs;
                          final clipStart = item.kind == 'video' || item.kind == 'text'
                              ? item.startMs.toDouble()
                              : 0.0;
                          final clipDuration = item.kind == 'video' || item.kind == 'text'
                              ? item.durationMs.toDouble()
                              : totalMs;
                          final left = (clipStart / totalMs * width).clamp(0.0, width).toDouble();
                          final rawWidth = clipDuration / totalMs * width;
                          final barWidth = rawWidth.clamp(0.0, (width - left).clamp(0.0, width)).toDouble();
                          final barColor = selectedRow ? const Color(0xFF218C80) :
                              item.kind == 'video' ? const Color(0xFF315F8D) :
                              item.kind == 'text' ? const Color(0xFF80613B) : const Color(0xFF465465);
                          return InkWell(
                            onTap: () => _selectTimelineItem(item),
                            child: Stack(fit: StackFit.expand, children: [
                              Positioned(
                                left: (_playheadMs / totalMs * width).clamp(0.0, width).toDouble(),
                                top: 0,
                                bottom: 0,
                                width: 1,
                                child: Container(color: Colors.redAccent.withOpacity(.8)),
                              ),
                              if (left < width && barWidth > 0)
                                Positioned(
                                  left: left,
                                  top: 4,
                                  bottom: 4,
                                  width: barWidth,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 4),
                                    decoration: BoxDecoration(
                                      color: barColor,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    alignment: Alignment.centerLeft,
                                    child: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 8, color: item.visible ? Colors.white : Colors.white38)),
                                  ),
                                ),
                            ]),
                          );
                        },
                      )),
                      if (item.kind == 'text' || item.kind == 'video')
                        Text('${(item.startMs / 1000).toStringAsFixed(1)}–${((item.startMs + item.durationMs) / 1000).toStringAsFixed(1)}s ',
                          style: const TextStyle(fontSize: 8, color: Colors.white54)),
                    ]),
                  );
                },
              ),
            ),
          const Text(
            'Tap Play to preview this scene. '
            'Move the playhead, adjust size, rotation or character pose, '
            'then tap + to save a keyframe. '
            'Long-press a diamond to delete it.',
            style: TextStyle(
              fontSize: 9,
              color: Colors.white54,
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomPanel(StudioItem? selected) {
    return Container(
      color: const Color(0xFF171C24),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'OBJECTS',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1,
                  color: Colors.white60,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Text(
                '${widget.project.items.length} items',
                style: const TextStyle(
                  fontSize: 10,
                  color: Colors.white54,
                ),
              ),
              if (selected != null && selected.kind == 'text')
                IconButton(
                  tooltip: 'Edit text / subtitle',
                  visualDensity: VisualDensity.compact,
                  onPressed: _exporting || selected.locked ? null : () => _editTextOverlay(selected),
                  icon: const Icon(Icons.edit_note, size: 18),
                ),
              if (selected != null && selected.kind == 'video')
                IconButton(
                  tooltip: 'Trim and position video clip',
                  visualDensity: VisualDensity.compact,
                  onPressed: _exporting || selected.locked ? null : () => _editVideoClipTiming(selected),
                  icon: const Icon(Icons.content_cut, size: 18),
                ),
              if (selected != null && selected.kind == 'video')
                IconButton(
                  tooltip: 'Split video at playhead',
                  visualDensity: VisualDensity.compact,
                  onPressed: _exporting || selected.locked ? null : () => _splitVideoAtPlayhead(selected),
                  icon: const Icon(Icons.call_split, size: 18),
                ),
              if (selected != null && selected.kind != 'background')
                IconButton(
                  tooltip: 'Reset position, size, rotation and keyframes',
                  visualDensity: VisualDensity.compact,
                  onPressed: _exporting || selected.locked ? null : _resetSelectedTransform,
                  icon: const Icon(Icons.restart_alt, size: 18),
                ),
              if (selected != null)
                IconButton(
                  tooltip: 'Visual effects',
                  visualDensity: VisualDensity.compact,
                  onPressed: _extensionsLoaded && !selected.locked ? _editSelectedEffects : null,
                  icon: const Icon(Icons.auto_awesome, size: 18),
                ),
              if (selected != null && selected.kind != 'background') ...[
                IconButton(
                  tooltip: 'Move layer backward',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _moveSelectedLayer(-1),
                  icon: const Icon(Icons.arrow_downward, size: 18),
                ),
                IconButton(
                  tooltip: 'Move layer forward',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _moveSelectedLayer(1),
                  icon: const Icon(Icons.arrow_upward, size: 18),
                ),
              ],
              if (selected != null)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _removeSelected,
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.redAccent,
                    size: 19,
                  ),
                ),
            ],
          ),
          if (widget.project.items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Add a character, background or prop from the library.',
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.white54,
                ),
              ),
            )
          else
            SizedBox(
              height: 42,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: widget.project.items.map(
                  (item) {
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(
                          item.name,
                          style: const TextStyle(fontSize: 10),
                        ),
                        selected: _selectedId == item.id,
                        onSelected: (_) {
                          setState(() {
                            _selectedId = item.id;
                          });
                        },
                      ),
                    );
                  },
                ).toList(),
              ),
            ),
          if (selected != null && selected.kind != 'background')
            Builder(
              builder: (context) {
                final pose = _currentPose(selected);

                return Column(
                  children: [
                    Row(
                      children: [
                        const SizedBox(width: 62, child: Text('Position X', style: TextStyle(fontSize: 11))),
                        Expanded(
                          child: Slider(
                            value: pose.x.clamp(.02, .98).toDouble(),
                            min: .02,
                            max: .98,
                            onChanged: selected.locked ? null : (v) => setState(() => _writePose(selected, x: v)),
                          ),
                        ),
                        SizedBox(width: 34, child: Text(pose.x.toStringAsFixed(2), style: const TextStyle(fontSize: 10))),
                      ],
                    ),
                    Row(
                      children: [
                        const SizedBox(width: 62, child: Text('Position Y', style: TextStyle(fontSize: 11))),
                        Expanded(
                          child: Slider(
                            value: pose.y.clamp(.02, .98).toDouble(),
                            min: .02,
                            max: .98,
                            onChanged: selected.locked ? null : (v) => setState(() => _writePose(selected, y: v)),
                          ),
                        ),
                        SizedBox(width: 34, child: Text(pose.y.toStringAsFixed(2), style: const TextStyle(fontSize: 10))),
                      ],
                    ),
                    Row(
                      children: [
                        const Text(
                          'Size',
                          style: TextStyle(fontSize: 11),
                        ),
                        Expanded(
                          child: Slider(
                            value: pose.scale
                                .clamp(.3, 1.8)
                                .toDouble(),
                            min: .3,
                            max: 1.8,
                            onChanged: selected.locked ? null : _changeScale,
                          ),
                        ),
                        Text(
                          '${pose.scale.toStringAsFixed(1)}×',
                          style: const TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        const Text(
                          'Rotate',
                          style: TextStyle(fontSize: 11),
                        ),
                        Expanded(
                          child: Slider(
                            value: pose.rotation
                                .clamp(-180, 180)
                                .toDouble(),
                            min: -180,
                            max: 180,
                            onChanged: selected.locked ? null : _changeRotation,
                          ),
                        ),
                        SizedBox(
                          width: 42,
                          child: Text(
                            '${pose.rotation.toStringAsFixed(0)}°',
                            style: const TextStyle(fontSize: 10),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          if (selected != null && selected.kind == 'character' &&
              !selected.source.startsWith('file:'))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                const Text('Quality', style: TextStyle(fontSize: 10)),
                const SizedBox(width: 8),
                Expanded(child: DropdownButtonFormField<String>(
                  value: selected.renderTier,
                  isDense: true,
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Lite', child: Text('Lite')),
                    DropdownMenuItem(value: 'Studio', child: Text('Studio')),
                    DropdownMenuItem(value: 'Max', child: Text('Max')),
                  ],
                  onChanged: selected.locked ? null : (value) async {
                    if (value == null) return;
                    _recordUndo(force: true);
                    setState(() => selected.renderTier = value);
                    await _persistProject();
                  },
                )),
              ]),
            ),
          if (selected != null &&
              selected.kind == 'character' &&
              selected.source.startsWith('char_')) ...[
            const Divider(height: 12),
            Row(
              children: [
                const Icon(
                  Icons.accessibility_new,
                  size: 16,
                  color: Colors.tealAccent,
                ),
                const SizedBox(width: 6),
                const Text(
                  'CHARACTER RIG',
                  style: TextStyle(
                    fontSize: 10,
                    letterSpacing: 1,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
                Text(
                  _previewing ? 'Preview running' : 'Preview stopped',
                  style: const TextStyle(
                    fontSize: 9,
                    color: Colors.white54,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                Expanded(
                  child: _rigDropdown(
                    label: 'Motion',
                    value: _motions.contains(
                      _currentPose(selected).motion,
                    )
                        ? _currentPose(selected).motion
                        : 'Idle',
                    values: _motions,
                    onChanged: _setCharacterMotion,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _rigDropdown(
                    label: 'Expression',
                    value: _expressions.contains(
                      _currentPose(selected).expression,
                    )
                        ? _currentPose(selected).expression
                        : 'Neutral',
                    values: _expressions,
                    onChanged: _setCharacterExpression,
                  ),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Built-in characters use the procedural 2D starter rig. '
                'Imported flat images are not auto-rigged.',
                style: TextStyle(
                  fontSize: 9,
                  color: Colors.white54,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _rigDropdown({
    required String label,
    required String value,
    required List<String> values,
    required ValueChanged<String?> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 8,
          vertical: 7,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      style: const TextStyle(
        fontSize: 11,
        color: Colors.white,
      ),
      dropdownColor: const Color(0xFF252D38),
      items: values.map(
        (value) {
          return DropdownMenuItem(
            value: value,
            child: Text(
              value,
              style: const TextStyle(fontSize: 11),
            ),
          );
        },
      ).toList(),
      onChanged: onChanged,
    );
  }

  void _message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(value),
      ),
    );
  }
}

class _BlankStage extends StatelessWidget {
  const _BlankStage();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _BlankPainter(),
    );
  }
}

class _BlankPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFF242B35);

    canvas.drawRect(
      Offset.zero & size,
      p,
    );

    p.color = const Color(0xFF303946);

    for (var y = 0.0; y < size.height; y += 24) {
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        p,
      );
    }

    for (var x = 0.0; x < size.width; x += 24) {
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return false;
  }
}


class _MotionPathPainter extends CustomPainter {
  const _MotionPathPainter({required this.points});

  final List<Offset> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final line = Paint()
      ..color = const Color(0xFF36D6C2).withOpacity(.85)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, line);
    final marker = Paint()..color = const Color(0xFFFFC857);
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(points[i], i == 0 ? 4.5 : 3.5, marker);
    }
  }

  @override
  bool shouldRepaint(covariant _MotionPathPainter oldDelegate) {
    if (oldDelegate.points.length != points.length) return true;
    for (var i = 0; i < points.length; i++) {
      if (oldDelegate.points[i] != points[i]) return true;
    }
    return false;
  }
}
