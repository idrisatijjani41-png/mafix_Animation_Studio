import 'package:flutter_test/flutter_test.dart';
import 'package:mafix_animation_studio/ai_engine/extension/timeline_models.dart';
import 'package:mafix_animation_studio/ai_engine/extension/visual_effects.dart';
import 'package:mafix_animation_studio/ai_engine/timeline/timeline_editing_engine.dart';
import 'package:mafix_animation_studio/ai_engine/timeline/timeline_validator.dart';

void main() {
  const engine = TimelineEditingEngine();
  const validator = TimelineValidator();

  TimelineDocument sample() => TimelineDocument(
        tracks: const [
          TimelineTrack(
            id: 'audio',
            name: 'Audio',
            kind: TimelineTrackKind.audio,
          ),
        ],
        clips: const [
          TimelineClip(
            id: 'clip-a',
            trackId: 'audio',
            assetId: '/tmp/audio.mp3',
            startMs: 1000,
            durationMs: 6000,
            sourceStartMs: 500,
            volume: .8,
          ),
        ],
      );

  test('move and trim keep immutable source document unchanged', () {
    final original = sample();
    final moved = engine.moveClip(original, clipId: 'clip-a', newStartMs: 2000);
    final trimmed = engine.trimClip(
      moved,
      clipId: 'clip-a',
      startMs: 2500,
      sourceStartMs: 1500,
      durationMs: 3000,
    );
    expect(original.clips.single.startMs, 1000);
    expect(trimmed.clips.single.startMs, 2500);
    expect(trimmed.clips.single.sourceStartMs, 1500);
    expect(trimmed.clips.single.durationMs, 3000);
  });

  test('split creates two adjacent clips with continuous source offsets', () {
    final split = engine.splitClip(
      sample(),
      clipId: 'clip-a',
      splitAtMs: 3500,
      rightClipId: 'clip-b',
    );
    expect(split.clips, hasLength(2));
    final left = split.clips.first;
    final right = split.clips.last;
    expect(left.durationMs, 2500);
    expect(right.startMs, 3500);
    expect(right.sourceStartMs, 3000);
    expect(right.durationMs, 3500);
    expect(validator.validate(split).isValid, isTrue);
  });

  test('audio volume is validated and applied', () {
    final updated = engine.setAudioVolume(sample(), clipId: 'clip-a', volume: .25);
    expect(updated.clips.single.volume, .25);
    expect(() => engine.setAudioVolume(sample(), clipId: 'clip-a', volume: 1.5),
        throwsArgumentError);
  });

  test('audio playback speed is bounded and split source offsets respect speed', () {
    final sped = engine.setAudioSpeed(sample(), clipId: 'clip-a', speed: 1.5);
    expect(sped.clips.single.speed, 1.5);
    final split = engine.splitClip(
      sped,
      clipId: 'clip-a',
      splitAtMs: 3500,
      rightClipId: 'clip-speed-b',
    );
    expect(split.clips.last.sourceStartMs, 4250);
    expect(split.clips.last.speed, 1.5);
    expect(validator.validate(split).isValid, isTrue);
    expect(() => engine.setAudioSpeed(sample(), clipId: 'clip-a', speed: 3),
        throwsArgumentError);
  });

  test('visual effects decode old JSON without rotation', () {
    final effects = VisualEffects.fromJson({'opacity': .5, 'flipX': true});
    expect(effects.opacity, .5);
    expect(effects.flipX, isTrue);
    expect(effects.rotation, 0);
  });

  test('color grading values persist and remain bounded', () {
    final effects = VisualEffects.fromJson({
      'saturation': 1.4,
      'contrast': .8,
      'temperature': -.35,
      'tint': .2,
      'speed': 1.75,
      'scaleX': 1.4,
      'scaleY': .8,
      'cropWidth': .75,
      'cropHeight': .6,
    });
    final restored = VisualEffects.fromJson(effects.toJson());
    expect(restored.saturation, closeTo(1.4, .0001));
    expect(restored.contrast, closeTo(.8, .0001));
    expect(restored.temperature, closeTo(-.35, .0001));
    expect(restored.tint, closeTo(.2, .0001));
    expect(restored.speed, closeTo(1.75, .0001));
    expect(restored.scaleX, closeTo(1.4, .0001));
    expect(restored.scaleY, closeTo(.8, .0001));
    expect(restored.cropWidth, closeTo(.75, .0001));
    expect(restored.cropHeight, closeTo(.6, .0001));

    final bounded = VisualEffects.fromJson({
      'saturation': 9,
      'contrast': -4,
      'temperature': 5,
      'tint': -5,
    });
    expect(bounded.saturation, 2);
    expect(bounded.contrast, 0);
    expect(bounded.temperature, 1);
    expect(bounded.tint, -1);
  });

  test('mask and shadow settings persist through visual effects JSON', () {
    final effects = VisualEffects.fromJson({
      'maskType': 'circle',
      'chromaKey': {
        'enabled': true,
        'color': '#00FF00',
        'similarity': .3,
        'smoothness': .2,
        'spill': .1,
      },
      'shadow': {
        'enabled': true,
        'opacity': .35,
        'blur': 20,
        'offsetX': -3,
        'offsetY': 8,
      },
    });
    final restored = VisualEffects.fromJson(effects.toJson());
    expect(restored.maskType, 'circle');
    expect(restored.chromaKey.enabled, isTrue);
    expect(restored.chromaKey.color, '#00FF00');
    expect(restored.chromaKey.similarity, closeTo(.3, .0001));
    expect(restored.shadow.enabled, isTrue);
    expect(restored.shadow.opacity, closeTo(.35, .0001));
    expect(restored.shadow.blur, 20);
    expect(restored.shadow.offsetX, -3);
    expect(restored.shadow.offsetY, 8);
  });

  test('timeline validator allows video speed range while keeping audio bounded', () {
    final document = TimelineDocument(
      tracks: const [
        TimelineTrack(id: 'video', name: 'V1', kind: TimelineTrackKind.video),
        TimelineTrack(id: 'audio', name: 'Audio', kind: TimelineTrackKind.audio),
      ],
      clips: const [
        TimelineClip(id: 'video-clip', trackId: 'video', assetId: 'video-clip', startMs: 0, durationMs: 2000, speed: 3.5),
        TimelineClip(id: 'audio-clip', trackId: 'audio', assetId: 'audio.mp3', startMs: 0, durationMs: 2000, speed: 1.5),
      ],
    );
    expect(validator.validate(document).isValid, isTrue);
  });

  test('validator detects broken clip track references', () {
    final invalid = TimelineDocument(
      tracks: const [],
      clips: const [
        TimelineClip(
          id: 'clip',
          trackId: 'missing',
          assetId: 'audio.mp3',
          startMs: 0,
          durationMs: 1000,
        ),
      ],
    );
    expect(validator.validate(invalid).isValid, isFalse);
  });
}
