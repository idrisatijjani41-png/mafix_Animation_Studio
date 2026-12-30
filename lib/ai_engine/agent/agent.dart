import 'dart:convert';
import '../commands/catalog.dart';
import '../commands/command.dart';
import '../commands/runtime.dart';
import '../commands/validator.dart';
import 'provider.dart';

class AgentPlan {
  const AgentPlan(this.plan, this.validation);
  final StudioCommandPlan plan;
  final CommandValidation validation;
}

class AgentRunResult {
  const AgentRunResult({required this.success, required this.count, this.error});
  final bool success;
  final int count;
  final String? error;
}

class StudioAiAgent {
  StudioAiAgent({required this.provider, required this.runtime,
    this.validator = const StudioCommandValidator()});
  final StudioAiProvider provider;
  final StudioCommandRuntime runtime;
  final StudioCommandValidator validator;

  Future<AgentPlan> createPlan(String instruction) async {
    if (instruction.trim().isEmpty || instruction.length > 12000) {
      throw ArgumentError('Instruction length must be 1..12000');
    }
    final raw = await provider.createPlan(instruction: instruction,
      projectContext: runtime.safeProjectContext,
      commandCatalog: StudioCommandCatalog.toJson());
    final value = jsonDecode(raw);
    if (value is! Map) throw const FormatException('AI must return a JSON object');
    final plan = StudioCommandPlan.fromJson(Map<String, dynamic>.from(value));
    if (plan.projectId != runtime.activeProjectId) {
      throw StateError('Project ID mismatch');
    }
    return AgentPlan(plan, validator.validate(plan));
  }

  Future<AgentRunResult> execute(StudioCommandPlan plan,
      {required bool confirmed}) async {
    final validation = validator.validate(plan);
    if (!validation.isValid) {
      return AgentRunResult(success: false, count: 0,
        error: validation.errors.join('; '));
    }
    if (plan.projectId != runtime.activeProjectId) {
      return const AgentRunResult(success: false, count: 0, error: 'Project mismatch');
    }
    final destructive = plan.commands.any((c) =>
      StudioCommandCatalog.byAction[c.action]?.destructive ?? true);
    if ((destructive || plan.requiresConfirmation) && !confirmed) {
      return const AgentRunResult(success: false, count: 0,
        error: 'User confirmation required');
    }
    var count = 0;
    await runtime.beginTransaction(plan.summary);
    try {
      for (final command in plan.commands) {
        await runtime.execute(command);
        count++;
      }
      await runtime.commitTransaction();
      return AgentRunResult(success: true, count: count);
    } catch (error) {
      try {
        await runtime.rollbackTransaction();
      } catch (rollbackError) {
        return AgentRunResult(success: false, count: count,
          error: 'Execution failed: $error; rollback failed: $rollbackError');
      }
      return AgentRunResult(success: false, count: count,
        error: 'Execution rolled back: $error');
    }
  }
}
