# MAFIX AI Engine — editor integration status

## Integrated commands and project context

- Scene create/select/duplicate/delete, scene duration and fade transitions.
- Object add/remove/select/multi-select, move/transform, quality tier, layer order, visibility and lock state.
- Visual effects: opacity, blur, brightness, saturation, contrast, temperature, tint, Scale X/Y, crop width/height, flip, rotation, speed, mask, shadow and uploaded-image chroma-key settings.
- Text/subtitle creation and editing with timing and style.
- Imported video clip timing updates through `object.set_video_clip` (timeline start, source in-point and duration).
- Animation keyframes, motion/expression changes, audio add/update/split/remove and timeline seek.
- Plans are validated before execution; execution uses a transaction snapshot and rolls back on failure.
- Project context includes all scenes, layer IDs, object timing/keyframes and audio metadata. App-private file paths are redacted before project context is sent to the Worker.

## Persistence and renderer

- Project objects and scenes remain in the `.mafix` project JSON. AI-only visual effect metadata and timeline document are stored in a per-project `.ai-extension.json` sidecar.
- The editor uses `EffectsRenderer` for both preview and MP4 frame capture.
- Timeline sidecar includes BG, V1–V4, Text and Audio tracks. Imported video clips are represented as V1–V4 clips; audio clips remain independently editable.

## Provider and token boundary

- `HttpStudioAiProvider` sends an HTTPS JSON request to the configured Cloudflare Worker endpoint and expects a `StudioCommandPlan` JSON response.
- First launch asks for the user's Worker `APP_TOKEN`; it is stored using Android secure storage. No token or paid AI API key is hard-coded.
- The Worker deployment, secret binding, authorization and live response have not been verified from this local source review.

## Limits

- Chroma key works on uploaded image files only, not built-in vector artwork or video.
- Video clip frame seeking depends on the Android decoder; frame-accurate output needs device testing.
- No waveform editor, export cancellation or phoneme-level lip sync is included.
- Flutter/Dart analysis, automated tests, APK build and device testing were not run in this environment.
