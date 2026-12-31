# Third-party notices

MAFIX Animation Studio uses third-party Flutter packages. Their respective licenses remain applicable.

- `ffmpeg_kit_flutter_new_full` is the FFmpegKit Full variant. It is licensed under LGPL-3.0 and excludes the GPL-only codecs (including x264, x265, xvidcore and vid.stab). The app requests Android's `h264_mediacodec` encoder for MP4 output. Review the exact package AAR notices and LGPL obligations before redistributing a built APK.
- Flutter, Dart, `image_picker`, `path_provider`, `file_picker`, `just_audio`, and their transitive dependencies retain their upstream licenses.
- `image` is used for local chroma-key pixel processing and retains its upstream MIT license.
- `video_player` is used to preview imported video clips and exported MP4 files and retains its upstream BSD-3-Clause license.

The LGPL-3.0 text is included in `licenses/LGPL-3.0.txt`. This file is not a replacement for the exact notices shipped by each dependency.
