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
