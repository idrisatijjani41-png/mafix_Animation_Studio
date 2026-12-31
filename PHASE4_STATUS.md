# Phase 4 — Audio studio

Included: import supported audio files into app-private storage, select/play/pause/seek/remove clips, persist metadata, adjust timeline offsets, source in-point trim, duration trim, split-at-playhead, per-clip volume and 0.5×–2× playback speed.

When an imported video has an audio stream, the app extracts it to an app-private M4A file and adds it as a separate editable audio clip. Video trim/split operations keep the linked audio source in-point and timeline timing aligned; the audio clip can still be moved or edited independently.

MP4 export mixes audio clips with source trim, timeline delay, duration, volume and speed. Mouth movement is a simple playback-driven flap, not phoneme-level lip sync. Waveform editing and advanced audio restoration are not included.
