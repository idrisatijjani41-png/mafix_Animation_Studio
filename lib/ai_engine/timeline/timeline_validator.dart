import '../extension/timeline_models.dart';

class TimelineValidationIssue {
  const TimelineValidationIssue({
    required this.code,
    required this.message,
    this.clipId,
    this.trackId,
    this.isError = true,
  });

  final String code;
  final String message;
  final String? clipId;
  final String? trackId;
  final bool isError;
}

class TimelineValidationResult {
  const TimelineValidationResult(this.issues);

  final List<TimelineValidationIssue> issues;
  bool get isValid => !issues.any((issue) => issue.isError);
  List<TimelineValidationIssue> get errors =>
      issues.where((issue) => issue.isError).toList(growable: false);
  List<TimelineValidationIssue> get warnings =>
      issues.where((issue) => !issue.isError).toList(growable: false);
}

/// Validates IDs, references, clip timing, speed, volume and optional duration.
class TimelineValidator {
  const TimelineValidator();

  TimelineValidationResult validate(
    TimelineDocument document, {
    int? maximumDurationMs,
  }) {
    final issues = <TimelineValidationIssue>[];
    final trackIds = <String>{};
    final clipIds = <String>{};

    for (final track in document.tracks) {
      if (track.id.trim().isEmpty) {
        issues.add(const TimelineValidationIssue(
          code: 'empty_track_id',
          message: 'A timeline track has an empty ID.',
        ));
      } else if (!trackIds.add(track.id)) {
        issues.add(TimelineValidationIssue(
          code: 'duplicate_track_id',
          message: 'Duplicate track ID: ${track.id}',
          trackId: track.id,
        ));
      }
      if (track.name.trim().isEmpty) {
        issues.add(TimelineValidationIssue(
          code: 'empty_track_name',
          message: 'Track ${track.id} has an empty name.',
          trackId: track.id,
          isError: false,
        ));
      }
    }

    for (final clip in document.clips) {
      if (clip.id.trim().isEmpty) {
        issues.add(TimelineValidationIssue(
          code: 'empty_clip_id',
          message: 'A timeline clip has an empty ID.',
          clipId: clip.id,
        ));
      } else if (!clipIds.add(clip.id)) {
        issues.add(TimelineValidationIssue(
          code: 'duplicate_clip_id',
          message: 'Duplicate clip ID: ${clip.id}',
          clipId: clip.id,
        ));
      }

      final track = document.tracks.where((item) => item.id == clip.trackId);
      if (track.isEmpty) {
        issues.add(TimelineValidationIssue(
          code: 'missing_track',
          message: 'Clip ${clip.id} references missing track ${clip.trackId}.',
          clipId: clip.id,
          trackId: clip.trackId,
        ));
      }

      if (clip.assetId.trim().isEmpty) {
        issues.add(TimelineValidationIssue(
          code: 'empty_asset_id',
          message: 'Clip ${clip.id} has no asset ID.',
          clipId: clip.id,
        ));
      }

      if (clip.startMs < 0 ||
          clip.sourceStartMs < 0 ||
          clip.durationMs <= 0) {
        issues.add(TimelineValidationIssue(
          code: 'invalid_clip_timing',
          message: 'Clip ${clip.id} has invalid start, source offset or duration.',
          clipId: clip.id,
        ));
      }

      final trackKind = track.isEmpty ? null : track.first.kind;
      final minSpeed = trackKind == TimelineTrackKind.audio ? .5 : .1;
      final maxSpeed = trackKind == TimelineTrackKind.audio ? 2.0 : 4.0;
      if (!clip.speed.isFinite || clip.speed < minSpeed || clip.speed > maxSpeed) {
        issues.add(TimelineValidationIssue(
          code: 'invalid_speed',
          message: 'Clip ${clip.id} speed must be between $minSpeed and $maxSpeed.',
          clipId: clip.id,
        ));
      }

      if (!clip.volume.isFinite || clip.volume < 0 || clip.volume > 1) {
        issues.add(TimelineValidationIssue(
          code: 'invalid_volume',
          message: 'Clip ${clip.id} volume must be finite and between 0 and 1.',
          clipId: clip.id,
        ));
      }

      if (maximumDurationMs != null &&
          (maximumDurationMs < 0 ||
              clip.startMs + clip.durationMs > maximumDurationMs)) {
        issues.add(TimelineValidationIssue(
          code: 'clip_exceeds_duration',
          message: 'Clip ${clip.id} extends beyond the allowed timeline duration.',
          clipId: clip.id,
        ));
      }
    }

    return TimelineValidationResult(
      List<TimelineValidationIssue>.unmodifiable(issues),
    );
  }
}
