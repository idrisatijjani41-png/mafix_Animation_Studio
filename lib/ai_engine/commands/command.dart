class StudioCommand {
  const StudioCommand({required this.action, this.targetId, this.params = const {}});
  final String action;
  final String? targetId;
  final Map<String, dynamic> params;

  factory StudioCommand.fromJson(Map<String, dynamic> json) {
    final action = json['action'];
    final target = json['targetId'];
    final params = json['params'] ?? const <String, dynamic>{};
    if (action is! String || action.trim().isEmpty) {
      throw const FormatException('action is required');
    }
    if (target != null && target is! String) {
      throw const FormatException('targetId must be a string');
    }
    if (params is! Map) throw const FormatException('params must be an object');
    return StudioCommand(action: action, targetId: target as String?,
      params: Map<String, dynamic>.from(params));
  }

  Map<String, dynamic> toJson() => {
    'action': action,
    if (targetId != null) 'targetId': targetId,
    'params': params,
  };
}

class StudioCommandPlan {
  const StudioCommandPlan({required this.projectId, required this.summary,
    required this.commands, this.requiresConfirmation = false,
    this.schemaVersion = '1.0'});
  final String projectId, summary, schemaVersion;
  final List<StudioCommand> commands;
  final bool requiresConfirmation;

  factory StudioCommandPlan.fromJson(Map<String, dynamic> json) {
    if (json['schemaVersion'] != '1.0') {
      throw const FormatException('Unsupported schema version');
    }
    if (json['projectId'] is! String || json['summary'] is! String ||
        json['commands'] is! List) {
      throw const FormatException('Invalid plan fields');
    }
    final raw = json['commands'] as List;
    if (raw.isEmpty || raw.length > 200 || raw.any((v) => v is! Map)) {
      throw const FormatException('commands must contain 1..200 objects');
    }
    return StudioCommandPlan(
      projectId: json['projectId'] as String,
      summary: json['summary'] as String,
      requiresConfirmation: json['requiresConfirmation'] as bool? ?? false,
      commands: raw.map((v) => StudioCommand.fromJson(
        Map<String, dynamic>.from(v as Map))).toList(growable: false));
  }

  Map<String, dynamic> toJson() => {
    'schemaVersion': schemaVersion, 'projectId': projectId,
    'summary': summary, 'requiresConfirmation': requiresConfirmation,
    'commands': commands.map((v) => v.toJson()).toList(),
  };
}
