# Phase 5 — MP4 rendering

Included in source: capture canvas frames at 24 FPS and encode portrait 720p or 1080p MP4. The editor exports the project's scenes in sequence using the existing per-scene 10-second capture flow.

Audio export supports multiple tracks and applies each clip's source in-point, timeline offset, duration and volume before mixing. The frame capture uses the same stage widget as preview, so integrated opacity, blur, brightness, flip and rotation effects are included in the exported frames.

Encoding tries Android H.264 MediaCodec first and falls back to FFmpeg MPEG-4 Part 2 if the device does not expose a usable H.264 encoder. Actual codec availability and performance must be tested on the target phone. Gallery copy requires Android 10+; 720p is recommended for the first test on a 4 GB RAM device.

Not included: landscape output, export cancellation, per-clip audio speed changes, or true phoneme-level lip sync. Chroma-key and rim-light effect metadata are not currently rendered.
