import 'dart:io';

import 'package:flutter/services.dart';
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

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

  late Directory testDocuments;
  late PathProviderPlatform originalPathProvider;

  setUpAll(() async {
    originalPathProvider = PathProviderPlatform.instance;
    testDocuments =
        await Directory.systemTemp.createTemp('mafix_widget_test_');
    PathProviderPlatform.instance =
        FakePathProviderPlatform(testDocuments.path);

    // Simulate a fresh install: no token has been saved yet.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
      if (call.method == 'read') return null;
      return null;
    });
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
    PathProviderPlatform.instance = originalPathProvider;
    if (await testDocuments.exists()) {
      await testDocuments.delete(recursive: true);
    }
  });

  testWidgets('app asks for the private AI token on first launch',
      (tester) async {
    await tester.pumpWidget(const MafixAnimationApp());

    // Allow the secure-storage read and project-library load to complete.
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.text('MAFIX AI setup'), findsOneWidget);
    expect(find.text('Enter your private AI token'), findsOneWidget);
    expect(find.text('Cloudflare Worker token'), findsOneWidget);
    expect(find.text('Save token and continue'), findsOneWidget);
  });
}
