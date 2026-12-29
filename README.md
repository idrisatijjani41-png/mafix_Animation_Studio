# MAFIX Animation Studio

Offline-first 2D animation editor for Android. Project files, imported images and audio are stored locally on the device. The app does not require an account, paid API, cloud rendering service, subscription, or payment card.

## Included in this project

- Project creation, local save/load and deletion.
- Starter 2D character, background and prop library.
- Import images from Android's system photo picker and keep app-private copies.
- Portrait 9:16 scene canvas; move, scale and rotate objects.
- Procedural built-in character poses and expressions. Imported flat images are not automatically rigged.
- One 10-second timeline with play preview, keyframe creation/deletion and linear interpolation of position, scale, rotation, motion and expression.
- Import and play an audio clip; basic playback-driven mouth movement for built-in characters. This is not phoneme-accurate lip sync.
- MP4 export at 720p or 1080p, 24 FPS, portrait 9:16. Android H.264 MediaCodec is tried first, with MPEG-4 Part 2 fallback; Android 10+ Gallery save is implemented through MediaStore.
- GitHub Actions workflow for analysis, tests and release APK build. The workflow only reads the repository and uploads the build artifact; it does not push changes.

## Build on a computer

Requirements: Flutter stable 3.41 or later, Android SDK, Android SDK command-line tools, and JDK 17.

```bash
./build_android.sh
```

The script resolves packages, formats Dart files, runs `flutter analyze`, runs `flutter test`, then builds `build/app/outputs/flutter-apk/app-release.apk`. The APK is debug-key signed for sideload testing; it is not a Play Store signing configuration.

## Build using GitHub Actions

1. Upload/extract this project into your own repository.
2. Open **Actions** and run **Build MAFIX Animation Studio APK** (or push a change to `main`/`master`).
3. Download the `mafix-animation-studio-release-apk` artifact from the completed workflow.

No workflow in this project writes source changes back to GitHub.

## Important limits before device testing

- The timeline currently contains one 10-second scene. Multi-scene editing is not included.
- Export currently targets portrait 9:16 only. Landscape export is not included.
- Audio export uses the selected/first audio clip from time zero. Multiple audio tracks, clip offsets and mixing controls are not included.
- Mouth movement is a simple playback-driven flap, not automatic phoneme or word synchronization.
- Export captures 240 PNG frames before encoding. On a 4 GB phone, 720p is the recommended first test; 1080p can take longer and use substantial temporary storage.
- The APK has not been built or tested on a physical Samsung Galaxy A14 in this environment. Use the build script or Actions, then test on the phone.

See `INTEGRATION_STATUS.md` and the phase status files for implementation and verification details.
