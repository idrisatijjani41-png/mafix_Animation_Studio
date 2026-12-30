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

  String _libraryTab = 'Characters';
  String? _selectedId;

  bool _saving = false;
  bool _showLibrary = true;
  bool _previewing = false;

  double _playheadMs = 0;

  static const double _timelineDurationMs = 10000;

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

    _previewController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 10000),
    )..addListener(_onPreviewTick);

    _audioPlayer.positionStream.listen((position) {
      if (!mounted) return;

      setState(() {
        _audioPositionMs = position.inMilliseconds;
      });
    });

    _audioPlayer.durationStream.listen((duration) {
      if (!mounted || duration == null) return;

      setState(() {
        _audioDurationMs = duration.inMilliseconds;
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

  Future<void> _setCharacterMotion(String? value) async {
    final item = _selected;

    if (item == null || value == null) return;

    setState(() {
      _writePose(item, motion: value);
    });

    await _store.save(widget.project);
  }

  Future<void> _setCharacterExpression(String? value) async {
    final item = _selected;

    if (item == null || value == null) return;

    setState(() {
      _writePose(item, expression: value);
    });

    await _store.save(widget.project);
  }

  StudioItem? get _selected {
    for (final item in widget.project.items) {
      if (item.id == _selectedId) {
        return item;
      }
    }

    return null;
  }

  Future<void> _save() async {
    if (!mounted) return;

    setState(() {
      _saving = true;
    });

    try {
      await _store.save(widget.project);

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

    await _store.save(widget.project);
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

      await _store.save(widget.project);
    } catch (error) {
      if (mounted) {
        _message('Could not import image: $error');
      }
    }
  }

  Future<void> _removeSelected() async {
    if (_selectedId == null) return;

    setState(() {
      widget.project.items.removeWhere(
        (item) => item.id == _selectedId,
      );

      _selectedId = null;
    });

    await _store.save(widget.project);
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

    await _store.save(widget.project);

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

    setState(() {
      item.keyframes.removeWhere(
        (candidate) => candidate.timeMs == frame.timeMs,
      );
    });

    await _store.save(widget.project);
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
                            AssetArtwork(source: bg.source)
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
                                child: Transform.rotate(
                                  angle: pr * 3.14159 / 180,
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
              const Text(
                'Portrait 9:16 · 24 FPS · First audio track if available',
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

    Directory? frames;

    try {
      frames = await _videoExporter.createFrameDirectory();

      const fps = 24;
      const durationMs = 10000;

      final frameCount = (durationMs / 1000 * fps).round();

      final pixelRatio = quality / boundary.size.width;

      for (var i = 0; i < frameCount; i++) {
        if (!mounted) return;

        setState(() {
          _playheadMs = i * 1000 / fps;
        });

        _previewController.value = i / frameCount;

        await WidgetsBinding.instance.endOfFrame;

        final current =
            _stageCaptureKey.currentContext?.findRenderObject();

        if (current is! RenderRepaintBoundary) {
          throw StateError(
            'Canvas capture surface is unavailable.',
          );
        }

        final image = await current.toImage(
          pixelRatio: pixelRatio,
        );

        ByteData? bytes;

        try {
          bytes = await image.toByteData(
            format: ui.ImageByteFormat.png,
          );
        } finally {
          image.dispose();
        }

        if (bytes == null) {
          throw StateError(
            'Could not capture animation frame ${i + 1}.',
          );
        }

        final frame = File(
          '${frames.path}/frame_'
          '${(i + 1).toString().padLeft(6, '0')}.png',
        );

        await frame.writeAsBytes(
          bytes.buffer.asUint8List(),
          flush: false,
        );

        if (i % 3 == 0 || i == frameCount - 1) {
          if (mounted) {
            setState(() {
              _exportProgress =
                  ((i + 1) / frameCount) * 0.8;
            });
          }
        }
      }

      if (mounted) {
        setState(() {
          _exportProgress = 0.9;
        });
      }

      final audio = _activeAudio?.path;

      final output = await _videoExporter.encodeMp4(
        framesDirectory: frames,
        frameCount: frameCount,
        width: quality,
        height: (quality * 16 / 9).round(),
        fps: fps,
        audioPath: audio,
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

      setState(() {
        widget.project.audioClips.add(clip);
        _activeAudioId = clip.id;
      });

      await _loadAudio(clip);
      await _store.save(widget.project);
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

      final duration =
          _audioPlayer.duration?.inMilliseconds ?? clip.durationMs;

      clip.durationMs = duration;

      if (mounted) {
        setState(() {
          _activeAudioId = clip.id;
          _audioDurationMs = duration;
          _audioPositionMs = 0;
        });
      }

      await _store.save(widget.project);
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

    setState(() {
      widget.project.audioClips.removeWhere(
        (c) => c.id == clip.id,
      );
    });

    await _store.save(widget.project);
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
            for (final clip in widget.project.audioClips)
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
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: () => _removeAudio(clip),
                    icon: const Icon(
                      Icons.close,
                      color: Colors.redAccent,
                    ),
                  ),
                ],
              ),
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
                      _audioPlayer.seek(
                        Duration(milliseconds: v.round()),
                      );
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
              'Audio playback is available. Clip start offset and automatic phoneme-level lip sync are planned for later refinement.',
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
                '${(_playheadMs / 1000).toStringAsFixed(2)}s / 10.00s',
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
            'Tap Play to preview the full 10-second timeline. '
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
