import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mafix_animation_studio/ai_engine/extension/visual_effects.dart';
import 'package:mafix_animation_studio/services/chroma_key_processor.dart';

void main() {
  test('chroma key removes matching green pixels and preserves other colors', () async {
    final source = img.Image(width: 2, height: 1, numChannels: 4);
    source.setPixelRgba(0, 0, 0, 255, 0, 255);
    source.setPixelRgba(1, 0, 255, 0, 0, 255);
    final bytes = Uint8List.fromList(img.encodePng(source));

    final output = await ChromaKeyProcessor.processBytes(
      bytes,
      const ChromaKeyEffect(
        enabled: true,
        color: '#00FF00',
        similarity: .2,
        smoothness: .1,
      ),
    );
    final decoded = img.decodeImage(output)!;

    expect(decoded.getPixel(0, 0).a, 0);
    expect(decoded.getPixel(1, 0).a, 255);
  });
}
