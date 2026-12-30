# Phase 3 — Timeline, keyframes, effects and audio editing

## Existing object animation timeline
- Scene playhead and playback preview.
- Per-object keyframe snapshots, linear interpolation of position/scale/rotation, motion/expression changes, keyframe markers and deletion.

## Integrated Phase 3 editing
- Visual effects preview: opacity, blur, brightness, horizontal/vertical flip and rotation. The stage capture path used for MP4 export includes these effects.
- Audio clip move, source trim, duration trim, split-at-playhead and volume controls.
- MP4 audio composition applies source in-point, timeline offset, clip duration and volume for each track before mixing.
- Timeline document validation and immutable move/trim/split/volume operations.
- Effects and timeline extension data are persisted separately from legacy project JSON.

## Limitations
- Chroma-key and rim-light are represented in metadata but not rendered.
- Per-clip speed changes are not rendered.
- Natural-language AI plan generation needs a configured free provider implementation.
- Flutter/Dart analysis, automated Flutter tests, Android build and device verification were not run in this environment because the SDK/toolchain is unavailable.
