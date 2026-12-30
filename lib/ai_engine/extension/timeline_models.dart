enum TimelineTrackKind { video, audio, effect }
class TimelineTrack {
  const TimelineTrack({required this.id, required this.name, required this.kind,
    this.muted = false, this.locked = false});
  final String id, name;
  final TimelineTrackKind kind;
  final bool muted, locked;
  Map<String, dynamic> toJson() => {'id': id, 'name': name,
    'kind': kind.name, 'muted': muted, 'locked': locked};
  factory TimelineTrack.fromJson(Map<String, dynamic> j) => TimelineTrack(
    id: j['id'] as String, name: j['name'] as String,
    kind: TimelineTrackKind.values.firstWhere((v) => v.name == j['kind'],
      orElse: () => TimelineTrackKind.video),
    muted: j['muted'] as bool? ?? false, locked: j['locked'] as bool? ?? false);
}
class TimelineClip {
  const TimelineClip({required this.id, required this.trackId, required this.assetId,
    required this.startMs, required this.durationMs, this.sourceStartMs = 0,
    this.speed = 1, this.volume = 1});
  final String id, trackId, assetId;
  final int startMs, durationMs, sourceStartMs;
  final double speed, volume;
  int get endMs => startMs + durationMs;
  Map<String, dynamic> toJson() => {'id': id, 'trackId': trackId,
    'assetId': assetId, 'startMs': startMs, 'durationMs': durationMs,
    'sourceStartMs': sourceStartMs, 'speed': speed, 'volume': volume};
  factory TimelineClip.fromJson(Map<String, dynamic> j) => TimelineClip(
    id: j['id'] as String, trackId: j['trackId'] as String,
    assetId: j['assetId'] as String, startMs: (j['startMs'] as num).toInt(),
    durationMs: (j['durationMs'] as num).toInt(),
    sourceStartMs: (j['sourceStartMs'] as num?)?.toInt() ?? 0,
    speed: (j['speed'] as num?)?.toDouble() ?? 1,
    volume: (j['volume'] as num?)?.toDouble() ?? 1);
}
class TimelineDocument {
  TimelineDocument({List<TimelineTrack>? tracks, List<TimelineClip>? clips})
    : tracks = List.unmodifiable(tracks ?? const []),
      clips = List.unmodifiable(clips ?? const []);
  final List<TimelineTrack> tracks;
  final List<TimelineClip> clips;
  int get durationMs => clips.fold(0, (m, c) => c.endMs > m ? c.endMs : m);
  Map<String, dynamic> toJson() => {'tracks': tracks.map((v) => v.toJson()).toList(),
    'clips': clips.map((v) => v.toJson()).toList()};
  factory TimelineDocument.fromJson(Map<String, dynamic> j) => TimelineDocument(
    tracks: (j['tracks'] as List? ?? const []).whereType<Map>()
      .map((v) => TimelineTrack.fromJson(Map<String, dynamic>.from(v))).toList(),
    clips: (j['clips'] as List? ?? const []).whereType<Map>()
      .map((v) => TimelineClip.fromJson(Map<String, dynamic>.from(v))).toList());
}
