import 'package:material_ui/material_ui.dart';

import '../ai_engine/agent/mafix_token_store.dart';
import '../models/studio_project.dart';
import '../services/project_store.dart';
import 'studio_editor_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _store = ProjectStore();
  final _tokenController = TextEditingController();

  List<StudioProject> _projects = [];
  bool _loading = true;
  bool _tokenLoading = true;
  bool _savingToken = false;
  bool _editingToken = false;
  bool _hideToken = true;
  String? _workerToken;
  String? _tokenError;

  @override
  void initState() {
    super.initState();
    _load();
    _loadToken();
  }

  @override
  void dispose() {
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _loadToken() async {
    try {
      final token = await MafxTokenStore.read();
      if (!mounted) return;
      setState(() {
        _workerToken = token;
        _tokenLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _tokenError = 'Ba a iya karanta token daga secure storage ba: $error';
        _tokenLoading = false;
      });
    }
  }

  Future<void> _saveToken() async {
    final token = _tokenController.text.trim();
    if (token.isEmpty) {
      setState(() => _tokenError = 'Saka Worker token kafin ka ci gaba.');
      return;
    }

    setState(() {
      _savingToken = true;
      _tokenError = null;
    });

    try {
      await MafxTokenStore.write(token);
      if (!mounted) return;
      setState(() {
        _workerToken = token;
        _editingToken = false;
        _savingToken = false;
        _tokenController.clear();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _tokenError = 'An kasa adana token: $error';
        _savingToken = false;
      });
    }
  }

  void _changeToken() {
    _tokenController.clear();
    setState(() {
      _editingToken = true;
      _tokenError = null;
    });
  }

  void _cancelTokenChange() {
    setState(() {
      _editingToken = false;
      _tokenError = null;
      _tokenController.clear();
    });
  }

  Future<void> _load() async {
    final projects = await _store.listProjects();
    if (!mounted) return;
    setState(() {
      _projects = projects;
      _loading = false;
    });
  }

  Future<void> _newProject() async {
    final controller = TextEditingController(text: 'My Cartoon Project');
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create project'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Project name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    final project = StudioProject(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
    );
    await _store.save(project);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StudioEditorScreen(project: project),
      ),
    );
    _load();
  }

  Future<void> _open(StudioProject project) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StudioEditorScreen(project: project),
      ),
    );
    _load();
  }

  Future<void> _delete(StudioProject project) async {
    await _store.delete(project.id);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_tokenLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_workerToken == null || _editingToken) {
      return _tokenEntryScreen();
    }

    return _homeScreen();
  }

  Widget _tokenEntryScreen() {
    final hasSavedToken = _workerToken != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('MAFIX AI setup'),
        automaticallyImplyLeading: false,
        actions: [
          if (hasSavedToken)
            TextButton(
              onPressed: _savingToken ? null : _cancelTokenChange,
              child: const Text('Cancel'),
            ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(
                      Icons.lock_outline,
                      size: 52,
                      color: Colors.tealAccent,
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Enter your private AI token',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Saka APP_TOKEN na Cloudflare Worker. Za a adana shi a sirri a wayarka; ba za a saka shi cikin Flutter source code ko APK ba.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      controller: _tokenController,
                      obscureText: _hideToken,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: 'Cloudflare Worker token',
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip: _hideToken ? 'Show token' : 'Hide token',
                          onPressed: () =>
                              setState(() => _hideToken = !_hideToken),
                          icon: Icon(
                            _hideToken
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _savingToken ? null : _saveToken,
                      icon: _savingToken
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.lock_open),
                      label: Text(
                        _savingToken ? 'Saving...' : 'Save token and continue',
                      ),
                    ),
                    if (_tokenError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _tokenError!,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ],
                    const SizedBox(height: 8),
                    const Text(
                      'Idan token bai dace ba, AI zai nuna Unauthorized idan ka fara amfani da shi.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: Colors.white54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _homeScreen() => Scaffold(
        appBar: AppBar(
          title: const Text(
            'MAFIX Animation Studio',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              tooltip: 'Change AI token',
              onPressed: _changeToken,
              icon: const Icon(Icons.vpn_key_outlined),
            ),
            IconButton(
              tooltip: 'About',
              onPressed: () => showAboutDialog(
                context: context,
                applicationName: 'MAFIX Animation Studio',
                applicationVersion: '0.1.0',
                children: const [
                  Text('Offline-first animation and video editor with timeline, effects, audio and optional MAFIX AI Agent.'),
                ],
              ),
              icon: const Icon(Icons.info_outline),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _newProject,
          icon: const Icon(Icons.add),
          label: const Text('New project'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _projects.isEmpty
                ? _empty()
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      const Text(
                        'YOUR PROJECTS',
                        style: TextStyle(
                          letterSpacing: 1.4,
                          color: Colors.white60,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ..._projects.map(
                        (project) => Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            leading: Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: Theme.of(context)
                                    .colorScheme
                                    .primaryContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.movie_creation_outlined,
                              ),
                            ),
                            title: Text(
                              project.name,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            subtitle: Text(
                              'Edited ${project.updatedAt.toLocal().toString().substring(0, 16)}',
                            ),
                            onTap: () => _open(project),
                            trailing: PopupMenuButton<String>(
                              onSelected: (value) {
                                if (value == 'delete') _delete(project);
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete project'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
      );

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.movie_filter_outlined,
                size: 76,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(height: 18),
              const Text(
                'Create your first animation',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Start with a blank scene, add characters, backgrounds and props, then save your project.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white60),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _newProject,
                icon: const Icon(Icons.add),
                label: const Text('Create project'),
              ),
            ],
          ),
        ),
      );
}
