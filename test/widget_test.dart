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

  testWidgets('app starts and requests the private AI token', (tester) async {
    await tester.pumpWidget(const MafixAnimationApp());

    // Let secure-storage and local-project loading settle without waiting
    // for animations in the widget tree to become idle.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.text('MAFIX AI setup'), findsOneWidget);
    expect(find.text('Enter your private AI token'), findsOneWidget);
    expect(find.text('Cloudflare Worker token'), findsOneWidget);
    expect(find.text('Save token and continue'), findsOneWidget);
  });
}
