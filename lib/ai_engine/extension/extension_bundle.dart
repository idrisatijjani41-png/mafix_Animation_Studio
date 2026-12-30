import 'dart:convert';
import 'selection_state.dart';
import 'timeline_models.dart';
import 'visual_effects.dart';

class StudioExtensionBundle {
  StudioExtensionBundle({Map<String, VisualEffects>? effects,
    Map<String, SelectionState>? selections, this.timeline})
    : effects = Map.unmodifiable(effects ?? const {}),
      selections = Map.unmodifiable(selections ?? const {});
  final Map<String, VisualEffects> effects;
  final Map<String, SelectionState> selections;
  final TimelineDocument? timeline;
  Map<String, dynamic> toJson() => {'schemaVersion': 1,
    'effects': effects.map((k, v) => MapEntry(k, v.toJson())),
    'selections': selections.map((k, v) => MapEntry(k, v.toJson())),
    if (timeline != null) 'timeline': timeline!.toJson()};
  String encode() => jsonEncode(toJson());
  factory StudioExtensionBundle.decode(String source) {
    final raw = jsonDecode(source);
    if (raw is! Map || raw['schemaVersion'] != 1) {
      throw const FormatException('Invalid extension bundle/version');
    }
    final effects = <String, VisualEffects>{};
    if (raw['effects'] is Map) {
      for (final e in (raw['effects'] as Map).entries) {
        if (e.key is String && e.value is Map) {
          effects[e.key as String] = VisualEffects.fromJson(
            Map<String, dynamic>.from(e.value as Map));
        }
      }
    }
    final selections = <String, SelectionState>{};
    if (raw['selections'] is Map) {
      for (final e in (raw['selections'] as Map).entries) {
        if (e.key is String && e.value is Map) {
          selections[e.key as String] = SelectionState.fromJson(
            Map<String, dynamic>.from(e.value as Map));
        }
      }
    }
    final timeline = raw['timeline'] is Map
      ? TimelineDocument.fromJson(Map<String, dynamic>.from(raw['timeline'] as Map))
      : null;
    return StudioExtensionBundle(effects: effects, selections: selections, timeline: timeline);
  }
}
