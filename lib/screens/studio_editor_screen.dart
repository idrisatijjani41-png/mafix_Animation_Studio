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

import '../services/video_export_service.dart';
import '../models/studio_project.dart';
import '../services/project_store.dart';
import '../widgets/asset_artwork.dart';
import '../widgets/character_rig_artwork.dart';
import '../ai_engine/commands/command.dart';
import '../ai_engine/extension/extension_bundle.dart';
import '../ai_engine/extension/timeline_models.dart';
import '../ai_engine/extension/visual_effects.dart';
import '../ai_engine/integration/extension_store.dart';
import '../ai_engine/integration/project_command_runtime.dart';
import '../ai_engine/render/effects_renderer.dart';
import '../ai_engine/timeline/timeline_editing_engine.dart';
import '../ai_engine/timeline/timeline_validator.dart';

class _AssetDef {
  const _AssetDef(this.name, this.kind, this.source);

  final String name;
  final String kind;
  final String source;
}

const _characters = [
  _AssetDef('Man', 'character', 'char_man'),
  _AssetDef('Woman', 'character', 'char_woman'),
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

  double _playheadMs = 0;

  int get _activeSceneDurationMs =>
      widget.project.activeScene.durationMs.clamp(100, 3600000).toInt();

  double get _timelineDurationMs => _activeSceneDurationMs.toDouble();

  int get _projectDurationMs => widget.project.scenes.fold<int>(
        0,
        (total, scene) =>
            total + scene.durationMs.clamp(100, 3600000).toInt(),
      ).clamp(100, 86400000).toInt();

  late final AnimationController _previewController;

  static const MethodChannel _mediaChannel =
      MethodChannel('com.mafix.studio/media_store');

  final AudioPlayer _audioPlayer = AudioPlayer();
  final GlobalKey _stageCaptureKey = GlobalKey();
  final VideoExportService _videoExporter = VideoExportService();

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

    _previewController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _activeSceneDurationMs),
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
          : position.inMilliseconds - clip.sourceStartMs;
      if (clip != null && clip.durationMs > 0 &&
          relative >= clip.durationMs && _audioPlayer.playing) {
        _audioPlayer.pause();
        _audioPlayer.seek(Duration(milliseconds: clip.sourceStartMs + clip.durationMs));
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

    super.dispose();
  }

  void _onPreviewTick() {
    if (!mounted || !_previewing || _exporting) return;

    final next = _previewController.value * _timelineDurationMs;

    setState(() {
      _playheadMs = next;
    });
  }

  void _togglePreview() {
    if (_previewing) {
      _previewController.removeStatusListener(_handlePreviewStatus);
      _previewController.stop();

      setState(() {
        _previewing = false;
      });
    } else {
      _previewController.duration =
          Duration(milliseconds: _activeSceneDurationMs);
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
    const trackId = 'mafix_audio_track';
    return TimelineDocument(
      tracks: const <TimelineTrack>[
        TimelineTrack(id: trackId, name: 'Audio', kind: TimelineTrackKind.audio),
      ],
      clips: widget.project.audioClips.map((clip) => TimelineClip(
        id: clip.id,
        trackId: trackId,
        assetId: clip.path,
        startMs: clip.startMs,
        durationMs: clip.durationMs > 0 ? clip.durationMs : 1,
        sourceStartMs: clip.sourceStartMs,
        volume: clip.volume,
      )).toList(growable: false),
    );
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
      if (mounted) setState(() {});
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
    var rotation = current.rotation;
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
                  _effectSlider('Effect rotation', rotation, -180, 180,
                    (v) => setDialogState(() => rotation = v)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
            TextButton(onPressed: () => setDialogState(() {
              flipX = false; flipY = false; opacity = 1; blur = 0; brightness = 1; rotation = 0;
            }), child: const Text('Reset')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Apply')),
          ],
        ),
      ),
    );
    if (apply != true || !mounted) return;
    await _runEditorCommand(StudioCommand(
      action: 'object.set_visual',
      targetId: item.id,
      params: <String, dynamic>{
        'flipX': flipX, 'flipY': flipY, 'opacity': opacity,
        'blur': blur, 'brightness': brightness, 'rotation': rotation,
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
    for (final clip in document.clips) {
      final old = oldById[clip.id];
      updated.add(StudioAudioClip(
        id: clip.id,
        name: old?.name ?? 'Audio split',
        path: clip.assetId,
        startMs: clip.startMs,
        durationMs: clip.durationMs,
        volume: clip.volume,
        sourceStartMs: clip.sourceStartMs,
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
              Expanded(child: Text('${clip.name}  ${clip.startMs}ms · ${clip.durationMs}ms',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10))),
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
      _playheadMs = 0;
      _activeAudioId = null;
      _audioPlaying = false;
    });
    await _audioPlayer.stop();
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
      _playheadMs = 0;
      _activeAudioId = null;
      _audioPlaying = false;
    });
    await _audioPlayer.stop();
    await _persistProject();
    await _saveAiExtensions();
  }

  void _moveSelectedLayer(int direction) {
    final item = _selected;
    if (item == null || item.kind == 'background') return;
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
    _previewController.duration =
        Duration(milliseconds: _activeSceneDurationMs);
    if (!mounted) return;
    setState(() {
      _selectedId = null;
      _playheadMs = 0;
      _previewing = false;
      _activeAudioId = null;
    });
    await _save();
  }

  Future<void> _addScene() async {
    _recordUndo(force: true);
    final scene = widget.project.addScene();
    if (!mounted) return;
    setState(() {
      _selectedId = null;
      _playheadMs = 0;
      _previewing = false;
    });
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
      _playheadMs = 0;
      _previewing = false;
    });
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
      _playheadMs = 0;
      _previewing = false;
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
        'Backgrounds' => 'background',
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

  Future<void> _removeSelected() async {
    final removedId = _selectedId;
    if (removedId == null) return;
    _recordUndo(force: true);

    setState(() {
      widget.project.items.removeWhere(
        (item) => item.id == _selectedId,
      );

      _selectedId = null;
    });

    _visualEffects.remove(removedId);
    await _persistProject();
    await _saveAiExtensions();
  }

  StudioKeyframe? _poseAt(StudioItem item, int time) {
    return item.poseAt(time);
  }

  StudioKeyframe _currentPose(StudioItem item) {
    return _poseAt(item, _playheadMs.round()) ??
        StudioKeyframe(
          timeMs: _playheadMs.round(),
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

    final next = StudioKeyframe(
      timeMs: _playheadMs.round(),
      x: x ?? current.x,
      y: y ?? current.y,
      scale: scale ?? current.scale,
      rotation: rotation ?? current.rotation,
      motion: motion ?? current.motion,
      expression: expression ?? current.expression,
    );

    if (item.keyframes.isEmpty && _playheadMs.round() == 0) {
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
      timeMs: _playheadMs.round(),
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
            tooltip: 'Export MP4',
            onPressed: _exporting ? null : _showExportOptions,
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
          _bottomPanel(selected),
          _audioPanel(),
          _audioTimelinePanel(),
          _timelinePanel(selected),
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
            tooltip: 'Add image',
            onPressed: _importImage,
            icon: const Icon(Icons.add_photo_alternate_outlined),
          ),
        ],
      ),
    );
  }

  Widget _libraryPanel() {
    final assets = switch (_libraryTab) {
      'Backgrounds' => _backgrounds,
      'Props' => _props,
      _ => _characters,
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
                _tabButton('Backgrounds', Icons.landscape_outlined),
                _tabButton('Props', Icons.chair_outlined),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(6),
              children: [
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
                              child: AssetArtwork(
                                source: asset.source,
                              ),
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
          aspectRatio: 9 / 16,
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

                  final bg = backgrounds.isEmpty
                      ? null
                      : backgrounds.first;

                  final foreground = widget.project.items
                      .where((item) => item.kind != 'background')
                      .toList();

                  return RepaintBoundary(
                    key: _stageCaptureKey,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (bg != null)
                            EffectsRenderer.apply(
                              child: AssetArtwork(source: bg.source),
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
                            final isBuiltinCharacter =
                                item.kind == 'character' &&
                                item.source.startsWith('char_');

                            final phase =
                                (_previewing || _exporting)
                                    ? _previewController.value
                                    : 0.0;

                            final audioDrivesMouth =
                                _audioPlaying ||
                                (_exporting && _activeAudio != null);

                            final artwork = isBuiltinCharacter
                                ? CharacterRigArtwork(
                                    source: item.source,
                                    motion: audioDrivesMouth
                                        ? 'Talk'
                                        : poseMotion(
                                            item,
                                            _playheadMs.round(),
                                          ),
                                    expression: poseExpression(
                                      item,
                                      _playheadMs.round(),
                                    ),
                                    phase: _exporting
                                        ? ((_playheadMs % 1200) / 1200.0)
                                        : (_audioPlaying
                                            ? ((_audioPositionMs % 1200) /
                                                1200.0)
                                            : phase),
                                  )
                                : AssetArtwork(source: item.source);

                            final pose = _poseAt(
                              item,
                              _playheadMs.round(),
                            );

                            final px = pose?.x ?? item.x;
                            final py = pose?.y ?? item.y;
                            final ps = pose?.scale ?? item.scale;
                            final pr = pose?.rotation ?? item.rotation;

                            final displayWidth =
                                item.source.startsWith('file:')
                                    ? w * .42 * ps
                                    : w * .34 * ps;

                            final displayHeight = h * .35 * ps;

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
                                onPanUpdate: (details) {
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
                                  effects: _visualEffects[item.id] ?? const VisualEffects(),
                                  itemRotationDegrees: pr,
                                  child: Container(
                                    decoration: _selectedId == item.id
                                        ? BoxDecoration(
                                            border: Border.all(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .primary,
                                              width: 1.5,
                                            ),
                                          )
                                        : null,
                                    child: artwork,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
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

  Future<void> _showExportOptions() async {
    var quality = 720;

    final selected = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Export MP4'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Portrait 9:16 · 24 FPS · ${widget.project.scenes.length} scenes · all audio tracks mixed',
              ),
              const SizedBox(height: 12),
              RadioGroup<int>(
                groupValue: quality,
                onChanged: (value) {
                  if (value != null) {
                    setDialogState(() {
                      quality = value;
                    });
                  }
                },
                child: const Column(
                  children: [
                    RadioListTile<int>(
                      value: 720,
                      title: Text('720p (recommended)'),
                    ),
                    RadioListTile<int>(
                      value: 1080,
                      title: Text('1080p (slower, more storage)'),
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
              onPressed: () => Navigator.pop(context, quality),
              child: const Text('Export'),
            ),
          ],
        ),
      ),
    );

    if (selected != null && mounted) {
      await _exportMp4(selected);
    }
  }

  Future<void> _exportMp4(int quality) async {
    if (_exporting) return;

    final boundary =
        _stageCaptureKey.currentContext?.findRenderObject();

    if (boundary is! RenderRepaintBoundary) {
      _message('Animation canvas is not ready.');
      return;
    }

    setState(() {
      _exporting = true;
      _exportProgress = 0;
      _previewing = false;
    });

    _previewController.removeStatusListener(_handlePreviewStatus);
    _previewController.stop();

    final oldPlayhead = _playheadMs;
    final oldSceneId = widget.project.activeSceneId;
    final scenesToExport = List<StudioScene>.from(widget.project.scenes);

    Directory? frames;

    try {
      frames = await _videoExporter.createFrameDirectory();

      const fps = 24;
      final framesPerScene = scenesToExport
          .map((scene) =>
              (scene.durationMs.clamp(100, 3600000) * fps / 1000)
                  .round()
                  .clamp(1, 86400)
                  .toInt())
          .toList(growable: false);
      final frameCount = framesPerScene.fold<int>(
        0,
        (total, count) => total + count,
      );

      final pixelRatio = quality / boundary.size.width;
      var globalFrame = 0;

      for (var sceneIndex = 0;
          sceneIndex < scenesToExport.length;
          sceneIndex++) {
        if (!mounted) return;
        final scene = scenesToExport[sceneIndex];
        final sceneFrameCount = framesPerScene[sceneIndex];
        if (widget.project.activeSceneId != scene.id) {
          widget.project.selectScene(scene.id);
        }
        _previewController.duration = Duration(
          milliseconds: scene.durationMs.clamp(100, 3600000).toInt(),
        );

        for (var sceneFrame = 0;
            sceneFrame < sceneFrameCount;
            sceneFrame++) {
          if (!mounted) return;
          setState(() {
            _playheadMs = sceneFrame * 1000 / fps;
          });
          _previewController.value = sceneFrame / sceneFrameCount;
          await WidgetsBinding.instance.endOfFrame;

          final current =
              _stageCaptureKey.currentContext?.findRenderObject();
          if (current is! RenderRepaintBoundary) {
            throw StateError('Canvas capture surface is unavailable.');
          }
          final image = await current.toImage(pixelRatio: pixelRatio);
          ByteData? bytes;
          try {
            bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          } finally {
            image.dispose();
          }
          if (bytes == null) {
            throw StateError(
              'Could not capture animation frame ${globalFrame + 1}.',
            );
          }
          final frame = File(
            '${frames.path}/frame_${(globalFrame + 1).toString().padLeft(6, '0')}.png',
          );
          await frame.writeAsBytes(bytes.buffer.asUint8List(), flush: false);
          globalFrame++;
          if (globalFrame % 3 == 0 || globalFrame == frameCount) {
            if (mounted) {
              setState(() {
                _exportProgress = (globalFrame / frameCount) * 0.8;
              });
            }
          }
        }
      }

      if (mounted) {
        setState(() {
          _exportProgress = 0.9;
        });
      }

      final audioTracks = <StudioAudioClip>[];
      for (final clip in widget.project.audioClips) {
        if (await File(clip.path).exists()) audioTracks.add(clip);
      }

      final output = await _videoExporter.encodeMp4(
        framesDirectory: frames,
        frameCount: frameCount,
        width: quality,
        height: (quality * 16 / 9).round(),
        fps: fps,
        audioPaths: audioTracks.map((clip) => clip.path).toList(),
        audioStartOffsetsMs: audioTracks.map((clip) => clip.startMs).toList(),
        audioVolumes: audioTracks.map((clip) => clip.volume).toList(),
        audioSourceOffsetsMs: audioTracks.map((clip) => clip.sourceStartMs).toList(),
        audioDurationsMs: audioTracks.map((clip) => clip.durationMs).toList(),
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
        widget.project.selectScene(oldSceneId);
        _previewController.duration =
            Duration(milliseconds: _activeSceneDurationMs);
        setState(() {
          _playheadMs = oldPlayhead;
          _exporting = false;
          _exportProgress = 0;
          _previewing = false;
        });
      }
    }
  }

  // UPDATED: Compatible with the newer file_picker API.
  Future<void> _importAudio() async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.audio,
      );

      if (picked == null || picked.path == null || !mounted) {
        return;
      }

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

      await File(picked.path!).copy(target.path);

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

      final sourceDuration =
          _audioPlayer.duration?.inMilliseconds ?? clip.durationMs;
      final availableDuration = (sourceDuration - clip.sourceStartMs).clamp(1, 86400000).toInt();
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
                      max: _projectDurationMs.toDouble(),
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
                        milliseconds: (clip?.sourceStartMs ?? 0) + v.round(),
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
              const Spacer(),
              Text(
                '${(_playheadMs / 1000).toStringAsFixed(2)}s / '
                '${(_timelineDurationMs / 1000).toStringAsFixed(2)}s',
                style: const TextStyle(
                  fontSize: 10,
                  color: Colors.white60,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Add keyframe',
                onPressed: selected == null ? null : _addKeyframe,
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
          SizedBox(
            height: 35,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final item in widget.project.items)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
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
                            item.name,
                            style: const TextStyle(fontSize: 10),
                          ),
                          const SizedBox(width: 6),
                          ...item.keyframes.map(
                            (f) => InkWell(
                              onTap: () {
                                _seekTimeline(f.timeMs.toDouble());
                              },
                              onLongPress: () {
                                _deleteKeyframe(item, f);
                              },
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                child: Icon(
                                  Icons.diamond,
                                  size: 13,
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
          const Text(
            'Tap Play to preview the full scene timeline. '
            'Move the playhead, adjust size/rotation or character pose, '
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
              if (selected != null)
                IconButton(
                  tooltip: 'Visual effects',
                  visualDensity: VisualDensity.compact,
                  onPressed: _extensionsLoaded ? _editSelectedEffects : null,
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
                            onChanged: _changeScale,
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
                            onChanged: _changeRotation,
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
