# Phase 3 — Timeline, keyframes, effects and editing

## Animation and scene timeline
- Scene playhead, preview playback, independent scene duration (1–120 seconds), keyframes, interpolation and motion-path guide.
- Video and visual layers on V1–V4, BG and Text rows. Rows support selection, visibility, lock/unlock, multi-select deletion and timeline zoom.
- Text/subtitle overlays with content, HEX color, font size, bold, outline, alignment, start time and duration.
- Per-scene fade-in and fade-out transitions, visible in preview and included in frame-capture export.
- Imported video clips persist with timeline start, source in-point and duration. They can be trimmed, moved through timing controls, split at the playhead and played at 0.1×–4×. The video source is copied to app-private storage.

## Visual effects
- Position X/Y, uniform scale, independent Scale X/Y, opacity, blur, brightness, horizontal/vertical flip and rotation.
- Color grading: saturation, contrast, temperature and tint.
- Crop width/height, drop shadow with opacity/blur/X/Y offset, circle/oval and rounded-rectangle masks.
- Chroma key for uploaded image layers with HEX key color, similarity threshold, edge smoothness and spill suppression. It produces transparent PNG data for preview/export; built-in vector characters and video files are not chroma-keyed.
- Effects are stored in the project sidecar and can be changed through the AI command runtime.

## Audio and video timeline
- Audio clips support move, source trim, duration trim, split-at-playhead, volume and 0.5×–2× speed.
- When imported video contains an audio stream, it is extracted to a separate audio clip; trim and split operations keep the video/audio source offsets aligned.
- MP4 export captures video-player frames and stage layers, then mixes editable audio tracks.

## AI Agent commands
- Scene creation/selection/duration/transitions; object move/transform/quality/state/layer order; visual effects and crop; video clip timing; keyframes/motion/expression; text/subtitle creation/editing; audio add/update/split/remove; timeline seek.
- Commands are validated and applied transactionally after the user reviews the plan.

## Limitations and verification
- Chroma key is image-only. Imported video uses Android video decoder frame seeking; frame-accurate export and device performance require real-device verification.
- Animal, bird and creature starter artwork is procedural and does not yet have the human rig's full motion/expression system.
- Waveform editing, export cancellation and phoneme-level lip sync are not included.
- Flutter/Dart analysis, automated tests, APK build and device verification have not been run in this environment.
