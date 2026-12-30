import '../extension/extension_bundle.dart';
import '../extension/timeline_models.dart';
import '../integration/extension_store.dart';
import 'timeline_editing_engine.dart';
import 'timeline_validator.dart';

/// Loads, validates and persists timeline data in the Phase 2 sidecar store.
/// The legacy .mafix project JSON is not modified.
class TimelineExtensionService {
  TimelineExtensionService({
    StudioExtensionStore? store,
    TimelineEditingEngine engine = const TimelineEditingEngine(),
    TimelineValidator validator = const TimelineValidator(),
  })  : _store = store ?? StudioExtensionStore(),
        _engine = engine,
        _validator = validator;

  final StudioExtensionStore _store;
  final TimelineEditingEngine _engine;
  final TimelineValidator _validator;

  Future<TimelineDocument> load(String projectId) async {
    final bundle = await _store.load(projectId);
    return bundle?.timeline ?? TimelineDocument();
  }

  Future<TimelineValidationResult> validate(
    TimelineDocument timeline, {
    int? maximumDurationMs,
  }) async {
    return _validator.validate(
      timeline,
      maximumDurationMs: maximumDurationMs,
    );
  }

  Future<void> save(
    String projectId,
    TimelineDocument timeline, {
    int? maximumDurationMs,
  }) async {
    final result = _validator.validate(
      timeline,
      maximumDurationMs: maximumDurationMs,
    );
    if (!result.isValid) {
      throw StateError(
        'Timeline validation failed: ${result.errors.map((e) => e.code).join(', ')}',
      );
    }

    final previous = await _store.load(projectId);
    await _store.save(
      projectId,
      StudioExtensionBundle(
        effects: previous?.effects,
        selections: previous?.selections,
        timeline: timeline,
      ),
    );
  }

  TimelineDocument moveClip(
    TimelineDocument timeline, {
    required String clipId,
    required int newStartMs,
  }) =>
      _engine.moveClip(
        timeline,
        clipId: clipId,
        newStartMs: newStartMs,
      );

  TimelineDocument trimClip(
    TimelineDocument timeline, {
    required String clipId,
    int? startMs,
    int? durationMs,
    int? sourceStartMs,
  }) =>
      _engine.trimClip(
        timeline,
        clipId: clipId,
        startMs: startMs,
        durationMs: durationMs,
        sourceStartMs: sourceStartMs,
      );

  TimelineDocument splitClip(
    TimelineDocument timeline, {
    required String clipId,
    required int splitAtMs,
    required String rightClipId,
  }) =>
      _engine.splitClip(
        timeline,
        clipId: clipId,
        splitAtMs: splitAtMs,
        rightClipId: rightClipId,
      );

  TimelineDocument setAudioVolume(
    TimelineDocument timeline, {
    required String clipId,
    required double volume,
  }) =>
      _engine.setAudioVolume(
        timeline,
        clipId: clipId,
        volume: volume,
      );
}
