import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../agent/agent.dart';
import '../agent/http_studio_ai_provider.dart';
import '../agent/mafix_ai_config.dart';
import '../agent/mafix_token_store.dart';
import '../commands/command.dart';
import 'project_command_runtime.dart';

/// Opens the AI command assistant for the currently open Studio project.
///
/// The AI can only propose commands from StudioCommandCatalog. Nothing is
/// executed until the user presses Apply after reviewing the plan.
class StudioAiAssistantSheet extends StatefulWidget {
  const StudioAiAssistantSheet({
    super.key,
    required this.runtime,
    required this.beforeApply,
    required this.afterApply,
  });

  final ProjectCommandRuntime runtime;
  final VoidCallback beforeApply;
  final VoidCallback afterApply;

  static Future<void> show(
    BuildContext context, {
    required ProjectCommandRuntime runtime,
    required VoidCallback beforeApply,
    required VoidCallback afterApply,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFF171C24),
      builder: (_) => StudioAiAssistantSheet(
        runtime: runtime,
        beforeApply: beforeApply,
        afterApply: afterApply,
      ),
    );
  }

  @override
  State<StudioAiAssistantSheet> createState() =>
      _StudioAiAssistantSheetState();
}

class _StudioAiAssistantSheetState extends State<StudioAiAssistantSheet> {
  final _instruction = TextEditingController();
  AgentPlan? _draft;
  bool _busy = false;
  String? _error;
  String? _success;

  @override
  void dispose() {
    _instruction.dispose();
    super.dispose();
  }

  Future<void> _createPlan() async {
    if (!MafxAiConfig.isConfigured) {
      setState(() => _error = 'Cloudflare Worker URL bai da inganta ba.');
      return;
    }
    if (_instruction.text.trim().isEmpty) {
      setState(() => _error = 'Rubuta umarnin da kake so AI ya yi.');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _success = null;
      _draft = null;
    });

    HttpStudioAiProvider? provider;
    try {
      final token = await MafxTokenStore.read();
      if (token == null) {
        throw StateError(
          'Ba a samu token ba. Koma Home ka saka Worker token.',
        );
      }

      provider = HttpStudioAiProvider(
        endpoint: Uri.parse(MafxAiConfig.endpoint),
        bearerToken: token,
      );
      final agent = StudioAiAgent(
        provider: provider,
        runtime: widget.runtime,
      );
      final draft = await agent.createPlan(_instruction.text.trim());
      if (!mounted) return;
      setState(() {
        _draft = draft;
        if (!draft.validation.isValid) {
          _error = draft.validation.errors.join('\n');
        }
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'AI bai iya tsara umarnin ba: $error');
      }
    } finally {
      provider?.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyPlan() async {
    final draft = _draft;
    if (draft == null || !draft.validation.isValid || _busy) return;

    setState(() {
      _busy = true;
      _error = null;
      _success = null;
    });

    HttpStudioAiProvider? provider;
    try {
      final token = await MafxTokenStore.read();
      if (token == null) {
        throw StateError(
          'Ba a samu token ba. Koma Home ka saka Worker token.',
        );
      }

      provider = HttpStudioAiProvider(
        endpoint: Uri.parse(MafxAiConfig.endpoint),
        bearerToken: token,
      );
      widget.beforeApply();
      final agent = StudioAiAgent(
        provider: provider,
        runtime: widget.runtime,
      );
      final result = await agent.execute(draft.plan, confirmed: true);

      if (!mounted) return;
      if (result.success) {
        widget.afterApply();
        setState(() => _success =
            'An aiwatar da umarni ${result.count} kuma an adana canje-canjen.');
        await Future<void>.delayed(const Duration(milliseconds: 700));
        if (mounted) Navigator.of(context).pop();
      } else {
        setState(
          () => _error = result.error ?? 'Ba a iya aiwatar da umarnin ba.',
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Aiwatarwa ta gaza: $error');
    } finally {
      provider?.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final keyboard = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, keyboard + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.auto_awesome, color: Colors.tealAccent),
                const SizedBox(width: 9),
                const Expanded(
                  child: Text(
                    'MAFIX AI Agent',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: _busy ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const Text(
              'Rubuta abin da kake son gyarawa. AI zai nuna shirin kafin ya canza project.',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _instruction,
              minLines: 2,
              maxLines: 5,
              maxLength: 12000,
              enabled: !_busy,
              decoration: const InputDecoration(
                hintText:
                    'Misali: Ka matsar da character na farko zuwa dama, sannan ka sa expression Happy.',
                border: OutlineInputBorder(),
              ),
            ),
            FilledButton.icon(
              onPressed: _busy ? null : _createPlan,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.psychology_alt),
              label: const Text('Create AI plan'),
            ),
            if (draft != null) ...[
              const SizedBox(height: 14),
              Text(
                draft.plan.summary,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                '${draft.plan.commands.length} command(s)',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              for (var i = 0; i < draft.plan.commands.length; i++)
                _commandTile(i + 1, draft.plan.commands[i]),
              if (draft.validation.isValid)
                FilledButton.icon(
                  onPressed: _busy ? null : _applyPlan,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Apply changes to project'),
                ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent),
              ),
            ],
            if (_success != null) ...[
              const SizedBox(height: 10),
              Text(
                _success!,
                style: const TextStyle(color: Colors.greenAccent),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _commandTile(int number, StudioCommand command) {
    final details = <String, dynamic>{
      if (command.targetId != null) 'targetId': command.targetId,
      ...command.params,
    };
    return Card(
      color: const Color(0xFF252D38),
      child: ListTile(
        dense: true,
        leading: CircleAvatar(radius: 13, child: Text('$number')),
        title: Text(
          command.action,
          style: const TextStyle(fontSize: 12),
        ),
        subtitle: Text(
          const JsonEncoder.withIndent('  ').convert(details),
          style: const TextStyle(fontSize: 10, color: Colors.white70),
        ),
      ),
    );
  }
}
