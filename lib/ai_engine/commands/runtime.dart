import 'command.dart';

/// A future adapter will connect this contract to the existing editor.
abstract class StudioCommandRuntime {
  String get activeProjectId;
  Map<String, dynamic> get safeProjectContext;
  Future<void> beginTransaction(String label);
  Future<void> execute(StudioCommand command);
  Future<void> commitTransaction();
  Future<void> rollbackTransaction();
}
