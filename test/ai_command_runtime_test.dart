import 'package:flutter_test/flutter_test.dart';
import 'package:mafix_animation_studio/ai_engine/commands/command.dart';
import 'package:mafix_animation_studio/ai_engine/integration/project_command_runtime.dart';
import 'package:mafix_animation_studio/models/studio_project.dart';

void main() {
  test('project command runtime applies visual effects and persists rollback-safe state', () async {
    final project = StudioProject(id: 'runtime-project', name: 'Runtime');
    final item = StudioItem(
      id: 'object-1', name: 'Character', kind: 'character', source: 'char_man');
    project.items.add(item);
    final runtime = ProjectCommandRuntime(project: project);

    await runtime.beginTransaction('visual');
    await runtime.execute(const StudioCommand(
      action: 'object.set_visual',
      targetId: 'object-1',
      params: {'opacity': .4, 'flipX': true, 'rotation': 20},
    ));
    await runtime.commitTransaction();
    expect(runtime.effects['object-1']?.opacity, .4);
    expect(runtime.effects['object-1']?.flipX, isTrue);
    expect(runtime.effects['object-1']?.rotation, 20);

    await runtime.beginTransaction('remove object');
    await runtime.execute(const StudioCommand(
      action: 'object.remove', targetId: 'object-1'));
    expect(project.items, isEmpty);
    await runtime.rollbackTransaction();
    expect(project.items, hasLength(1));
    expect(runtime.effects['object-1']?.opacity, .4);
  });

  test('AI project context advertises video and redacts local media paths', () {
    final project = StudioProject(id: 'private-context', name: 'Private context');
    project.items.add(StudioItem(
      id: 'private-video', name: 'private.mp4', kind: 'video',
      source: 'file:/data/user/0/app/files/private.mp4',
      durationMs: 1000, sourceDurationMs: 3000,
    ));
    final runtime = ProjectCommandRuntime(project: project);
    final context = runtime.safeProjectContext;
    final capabilities = context['capabilities'] as Map<String, dynamic>;
    final scenes = context['scenes'] as List<dynamic>;
    final objects = scenes.first['objects'] as List<dynamic>;
    expect(capabilities['supportsVideoClips'], isTrue);
    expect(objects.single['source'], 'local_file');
    expect(objects.single['sourceDurationMs'], 3000);
  });

  test('AI can update audio playback speed', () async {
    final project = StudioProject(id: 'audio-speed', name: 'Audio speed');
    project.audioClips.add(StudioAudioClip(
      id: 'audio-speed-clip', name: 'voice', path: '/tmp/voice.mp3',
      durationMs: 4000,
    ));
    final runtime = ProjectCommandRuntime(project: project);
    await runtime.beginTransaction('speed audio');
    await runtime.execute(const StudioCommand(
      action: 'audio.update',
      targetId: 'audio-speed-clip',
      params: {'speed': 1.5},
    ));
    await runtime.commitTransaction();
    expect(project.audioClips.single.speed, 1.5);
  });

  test('AI can move and trim an imported video clip with linked audio', () async {
    final project = StudioProject(id: 'video-runtime', name: 'Video runtime');
    project.activeScene.durationMs = 6000;
    project.addScene(name: 'Second scene', durationMs: 6000);
    project.items.add(StudioItem(
      id: 'video-clip', name: 'clip.mp4', kind: 'video',
      source: 'file:/tmp/clip.mp4', durationMs: 8000,
    ));
    project.audioClips.add(StudioAudioClip(
      id: 'video-clip_audio', name: 'clip audio', path: '/tmp/audio.m4a',
      durationMs: 8000,
    ));
    final runtime = ProjectCommandRuntime(project: project);
    await runtime.beginTransaction('trim video');
    await runtime.execute(const StudioCommand(
      action: 'object.set_video_clip',
      targetId: 'video-clip',
      params: {'startMs': 1200, 'sourceStartMs': 700, 'durationMs': 4200},
    ));
    await runtime.commitTransaction();
    expect(project.items.single.startMs, 1200);
    expect(project.items.single.sourceStartMs, 700);
    expect(project.items.single.durationMs, 4200);
    expect(project.audioClips.single.startMs, 7200);
    expect(project.audioClips.single.sourceStartMs, 700);
    expect(project.audioClips.single.durationMs, 4200);
  });

  test('AI video speed keeps extracted audio speed aligned', () async {
    final project = StudioProject(id: 'video-speed', name: 'Video speed');
    project.items.add(StudioItem(
      id: 'video-speed-layer', name: 'clip.mp4', kind: 'video',
      source: 'file:/tmp/clip.mp4', durationMs: 8000, sourceDurationMs: 8000,
    ));
    project.audioClips.add(StudioAudioClip(
      id: 'video-speed-layer_audio', name: 'clip audio', path: '/tmp/audio.m4a',
      durationMs: 8000,
    ));
    final runtime = ProjectCommandRuntime(project: project);
    await runtime.beginTransaction('video speed');
    await runtime.execute(const StudioCommand(
      action: 'object.set_visual',
      targetId: 'video-speed-layer',
      params: {'speed': 1.75},
    ));
    await runtime.commitTransaction();
    expect(runtime.effects['video-speed-layer']?.speed, 1.75);
    expect(project.items.single.durationMs, 4571);
    expect(project.audioClips.single.speed, 1.75);
    expect(project.audioClips.single.durationMs, 4571);
  });

  test('AI can set scene fade transitions', () async {
    final project = StudioProject(id: 'transition-project', name: 'Transitions');
    final runtime = ProjectCommandRuntime(project: project);
    await runtime.beginTransaction('fade transitions');
    await runtime.execute(const StudioCommand(
      action: 'scene.set_transition',
      params: {'fadeInMs': 600, 'fadeOutMs': 900},
    ));
    await runtime.commitTransaction();
    expect(project.activeScene.fadeInMs, 600);
    expect(project.activeScene.fadeOutMs, 900);
  });

  test('AI can change built-in character quality tier', () async {
    final project = StudioProject(id: 'quality-project', name: 'Quality');
    project.items.add(StudioItem(
      id: 'quality-character', name: 'Man', kind: 'character', source: 'char_man'));
    final runtime = ProjectCommandRuntime(project: project);
    await runtime.beginTransaction('set character tier');
    await runtime.execute(const StudioCommand(
      action: 'object.set_quality',
      targetId: 'quality-character',
      params: {'tier': 'Max'},
    ));
    await runtime.commitTransaction();
    expect(project.items.single.renderTier, 'Max');
  });

  test('AI can hide and lock a layer', () async {
    final project = StudioProject(id: 'state-project', name: 'State');
    project.items.add(StudioItem(
      id: 'state-layer', name: 'Layer', kind: 'character', source: 'char_man'));
    final runtime = ProjectCommandRuntime(project: project);
    await runtime.beginTransaction('lock layer');
    await runtime.execute(const StudioCommand(
      action: 'object.set_state',
      targetId: 'state-layer',
      params: {'visible': false, 'locked': true},
    ));
    await runtime.commitTransaction();
    expect(project.items.single.visible, isFalse);
    expect(project.items.single.locked, isTrue);
  });

  test('AI can create and edit subtitle text with timing', () async {
    final project = StudioProject(id: 'text-project', name: 'Text');
    final runtime = ProjectCommandRuntime(project: project);
    await runtime.beginTransaction('add subtitle');
    await runtime.execute(const StudioCommand(
      action: 'object.add',
      params: {
        'id': 'subtitle-ai',
        'kind': 'text',
        'name': 'Subtitle',
        'source': 'First line',
        'textColor': '#FFFF00',
        'textFontSize': 32,
        'startMs': 1000,
        'durationMs': 4000,
      },
    ));
    await runtime.execute(const StudioCommand(
      action: 'object.set_text',
      targetId: 'subtitle-ai',
      params: {
        'text': 'Updated line',
        'textAlign': 'left',
        'textOutline': false,
        'startMs': 1500,
        'durationMs': 2500,
      },
    ));
    await runtime.commitTransaction();
    final subtitle = project.items.single;
    expect(subtitle.source, 'Updated line');
    expect(subtitle.textColor, '#FFFF00');
    expect(subtitle.textFontSize, 32);
    expect(subtitle.textAlign, 'left');
    expect(subtitle.textOutline, isFalse);
    expect(subtitle.startMs, 1500);
    expect(subtitle.durationMs, 2500);
  });

  test('AI visual command applies mask, color grading and shadow settings', () async {
    final project = StudioProject(id: 'effects-project', name: 'Effects');
    project.items.add(StudioItem(
      id: 'object-effects', name: 'Object', kind: 'character', source: 'char_man'));
    final runtime = ProjectCommandRuntime(project: project);
    await runtime.beginTransaction('advanced visual effects');
    await runtime.execute(const StudioCommand(
      action: 'object.set_visual',
      targetId: 'object-effects',
      params: {
        'maskType': 'circle',
        'saturation': 1.3,
        'contrast': .9,
        'speed': 1.4,
        'scaleX': 1.5,
        'scaleY': .75,
        'cropWidth': .8,
        'cropHeight': .7,
        'shadowEnabled': true,
        'shadowOpacity': .4,
        'shadowBlur': 18,
        'shadowOffsetX': 5,
        'shadowOffsetY': -2,
        'chromaKeyEnabled': true,
        'chromaKeyColor': '#00FF00',
        'chromaKeySimilarity': .3,
        'chromaKeySmoothness': .2,
        'chromaKeySpill': .15,
      },
    ));
    await runtime.commitTransaction();
    final effects = runtime.effects['object-effects']!;
    expect(effects.maskType, 'circle');
    expect(effects.saturation, closeTo(1.3, .0001));
    expect(effects.contrast, closeTo(.9, .0001));
    expect(effects.speed, closeTo(1.4, .0001));
    expect(effects.scaleX, closeTo(1.5, .0001));
    expect(effects.scaleY, closeTo(.75, .0001));
    expect(effects.cropWidth, closeTo(.8, .0001));
    expect(effects.cropHeight, closeTo(.7, .0001));
    expect(effects.shadow.enabled, isTrue);
    expect(effects.shadow.opacity, closeTo(.4, .0001));
    expect(effects.shadow.blur, 18);
    expect(effects.shadow.offsetX, 5);
    expect(effects.shadow.offsetY, -2);
    expect(effects.chromaKey.enabled, isTrue);
    expect(effects.chromaKey.color, '#00FF00');
    expect(effects.chromaKey.similarity, closeTo(.3, .0001));
    expect(effects.chromaKey.smoothness, closeTo(.2, .0001));
    expect(effects.chromaKey.spill, closeTo(.15, .0001));
  });

  test('audio split keeps source continuity and timeline placement', () async {
    final project = StudioProject(id: 'audio-project', name: 'Audio');
    project.audioClips.add(StudioAudioClip(
      id: 'audio-a', name: 'Voice', path: '/tmp/voice.mp3',
      startMs: 1000, durationMs: 6000, sourceStartMs: 500, volume: .7));
    final runtime = ProjectCommandRuntime(project: project);
    await runtime.beginTransaction('split audio');
    await runtime.execute(const StudioCommand(
      action: 'audio.split', targetId: 'audio-a',
      params: {'splitAtMs': 3500, 'newId': 'audio-b'},
    ));
    await runtime.commitTransaction();

    expect(project.audioClips, hasLength(2));
    expect(project.audioClips[0].durationMs, 2500);
    expect(project.audioClips[1].startMs, 3500);
    expect(project.audioClips[1].sourceStartMs, 3000);
    expect(project.audioClips[1].durationMs, 3500);
  });
}
