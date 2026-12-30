import '../commands/command.dart';
import '../commands/catalog.dart';
import '../commands/validator.dart';

class CommandPreview {
  const CommandPreview({
    required this.summary,
    required this.commandCount,
    required this.requiresConfirmation,
    required this.hasDestructiveActions,
    required this.isValid,
    required this.validationErrors,
    required this.steps,
  });

  final String summary;
  final int commandCount;
  final bool requiresConfirmation;
  final bool hasDestructiveActions;
  final bool isValid;
  final List<String> validationErrors;
  final List<CommandPreviewStep> steps;

  factory CommandPreview.fromPlan(
    StudioCommandPlan plan, {
    StudioCommandValidator validator = const StudioCommandValidator(),
  }) {
    final validation = validator.validate(plan);
    final steps = plan.commands.map((command) {
      final spec = StudioCommandCatalog.byAction[command.action];
      return CommandPreviewStep(
        action: command.action,
        targetId: command.targetId,
        destructive: spec?.destructive ?? true,
        description: _describe(command),
      );
    }).toList(growable: false);
    return CommandPreview(
      summary: plan.summary,
      commandCount: plan.commands.length,
      requiresConfirmation: plan.requiresConfirmation ||
          steps.any((step) => step.destructive),
      hasDestructiveActions: steps.any((step) => step.destructive),
      isValid: validation.isValid,
      validationErrors: validation.errors,
      steps: steps,
    );
  }

  static String _describe(StudioCommand command) {
    final p = command.params;
    switch (command.action) {
      case 'object.move':
        return 'Move object to x=${p['x'] ?? 'unchanged'}, y=${p['y'] ?? 'unchanged'}.';
      case 'object.transform':
        return 'Change object position, size or rotation.';
      case 'object.set_visual':
        return 'Apply visual effects including opacity, blur, brightness, flip, rotation and shadow.';
      case 'object.remove':
        return 'Remove object ${command.targetId}.';
      case 'scene.delete':
        return 'Delete the active scene.';
      case 'audio.remove':
        return 'Remove audio clip ${command.targetId}.';
      case 'render.export':
        return 'Export video using the connected editor export service.';
      default:
        return command.action;
    }
  }
}

class CommandPreviewStep {
  const CommandPreviewStep({
    required this.action,
    required this.description,
    required this.destructive,
    this.targetId,
  });

  final String action;
  final String description;
  final bool destructive;
  final String? targetId;
}
