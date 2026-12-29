# Phase 5 — MP4 rendering

Included in source: capture 240 canvas frames for a 10-second scene at 24 FPS, encode portrait 720p or 1080p MP4, mux the selected audio clip from time zero, and copy the result into Movies/MAFIX Animation Studio on Android 10+.

Encoding tries Android H.264 MediaCodec first and falls back to FFmpeg MPEG-4 Part 2 if the device does not expose a usable H.264 encoder. Actual codec availability and performance must be tested on the target phone.

Not included: landscape output, multi-track audio/offset mixing, export cancellation, or true phoneme lip sync. 720p is recommended for the first test on 4 GB RAM devices.
