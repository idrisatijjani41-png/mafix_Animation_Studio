import 'package:flutter_test/flutter_test.dart';
import 'package:mafix_animation_studio/models/studio_project.dart';

void main() {
  group('StudioProject persistence', () {
    test('round trips project objects, keyframes and audio clips', () {
      final project = StudioProject(id: 'project-1', name: 'Test scene');
      final item = StudioItem(
        id: 'character-1',
        name: 'Man',
        kind: 'character',
        source: 'char_man',
        x: 0.4,
        y: 0.7,
        keyframes: [
          StudioKeyframe(
            timeMs: 2500,
            x: 0.6,
            y: 0.5,
            scale: 0.9,
            rotation: 12,
            motion: 'Walk',
            expression: 'Happy',
          ),
        ],
      );
      project.items.add(item);
      project.audioClips.add(
        StudioAudioClip(
          id: 'audio-1',
          name: 'voice.mp3',
          path: '/local/voice.mp3',
          durationMs: 5000,
        ),
      );

      final restored = StudioProject.decode(project.encode());

      expect(restored.id, project.id);
      expect(restored.name, project.name);
      expect(restored.items, hasLength(1));
      expect(restored.items.single.keyframes.single.timeMs, 2500);
      expect(restored.items.single.keyframes.single.motion, 'Walk');
      expect(restored.audioClips.single.durationMs, 5000);
    });

    test('loads an older project without audio or keyframe fields', () {
      final restored = StudioProject.decode(
        '{"id":"old","name":"Old project","items":[{"id":"item","name":"Man","kind":"character","source":"char_man"}]}',
      );

      expect(restored.items.single.keyframes, isEmpty);
      expect(restored.items.single.motion, 'Idle');
      expect(restored.audioClips, isEmpty);
    });
  });
  group('StudioItem timeline interpolation', () {
    test('interpolates position, size and rotation between keyframes', () {
      final item = StudioItem(
        id: 'character',
        name: 'Man',
        kind: 'character',
        source: 'char_man',
        keyframes: [
          StudioKeyframe(
            timeMs: 0,
            x: .2,
            y: .3,
            scale: .5,
            rotation: 0,
            motion: 'Idle',
            expression: 'Neutral',
          ),
          StudioKeyframe(
            timeMs: 10000,
            x: .8,
            y: .7,
            scale: 1.5,
            rotation: 90,
            motion: 'Walk',
            expression: 'Happy',
          ),
        ],
      );

      final middle = item.poseAt(5000)!;
      expect(middle.x, closeTo(.5, .0001));
      expect(middle.y, closeTo(.5, .0001));
      expect(middle.scale, closeTo(1.0, .0001));
      expect(middle.rotation, closeTo(45, .0001));
      expect(middle.motion, 'Walk');
      expect(middle.expression, 'Happy');
    });

    test('holds base pose before a later first keyframe', () {
      final item = StudioItem(
        id: 'prop',
        name: 'Table',
        kind: 'prop',
        source: 'prop_table',
        x: .25,
        y: .4,
        keyframes: [
          StudioKeyframe(
            timeMs: 5000,
            x: .75,
            y: .8,
            scale: 1.4,
            rotation: 30,
            motion: 'Idle',
            expression: 'Neutral',
          ),
        ],
      );

      final before = item.poseAt(0)!;
      final middle = item.poseAt(2500)!;
      expect(before.x, closeTo(.25, .0001));
      expect(before.y, closeTo(.4, .0001));
      expect(middle.x, closeTo(.5, .0001));
      expect(middle.y, closeTo(.6, .0001));
    });

    test('replaces a keyframe at the same timestamp', () {
      final item = StudioItem(
        id: 'one',
        name: 'Man',
        kind: 'character',
        source: 'char_man',
      );
      StudioKeyframe frame(double x) => StudioKeyframe(
            timeMs: 1200,
            x: x,
            y: .5,
            scale: 1,
            rotation: 0,
            motion: 'Idle',
            expression: 'Neutral',
          );
      item.putKeyframe(frame(.2));
      item.putKeyframe(frame(.9));
      expect(item.keyframes, hasLength(1));
      expect(item.keyframes.single.x, .9);
    });
  });

}
