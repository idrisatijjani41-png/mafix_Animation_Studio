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
          startMs: 2500,
          durationMs: 5000,
          volume: 0.65,
          sourceStartMs: 1250,
          speed: 1.25,
        ),
      );

      final restored = StudioProject.decode(project.encode());

      expect(restored.id, project.id);
      expect(restored.name, project.name);
      expect(restored.items, hasLength(1));
      expect(restored.items.single.keyframes.single.timeMs, 2500);
      expect(restored.items.single.keyframes.single.motion, 'Walk');
      expect(restored.audioClips.single.durationMs, 5000);
      expect(restored.audioClips.single.startMs, 2500);
      expect(restored.audioClips.single.volume, closeTo(0.65, 0.0001));
      expect(restored.audioClips.single.sourceStartMs, 1250);
      expect(restored.audioClips.single.speed, 1.25);
    });

    test('persists imported video clip timing and layer state', () {
      final project = StudioProject(id: 'video-project', name: 'Video project');
      project.items.add(StudioItem(
        id: 'video-1',
        name: 'sample.mp4',
        kind: 'video',
        source: 'file:/private/sample.mp4',
        startMs: 2400,
        durationMs: 6200,
        sourceStartMs: 1300,
        sourceDurationMs: 15000,
        visible: true,
      ));
      final restored = StudioProject.decode(project.encode());
      final video = restored.items.single;
      expect(video.kind, 'video');
      expect(video.startMs, 2400);
      expect(video.durationMs, 6200);
      expect(video.sourceStartMs, 1300);
      expect(video.sourceDurationMs, 15000);
    });

    test('migrates legacy items into the first scene', () {
      final restored = StudioProject.decode(
        '{"id":"legacy","name":"Legacy","items":[{"id":"a","name":"Man","kind":"character","source":"char_man"}]}',
      );

      expect(restored.scenes, hasLength(1));
      expect(restored.activeScene.name, 'Scene 1');
      expect(restored.items.single.id, 'a');
    });

    test('persists each scene duration independently', () {
      final project = StudioProject(id: 'durations', name: 'Duration test');
      project.activeScene.durationMs = 7500;
      project.activeScene.fadeInMs = 500;
      project.activeScene.fadeOutMs = 750;
      final second = project.addScene(name: 'Long scene', durationMs: 42000);
      second.durationMs = 42000;

      final restored = StudioProject.decode(project.encode());

      expect(restored.scenes, hasLength(2));
      expect(restored.scenes.first.durationMs, 7500);
      expect(restored.scenes.first.fadeInMs, 500);
      expect(restored.scenes.first.fadeOutMs, 750);
      expect(restored.scenes.last.durationMs, 42000);
    });

    test('persists layer visibility and lock state', () {
      final project = StudioProject(id: 'layer-state', name: 'Layer state');
      project.items.add(StudioItem(
        id: 'layer-1', name: 'Layer', kind: 'character', source: 'char_man',
        visible: false, locked: true, renderTier: 'Max',
      ));
      final restored = StudioProject.decode(project.encode());
      expect(restored.items.single.visible, isFalse);
      expect(restored.items.single.locked, isTrue);
      expect(restored.items.single.renderTier, 'Max');
    });

    test('persists subtitle text styling and timing', () {
      final project = StudioProject(id: 'subtitles', name: 'Subtitle test');
      project.items.add(StudioItem(
        id: 'subtitle-1',
        name: 'Subtitle',
        kind: 'text',
        source: 'Hello world',
        textColor: '#FFDD00',
        textFontSize: 34,
        textBold: true,
        textOutline: false,
        textAlign: 'left',
        startMs: 1250,
        durationMs: 3200,
      ));

      final restored = StudioProject.decode(project.encode());
      final subtitle = restored.items.single;
      expect(subtitle.kind, 'text');
      expect(subtitle.source, 'Hello world');
      expect(subtitle.textColor, '#FFDD00');
      expect(subtitle.textFontSize, 34);
      expect(subtitle.textBold, isTrue);
      expect(subtitle.textOutline, isFalse);
      expect(subtitle.textAlign, 'left');
      expect(subtitle.startMs, 1250);
      expect(subtitle.durationMs, 3200);
    });

    test('persists multiple scenes and the selected scene', () {
      final project = StudioProject(id: 'multi', name: 'Multi scene');
      project.items.add(StudioItem(
        id: 'first-item', name: 'Man', kind: 'character', source: 'char_man'));
      final second = project.addScene(name: 'Second');
      second.items.add(StudioItem(
        id: 'second-item', name: 'Woman', kind: 'character', source: 'char_woman'));

      final restored = StudioProject.decode(project.encode());

      expect(restored.scenes, hasLength(2));
      expect(restored.activeScene.name, 'Second');
      expect(restored.items.single.id, 'second-item');
      restored.selectScene(restored.scenes.first.id);
      expect(restored.items.single.id, 'first-item');
    });

    test('restores complete project state from a history snapshot', () {
      final project = StudioProject(id: 'history', name: 'Before');
      project.items.add(StudioItem(
        id: 'before-item', name: 'Man', kind: 'character', source: 'char_man'));
      final snapshot = StudioProject.decode(project.encode());

      project.name = 'After';
      project.items.clear();
      project.addScene(name: 'Extra');
      project.audioClips.add(StudioAudioClip(
        id: 'sound', name: 'sound.mp3', path: '/sound.mp3'));

      project.restoreFrom(snapshot);

      expect(project.name, 'Before');
      expect(project.scenes, hasLength(1));
      expect(project.items.single.id, 'before-item');
      expect(project.audioClips, isEmpty);
    });

    test('duplicates scene contents independently and protects final scene', () {
      final project = StudioProject(id: 'copy', name: 'Copy test');
      project.items.add(StudioItem(
        id: 'source-item', name: 'Man', kind: 'character', source: 'char_man'));

      final copy = project.duplicateActiveScene();
      expect(copy.items, hasLength(1));
      expect(copy.items.single.id, 'source-item');
      copy.items.single.x = .9;
      expect(project.scenes.first.items.single.x, .5);

      expect(project.removeActiveScene(), isTrue);
      expect(project.scenes, hasLength(1));
      expect(project.removeActiveScene(), isFalse);
    });

    test('loads an older project without audio or keyframe fields', () {
      final restored = StudioProject.decode(
        '{"id":"old","name":"Old project","items":[{"id":"item","name":"Man","kind":"character","source":"char_man"}]}',
      );

      expect(restored.items.single.keyframes, isEmpty);
      expect(restored.items.single.motion, 'Idle');
      expect(restored.audioClips, isEmpty);
    });

    test('loads old audio clip JSON with a zero source trim offset', () {
      final restored = StudioProject.decode(
        '{"id":"old-audio","name":"Old audio","audioClips":[{"id":"a","name":"voice","path":"/voice.mp3","durationMs":5000}]}',
      );
      expect(restored.audioClips.single.sourceStartMs, 0);
      expect(restored.audioClips.single.durationMs, 5000);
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
