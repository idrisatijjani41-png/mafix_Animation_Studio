abstract class StudioAiProvider {
  Future<String> createPlan({
    required String instruction,
    required Map<String, dynamic> projectContext,
    required List<Map<String, dynamic>> commandCatalog,
  });
}
