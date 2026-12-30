import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../extension/visual_effects.dart';

/// Widget compositor for preview surfaces.
/// Export renderers must implement the same effects in their own frame pipeline.
class EffectsRenderer {
  const EffectsRenderer._();

  static Widget apply({
    required Widget child,
    VisualEffects effects = const VisualEffects(),
    double itemRotationDegrees = 0,
    Alignment alignment = Alignment.center,
  }) {
    Widget result = child;

    if (effects.shadow.enabled) {
      final color = _parseColor(effects.shadow.color).withOpacity(
        effects.shadow.opacity.clamp(0.0, 1.0).toDouble(),
      );
      result = DecoratedBox(
        decoration: BoxDecoration(
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: color,
              blurRadius: effects.shadow.blur.clamp(0.0, 100.0).toDouble(),
              offset: Offset(effects.shadow.offsetX, effects.shadow.offsetY),
            ),
          ],
        ),
        child: result,
      );
    }

    if (effects.brightness != 1) {
      final brightness = effects.brightness.clamp(0.0, 2.0).toDouble();
      result = ColorFiltered(
        colorFilter: ColorFilter.matrix(<double>[
          brightness, 0, 0, 0, 0,
          0, brightness, 0, 0, 0,
          0, 0, brightness, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        child: result,
      );
    }

    if (effects.blur > 0) {
      final sigma = effects.blur.clamp(0.0, 100.0).toDouble();
      result = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: result,
      );
    }

    if (effects.opacity < 1) {
      result = Opacity(
        opacity: effects.opacity.clamp(0.0, 1.0).toDouble(),
        child: result,
      );
    }

    if (effects.flipX || effects.flipY) {
      result = Transform(
        alignment: alignment,
        transform: Matrix4.diagonal3Values(
          effects.flipX ? -1 : 1,
          effects.flipY ? -1 : 1,
          1,
        ),
        child: result,
      );
    }

    final rotation = itemRotationDegrees + effects.rotation;
    if (rotation != 0) {
      result = Transform.rotate(
        angle: rotation * 3.141592653589793 / 180,
        alignment: alignment,
        child: result,
      );
    }
    return result;
  }

  static Color _parseColor(String value) {
    final raw = value.trim().replaceFirst('#', '');
    final normalized = raw.length == 6 ? 'FF$raw' : raw;
    final parsed = int.tryParse(normalized, radix: 16);
    return Color(parsed ?? 0xFF000000);
  }
}
