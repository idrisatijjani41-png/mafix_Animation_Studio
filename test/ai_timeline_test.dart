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

  test('visual effects decode old JSON without rotation', () {
    final effects = VisualEffects.fromJson({'opacity': .5, 'flipX': true});
    expect(effects.opacity, .5);
    expect(effects.flipX, isTrue);
    expect(effects.rotation, 0);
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
