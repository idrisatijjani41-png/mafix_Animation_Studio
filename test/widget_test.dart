import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mafix_animation_studio/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory testDocuments;

  setUpAll(() async {
    testDocuments = await Directory.systemTemp.createTemp('mafix_widget_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (call) async {
      if (call.method == 'getApplicationDocumentsPath' ||
          call.method == 'getTemporaryPath') {
        return testDocuments.path;
      }
      return null;
    });
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    if (await testDocuments.exists()) {
      await testDocuments.delete(recursive: true);
    }
  });

  testWidgets('app starts and shows MAFIX Animation Studio', (tester) async {
    await tester.pumpWidget(const MafixAnimationApp());
    await tester.pumpAndSettle();
    expect(find.text('MAFIX Animation Studio'), findsOneWidget);
    expect(find.text('Create your first animation'), findsOneWidget);
  });
}
