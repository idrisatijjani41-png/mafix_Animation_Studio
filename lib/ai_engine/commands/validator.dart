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
      case 'scene.set_transition':
        check('fadeInMs', 0, 120000); check('fadeOutMs', 0, 120000);
        break;
      case 'object.add':
        check('textFontSize', 8, 96); check('startMs', 0, 3600000);
        check('durationMs', 1, 3600000);
        final renderTier = c.params['renderTier'];
        if (renderTier != null && !const {'Lite', 'Studio', 'Max'}.contains(renderTier)) {
          errors.add('$i: renderTier must be Lite, Studio or Max');
        }
        break;
      case 'object.set_quality':
        final tier = c.params['tier'];
        if (tier != null && !const {'Lite', 'Studio', 'Max'}.contains(tier)) {
          errors.add('$i: tier must be Lite, Studio or Max');
        }
        break;
      case 'object.set_state':
        for (final key in ['visible', 'locked']) {
          final value = c.params[key];
          if (value != null && value is! bool) errors.add('$i: $key must be boolean');
        }
        break;
      case 'object.set_video_clip':
        check('startMs', 0, 3600000);
        check('sourceStartMs', 0, 86400000);
        check('durationMs', 1, 3600000);
        break;
      case 'object.set_text':
        check('textFontSize', 8, 96); check('startMs', 0, 3600000);
        check('durationMs', 1, 3600000);
        final align = c.params['textAlign'];
        if (align != null && !const {'left', 'center', 'right'}.contains(align)) {
          errors.add('$i: textAlign must be left, center or right');
        }
        break;
      case 'object.set_visual':
        check('opacity', 0, 1); check('blur', 0, 100);
        check('brightness', 0, 2); check('saturation', 0, 2);
        check('contrast', 0, 2); check('temperature', -1, 1);
        check('tint', -1, 1); check('scaleX', .1, 4); check('scaleY', .1, 4);
        check('cropWidth', .2, 1); check('cropHeight', .2, 1);
        check('shadowOpacity', 0, 1);
        check('shadowBlur', 0, 100); check('shadowOffsetX', -100, 100);
        check('shadowOffsetY', -100, 100);
        check('chromaKeySimilarity', 0, 1);
        check('chromaKeySmoothness', .001, 1); check('chromaKeySpill', 0, 1);
        check('rotation', -3600, 3600);
        check('speed', .1, 4);
        final mask = c.params['maskType'];
        if (mask != null && !const {'none', 'circle', 'rounded'}.contains(mask)) {
          errors.add('$i: maskType must be none, circle or rounded');
        }
        break;
      case 'audio.add':
      case 'audio.update':
        check('startMs', 0, 86400000); check('sourceStartMs', 0, 86400000);
        check('durationMs', 1, 86400000); check('volume', 0, 1);
        check('speed', .5, 2); break;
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
