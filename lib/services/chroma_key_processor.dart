import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../ai_engine/extension/visual_effects.dart';

/// Removes pixels close to the selected key color from an imported image.
/// The returned PNG keeps a real alpha channel and can be used by preview/export.
class ChromaKeyProcessor {
  const ChromaKeyProcessor._();

  static Future<Uint8List> processBytes(Uint8List bytes, ChromaKeyEffect effect) {
    return compute(_processChromaKeyMessage, <String, Object>{
      'bytes': bytes,
      'color': effect.color,
      'similarity': effect.similarity,
      'smoothness': effect.smoothness,
      'spill': effect.spill,
    });
  }

  static Uint8List _processBytesSync(Uint8List bytes, ChromaKeyEffect effect) {
    final decodedSource = img.decodeImage(bytes);
    if (decodedSource == null) {
      throw const FormatException('Unsupported or damaged image for chroma key.');
    }
    // Keep image processing within a predictable memory budget on 4 GB phones.
    // The editor displays imported layers well below 4 megapixels, so this cap
    // retains ample detail while avoiding oversized RGBA allocations.
    final pixels = decodedSource.width * decodedSource.height;
    final boundedSource = pixels > 4000000
        ? img.copyResize(
            decodedSource,
            width: decodedSource.width >= decodedSource.height
                ? 2048
                : math.max(1, (decodedSource.width * 2048 / decodedSource.height).round()).toInt(),
            height: decodedSource.height > decodedSource.width
                ? 2048
                : math.max(1, (decodedSource.height * 2048 / decodedSource.width).round()).toInt(),
          )
        : decodedSource;
    final decoded = boundedSource.convert(format: img.Format.uint8, numChannels: 4);

    final key = _parseColor(effect.color);
    final keyR = (key >> 16) & 0xFF;
    final keyG = (key >> 8) & 0xFF;
    final keyB = key & 0xFF;
    final threshold = effect.similarity.clamp(0.0, 1.0).toDouble();
    final smoothness = effect.smoothness.clamp(0.001, 1.0).toDouble();
    final spill = effect.spill.clamp(0.0, 1.0).toDouble();

    for (var y = 0; y < decoded.height; y++) {
      for (var x = 0; x < decoded.width; x++) {
        final pixel = decoded.getPixel(x, y);
        final r = pixel.r.toDouble();
        final g = pixel.g.toDouble();
        final b = pixel.b.toDouble();
        final dr = r - keyR;
        final dg = g - keyG;
        final db = b - keyB;
        final distance = math.sqrt(dr * dr + dg * dg + db * db) / 441.673;
        final t = ((distance - threshold) / smoothness).clamp(0.0, 1.0);
        final alphaFactor = t * t * (3 - 2 * t);
        final alpha = (pixel.a.toDouble() * alphaFactor).round().clamp(0, 255);

        var outR = r;
        var outG = g;
        var outB = b;
        if (spill > 0 && alphaFactor < 1) {
          if (keyG >= keyR && keyG >= keyB) {
            outG = g - math.max(0, g - math.max(r, b)) * spill * (1 - alphaFactor);
          } else if (keyR >= keyG && keyR >= keyB) {
            outR = r - math.max(0, r - math.max(g, b)) * spill * (1 - alphaFactor);
          } else {
            outB = b - math.max(0, b - math.max(r, g)) * spill * (1 - alphaFactor);
          }
        }
        decoded.setPixelRgba(x, y, outR.round(), outG.round(), outB.round(), alpha);
      }
    }

    return Uint8List.fromList(img.encodePng(decoded));
  }

  static int _parseColor(String value) {
    final raw = value.trim().replaceFirst('#', '');
    final normalized = raw.length == 6 ? raw : '00FF00';
    return int.tryParse(normalized, radix: 16) ?? 0x00FF00;
  }
}


Uint8List _processChromaKeyMessage(Map<String, Object> message) {
  return ChromaKeyProcessor._processBytesSync(
    message['bytes'] as Uint8List,
    ChromaKeyEffect(
      enabled: true,
      color: message['color'] as String,
      similarity: (message['similarity'] as num).toDouble(),
      smoothness: (message['smoothness'] as num).toDouble(),
      spill: (message['spill'] as num).toDouble(),
    ),
  );
}
