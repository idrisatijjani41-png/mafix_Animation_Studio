import 'catalog.dart';
import 'command.dart';

class CommandValidation {
  const CommandValidation(this.errors);
  final List<String> errors;
  bool get isValid => errors.isEmpty;
}

class StudioCommandValidator {
  const StudioCommandValidator();
  CommandValidation validate(StudioCommandPlan plan) {
    final errors = <String>[];
    if (plan.projectId.trim().isEmpty) errors.add('projectId is empty');
    if (plan.commands.isEmpty || plan.commands.length > 200) {
      errors.add('command count must be 1..200');
    }
    for (var i = 0; i < plan.commands.length; i++) {
      final c = plan.commands[i];
      final spec = StudioCommandCatalog.byAction[c.action];
      if (spec == null) { errors.add('$i: unknown action'); continue; }
      if (spec.target && (c.targetId == null || c.targetId!.isEmpty)) {
        errors.add('$i: targetId required');
      }
      if (c.params.length > 32) errors.add('$i: too many params');
      if ((c.action == 'audio.add' || c.action == 'audio.update') &&
          !c.params.containsKey('durationMs')) {
        errors.add('$i: durationMs is required for audio edits');
      }
      if (c.action == 'audio.split' && !c.params.containsKey('splitAtMs')) {
        errors.add('$i: splitAtMs is required');
      }
      for (final entry in c.params.entries) {
        if (entry.key.length > 64) errors.add('$i: parameter name too long');
        if (entry.value is String && (entry.value as String).length > 4096) {
          errors.add('$i: string too long');
        }
        if (entry.value is num && !(entry.value as num).isFinite) {
          errors.add('$i: invalid number');
        }
      }
      _ranges(c, i, errors);
    }
    return CommandValidation(List.unmodifiable(errors));
  }

  void _ranges(StudioCommand c, int i, List<String> errors) {
    void check(String key, double min, double max) {
      final v = c.params[key];
      if (v == null) return;
      if (v is! num || !v.isFinite || v < min || v > max) {
        errors.add('$i: $key outside allowed range');
      }
    }
    switch (c.action) {
      case 'object.move':
        check('x', 0, 1); check('y', 0, 1); break;
      case 'object.set_visual':
        check('opacity', 0, 1); check('blur', 0, 100);
        check('brightness', 0, 2); check('rotation', -3600, 3600);
        check('speed', .1, 4); break;
      case 'audio.add':
      case 'audio.update':
        check('startMs', 0, 86400000); check('sourceStartMs', 0, 86400000);
        check('durationMs', 1, 86400000); check('volume', 0, 1); break;
      case 'audio.split':
        check('splitAtMs', 1, 86400000); break;
      case 'timeline.seek':
        check('timeMs', 0, 3600000); break;
      case 'render.export':
        check('width', 480, 1080); check('fps', 12, 60); break;
      default: break;
    }
  }
}
