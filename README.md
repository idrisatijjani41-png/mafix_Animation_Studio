# MAFIX Animation Studio

Offline-first Android animation and video-editing studio. Projects and imported media are copied into app-private storage. Core editing and export do not require a paid API, subscription, billing setup or payment card. The app asks for the private Worker token on first launch; after setup, the natural-language AI Agent is available when the Worker is deployed and authorized.

## Included editing tools

- Local project library, autosave, undo/redo, multiple scenes and independent scene durations.
- Starter library: Humans (Male/Female), Animals, Birds and Creatures; built-in characters offer Lite/Studio/Max detail presets. Imported flat images are not automatically rigged.
- Import image layers and video clips. Video clips have timeline start, source in-point, duration, split-at-playhead and 0.1×–4× playback-speed controls. When a video has an audio stream, the app extracts it to a separate editable audio clip.
- Portrait 9:16 or landscape 16:9 canvas; Position X/Y, Scale X/Y, uniform scale, rotation, flip, layer ordering and reset.
- Timeline playhead, keyframes, interpolated motion, motion-path guide, V1–V4 video/visual rows, BG and Text rows, visibility, lock/unlock, multi-select deletion and zoom.
- Text/subtitle overlays with editable content, HEX color, font size, bold, outline, alignment and start/duration timing.
- Visual effects: opacity, blur, brightness, saturation, contrast, temperature, tint, crop width/height, flip, rotation, drop shadow, circle/oval and rounded-rectangle masks.
- Chroma key for uploaded image layers, with key color, similarity threshold, edge smoothness and spill suppression. Processing preserves transparency and caps working image size to reduce memory use on 4 GB devices. It does not chroma-key built-in vector characters or video clips.
- Per-scene fade-in and fade-out transitions.
- Audio timeline: import, playback, move, source trim, duration trim, split, volume and 0.5×–2× speed. Video audio, when present, is extracted to an editable audio track.
- MP4 export at 720p or 1080p, 24 FPS, portrait or landscape. The editor captures the stage frame-by-frame, including supported effects and video-player frames, then mixes audio. Android H.264 MediaCodec is tried first, with MPEG-4 Part 2 fallback. The Downloads panel lists, previews and deletes app-private MP4 exports.
- Optional MAFIX AI Agent commands for scenes, objects, video-clip timing, visual effects, subtitles, layer state, audio and timeline edits. Commands are previewed before applying.
- GitHub Actions workflow for analysis, tests and release APK build. The workflow does not push source changes.

## Private AI token

On first launch, the app asks for the private Cloudflare Worker `APP_TOKEN`. It is stored using Android secure storage and is not embedded in Flutter source or the APK. The live Worker authorization and response still require a valid deployed Worker secret and token.

## Build on a computer

Requirements: Flutter stable 3.44 or later (Dart 3.12+), Android SDK command-line tools, and JDK 17.

```bash
./build_android.sh
```

The script resolves packages, formats Dart files, runs `flutter analyze`, runs `flutter test`, then builds `build/app/outputs/flutter-apk/app-release.apk`. The APK is debug-key signed for sideload testing; it is not a Play Store signing configuration.

## Build using GitHub Actions

1. Copy the changed/new source files into your repository.
2. Open **Actions** and run **Build MAFIX Animation Studio APK** (or push a change to `main`/`master`).
3. Download the `mafix-animation-studio-release-apk` artifact from the completed workflow.

No workflow in this project writes source changes back to GitHub.

## Device-test notes

- Imported video preview/export uses the Android video decoder through `video_player`; frame-seek accuracy and performance need a real-device check. Use 720p first on the Galaxy A14; 1080p, long clips and large source files may take longer and use more temporary storage.
- Chroma key works on uploaded image files, not built-in vector character artwork or video files.
- Waveform editing, export cancellation, phoneme-level lip sync and advanced audio restoration are not included. Character mouth movement remains a simple playback-driven flap.
- Gallery export requires Android 10 or newer; on older Android versions, the encoded MP4 remains in app-private storage.
- Flutter/Dart analysis, automated tests, APK build and physical-device testing have not been run in this environment. Source-level review is not proof that the APK builds or runs.
