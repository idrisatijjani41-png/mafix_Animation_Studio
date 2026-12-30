import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mafix_animation_studio/main.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class FakePathProviderPlatform extends PathProviderPlatform {
  FakePathProviderPlatform(this.documentsPath);

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;

  @override
  Future<String?> getTemporaryPath() async => documentsPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory testDocuments;
  late PathProviderPlatform originalPathProvider;

  setUpAll(() async {
    originalPathProvider = PathProviderPlatform.instance;
    testDocuments =
        await Directory.systemTemp.createTemp('mafix_widget_test_');
    PathProviderPlatform.instance =
        FakePathProviderPlatform(testDocuments.path);
  });

  tearDownAll(() async {
    PathProviderPlatform.instance = originalPathProvider;
    if (await testDocuments.exists()) {
      await testDocuments.delete(recursive: true);
    }
  });

  testWidgets('app starts and shows the main home screen', (tester) async {
    await tester.pumpWidget(const MafixAnimationApp());

    // Allow the asynchronous local project scan to finish without waiting
    // for every animation in the widget tree to become idle.
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('MAFIX Animation Studio'), findsOneWidget);
    expect(find.text('New project'), findsOneWidget);
  });
}
