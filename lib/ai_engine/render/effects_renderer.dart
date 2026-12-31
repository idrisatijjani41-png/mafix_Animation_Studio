import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../extension/visual_effects.dart';

/// Widget compositor for preview surfaces.
/// The editor stage uses this same compositor for preview and MP4 frame capture.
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

    if (effects.saturation != 1) {
      final s = effects.saturation.clamp(0.0, 2.0).toDouble();
      final inv = 1 - s;
      const r = .213, g = .715, b = .072;
      result = ColorFiltered(
        colorFilter: ColorFilter.matrix(<double>[
          r * inv + s, g * inv, b * inv, 0, 0,
          r * inv, g * inv + s, b * inv, 0, 0,
          r * inv, g * inv, b * inv + s, 0, 0,
          0, 0, 0, 1, 0,
        ]),
        child: result,
      );
    }

    if (effects.contrast != 1 || effects.temperature != 0 || effects.tint != 0) {
      final c = effects.contrast.clamp(0.0, 2.0).toDouble();
      final t = effects.temperature.clamp(-1.0, 1.0).toDouble() * 28;
      final tint = effects.tint.clamp(-1.0, 1.0).toDouble() * 22;
      final offset = 128 * (1 - c);
      result = ColorFiltered(
        colorFilter: ColorFilter.matrix(<double>[
          c, 0, 0, 0, offset + t,
          0, c, 0, 0, offset + tint,
          0, 0, c, 0, offset - t,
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

    if (effects.scaleX != 1 || effects.scaleY != 1) {
      result = Transform.scale(
        scaleX: effects.scaleX,
        scaleY: effects.scaleY,
        alignment: alignment,
        child: result,
      );
    }

    if (effects.cropWidth < .999 || effects.cropHeight < .999) {
      final cropWidth = effects.cropWidth.clamp(.2, 1).toDouble();
      final cropHeight = effects.cropHeight.clamp(.2, 1).toDouble();
      final cropChild = result;
      result = LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final height = constraints.maxHeight;
          if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
            return ClipRect(child: cropChild);
          }
          final expandedWidth = width / cropWidth;
          final expandedHeight = height / cropHeight;
          return ClipRect(
            child: SizedBox(
              width: width,
              height: height,
              child: OverflowBox(
                alignment: Alignment.center,
                minWidth: expandedWidth,
                maxWidth: expandedWidth,
                minHeight: expandedHeight,
                maxHeight: expandedHeight,
                child: SizedBox(
                  width: expandedWidth,
                  height: expandedHeight,
                  child: cropChild,
                ),
              ),
            ),
          );
        },
      );
    }

    switch (effects.maskType) {
      case 'circle':
        result = ClipOval(child: result);
        break;
      case 'rounded':
        result = ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: result,
        );
        break;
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
