import 'package:material_ui/material_ui.dart';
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
  List<StudioProject> _projects = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final projects = await _store.listProjects();
    if (!mounted) return;
    setState(() { _projects = projects; _loading = false; });
  }

  Future<void> _newProject() async {
    final controller = TextEditingController(text: 'My Cartoon Project');
    final name = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: const Text('Create project'),
      content: TextField(controller: controller, autofocus: true, decoration: const InputDecoration(labelText: 'Project name')),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Create'))],
    ));
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    final project = StudioProject(id: DateTime.now().microsecondsSinceEpoch.toString(), name: name);
    await _store.save(project);
    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => StudioEditorScreen(project: project)));
    _load();
  }

  Future<void> _open(StudioProject project) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => StudioEditorScreen(project: project)));
    _load();
  }

  Future<void> _delete(StudioProject project) async {
    await _store.delete(project.id);
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('MAFIX Animation Studio', style: TextStyle(fontWeight: FontWeight.bold)), actions: [IconButton(tooltip: 'About', onPressed: () => showAboutDialog(context: context, applicationName: 'MAFIX Animation Studio', applicationVersion: '0.1.0', children: const [Text('Offline-first 2D animation editor. Phase 1 foundation.')]), icon: const Icon(Icons.info_outline))]),
    floatingActionButton: FloatingActionButton.extended(onPressed: _newProject, icon: const Icon(Icons.add), label: const Text('New project')),
    body: _loading ? const Center(child: CircularProgressIndicator()) : _projects.isEmpty ? _empty() : ListView(padding: const EdgeInsets.all(16), children: [
      const Text('YOUR PROJECTS', style: TextStyle(letterSpacing: 1.4, color: Colors.white60, fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      ..._projects.map((project) => Card(margin: const EdgeInsets.only(bottom: 10), child: ListTile(leading: Container(width: 48, height: 48, decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.movie_creation_outlined)), title: Text(project.name, style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text('Edited ${project.updatedAt.toLocal().toString().substring(0, 16)}'), onTap: () => _open(project), trailing: PopupMenuButton<String>(onSelected: (value) { if (value == 'delete') _delete(project); }, itemBuilder: (_) => const [PopupMenuItem(value: 'delete', child: Text('Delete project'))])))),
    ]),
  );

  Widget _empty() => Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.movie_filter_outlined, size: 76, color: Theme.of(context).colorScheme.primary), const SizedBox(height: 18), const Text('Create your first animation', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), const SizedBox(height: 8), const Text('Start with a blank scene, add characters, backgrounds and props, then save your project.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white60)), const SizedBox(height: 20), FilledButton.icon(onPressed: _newProject, icon: const Icon(Icons.add), label: const Text('Create project'))])));
}
