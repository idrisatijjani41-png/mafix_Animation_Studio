# Phase 5 — MP4 rendering

Included in source:
- Capture the editor canvas at 24 FPS and encode MP4 at 720p or 1080p.
- Export portrait 9:16 or landscape 16:9.
- Export all project scenes in order, using each scene's saved duration (1–120 seconds).
- Capture the shared stage renderer, including supported color grading, opacity, blur, brightness, crop, flip, rotation, drop shadow, masks and uploaded-image chroma key.
- Imported video clips are sought through the Android `video_player` decoder for preview and frame capture; clip start, source in-point, duration and playback speed are used.
- Mix editable audio clips, including audio extracted from imported videos, with source in-point, timeline offset, duration, volume and speed.
- Exclude editor-only selection borders and motion-path guides from exported frames.
- Apply per-scene fade-in and fade-out opacity transitions.
- Try Android H.264 MediaCodec first and fall back to FFmpeg MPEG-4 Part 2 if the device does not expose a usable H.264 encoder.
- Downloads panel lists, previews and deletes app-private MP4 exports.

Limitations:
- Video seek accuracy, codec compatibility, export performance and output quality require a real-device check on the Galaxy A14. Use 720p first.
- Chroma key currently processes uploaded image files, not built-in vector character artwork or video files.
- Export cancellation, waveform editing and phoneme-level lip sync are not included.
- Flutter/Dart analysis, automated tests, Android build and device verification were not run in this environment.
