import '../../models/studio_project.dart';
import '../extension/timeline_models.dart';

/// Editing operations for Phase 2 TimelineDocument.
/// TimelineDocument is immutable, so clip operations return a new document.
class TimelineEditingEngine {
  const TimelineEditingEngine();

  TimelineDocument moveClip(
    TimelineDocument document, {
    required String clipId,
    required int newStartMs,
  }) {
    if (newStartMs < 0) {
      throw ArgumentError.value(newStartMs, 'newStartMs');
    }
    final clip = _requireClip(document, clipId);
    _requireUnlockedTrack(document, clip.trackId);
    return _replaceClip(document, clip.copyWith(startMs: newStartMs));
  }

  /// Changes the clip's timeline start and/or duration and/or source in-point.
  /// A duration is measured in timeline milliseconds, not source milliseconds.
  TimelineDocument trimClip(
    TimelineDocument document, {
    required String clipId,
    int? startMs,
    int? durationMs,
    int? sourceStartMs,
  }) {
    final clip = _requireClip(document, clipId);
    _requireUnlockedTrack(document, clip.trackId);
    final nextStart = startMs ?? clip.startMs;
    final nextDuration = durationMs ?? clip.durationMs;
    final nextSource = sourceStartMs ?? clip.sourceStartMs;
    if (nextStart < 0 || nextSource < 0 || nextDuration <= 0) {
      throw ArgumentError(
        'Trim requires startMs >= 0, sourceStartMs >= 0 and durationMs > 0.',
      );
    }
    return _replaceClip(
      document,
      clip.copyWith(
        startMs: nextStart,
        durationMs: nextDuration,
        sourceStartMs: nextSource,
      ),
    );
  }

  /// Splits a clip at an absolute timeline position.
  /// [rightClipId] must be non-empty and unique in the document.
  TimelineDocument splitClip(
    TimelineDocument document, {
    required String clipId,
    required int splitAtMs,
    required String rightClipId,
  }) {
    final clip = _requireClip(document, clipId);
    _requireUnlockedTrack(document, clip.trackId);
    if (rightClipId.trim().isEmpty ||
        document.clips.any((item) => item.id == rightClipId)) {
      throw ArgumentError('rightClipId must be non-empty and unique.');
    }

    final leftDuration = splitAtMs - clip.startMs;
    final rightDuration = clip.endMs - splitAtMs;
    if (leftDuration <= 0 || rightDuration <= 0) {
      throw ArgumentError('Split point must be strictly inside the clip.');
    }

    final sourceAdvance = (leftDuration * clip.speed).round();
    final left = clip.copyWith(durationMs: leftDuration);
    final right = clip.copyWith(
      id: rightClipId,
      startMs: splitAtMs,
      sourceStartMs: clip.sourceStartMs + sourceAdvance,
      durationMs: rightDuration,
    );

    final clips = <TimelineClip>[
      for (final item in document.clips)
        if (item.id == clipId) left else item,
      right,
    ];
    return TimelineDocument(tracks: document.tracks, clips: clips);
  }

  TimelineDocument setAudioSpeed(
    TimelineDocument document, {
    required String clipId,
    required double speed,
  }) {
    if (!speed.isFinite || speed < .5 || speed > 2) {
      throw ArgumentError('Audio speed must be between 0.5 and 2.0.');
    }
    final clip = _requireClip(document, clipId);
    final track = _requireTrack(document, clip.trackId);
    _requireUnlockedTrack(document, clip.trackId);
    if (track.kind != TimelineTrackKind.audio) {
      throw StateError('Speed can only be changed on an audio track.');
    }
    return _replaceClip(document, clip.copyWith(speed: speed));
  }

  TimelineDocument setAudioVolume(
    TimelineDocument document, {
    required String clipId,
    required double volume,
  }) {
    if (!volume.isFinite || volume < 0 || volume > 1) {
      throw ArgumentError('Audio volume must be finite and between 0 and 1.');
    }
    final clip = _requireClip(document, clipId);
    final track = _requireTrack(document, clip.trackId);
    _requireUnlockedTrack(document, clip.trackId);
    if (track.kind != TimelineTrackKind.audio) {
      throw StateError('Volume can only be changed on an audio track.');
    }
    return _replaceClip(document, clip.copyWith(volume: volume));
  }

  /// Adds/replaces a keyframe using the existing StudioItem API.
  StudioItem addKeyframe(
    StudioItem item, {
    required int timeMs,
    double? x,
    double? y,
    double? scale,
    double? rotation,
    String? motion,
    String? expression,
  }) {
    if (timeMs < 0) throw ArgumentError.value(timeMs, 'timeMs');
    item.putKeyframe(
      StudioKeyframe(
        timeMs: timeMs,
        x: x ?? item.x,
        y: y ?? item.y,
        scale: scale ?? item.scale,
        rotation: rotation ?? item.rotation,
        motion: motion ?? item.motion,
        expression: expression ?? item.expression,
      ),
    );
    return item;
  }

  TimelineClip _requireClip(TimelineDocument document, String id) {
    return document.clips.firstWhere(
      (clip) => clip.id == id,
      orElse: () => throw StateError('Timeline clip not found: $id'),
    );
  }

  TimelineTrack _requireTrack(TimelineDocument document, String id) {
    return document.tracks.firstWhere(
      (track) => track.id == id,
      orElse: () => throw StateError('Timeline track not found: $id'),
    );
  }

  void _requireUnlockedTrack(TimelineDocument document, String trackId) {
    if (_requireTrack(document, trackId).locked) {
      throw StateError('Timeline track is locked: $trackId');
    }
  }

  TimelineDocument _replaceClip(
    TimelineDocument document,
    TimelineClip replacement,
  ) {
    return TimelineDocument(
      tracks: document.tracks,
      clips: document.clips
          .map((clip) => clip.id == replacement.id ? replacement : clip)
          .toList(growable: false),
    );
  }
}

extension on TimelineClip {
  TimelineClip copyWith({
    String? id,
    String? trackId,
    String? assetId,
    int? startMs,
    int? durationMs,
    int? sourceStartMs,
    double? speed,
    double? volume,
  }) {
    return TimelineClip(
      id: id ?? this.id,
      trackId: trackId ?? this.trackId,
      assetId: assetId ?? this.assetId,
      startMs: startMs ?? this.startMs,
      durationMs: durationMs ?? this.durationMs,
      sourceStartMs: sourceStartMs ?? this.sourceStartMs,
      speed: speed ?? this.speed,
      volume: volume ?? this.volume,
    );
  }
}
