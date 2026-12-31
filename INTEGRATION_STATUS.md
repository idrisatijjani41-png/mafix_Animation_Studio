# MAFIX Animation Studio — Integration and verification status

## Integrated source implementation

- Project library, local project persistence, multiple scenes, scene duration, undo/redo and autosave.
- Starter characters and scenes, Humans/Animals/Birds/Creatures categories, Male/Female filters, Lite/Studio/Max character detail tiers, imported image assets.
- Image and video layers. Video import copies media into app-private storage, initializes a local video controller, places the clip on a V1–V4 row, and extracts an audio stream to a separate editable audio clip when present.
- Video clip timing controls: timeline start, source in-point, duration, split-at-playhead and playback speed. These settings persist with the project and are exposed to the AI command runtime.
- Stage transforms: Position X/Y, Scale X/Y, uniform scale, rotation, flip, layer order, reset, visibility, lock and multi-select.
- Keyframes, linear interpolation, motion-path guide, text/subtitle timing and styling, BG/Text/V1–V4 layer rows, timeline zoom.
- Effects renderer: opacity, blur, brightness, color grading, crop, flip, rotation, shadow, circle/rounded masks and uploaded-image chroma key. Preview and frame-capture export share this renderer.
- Per-scene fade-in/fade-out, portrait/landscape export, 720p/1080p, MP4 encoding and Downloads preview/delete.
- Audio import and timeline: source trim, duration trim, split, move, volume and speed. Export mixes editable audio clips; audio extracted from imported video is editable independently.
- AI Agent command runtime includes scene, object, visual effect, video timing, subtitle, layer state and audio commands with validation and transaction rollback.
- First-launch token entry is gated on Home and stores the Worker token using Android secure storage. No token or paid API key is hard-coded.

## Provider and token boundary

- The Flutter app uses the configured MAFIX Worker endpoint through `HttpStudioAiProvider`.
- The app token is entered by the user and stored with Android secure storage.
- The live Worker secret, authorization and returned plan have not been verified from this local source review. A valid Worker configuration and app token are required for natural-language planning.

## Known limits

- Chroma key processes uploaded image files only; built-in vector characters and video clips are not chroma-keyed.
- Lite/Studio/Max are local procedural rendering-detail presets, not remote AI-generated character models.
- Video preview/export uses frame seeking through the Android video decoder. Exact seek timing, codec compatibility, memory use and final output must be checked on the target phone.
- Waveform editing, export cancellation, phoneme-level lip sync and advanced audio restoration are not included. Mouth movement is approximate.
- Flutter/Dart formatting, analysis, automated tests, APK build and device verification have not been run in this environment. Do not interpret source review as a passing build.
- GitHub repository files and Cloudflare Worker configuration have not been modified.
