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

  testWidgets('app starts and shows MAFIX Animation Studio', (tester) async {
    await tester.pumpWidget(const MafixAnimationApp());

    // Do not use pumpAndSettle: the home screen's progress indicator can
    // keep scheduling frames while the asynchronous project scan is running.
    // Pump a bounded number of frames until the empty state is displayed.
    for (var attempt = 0;
        attempt < 30 &&
            find.text('Create your first animation').evaluate().isEmpty;
        attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('MAFIX Animation Studio'), findsOneWidget);
    expect(find.text('Create your first animation'), findsOneWidget);
  });
}
