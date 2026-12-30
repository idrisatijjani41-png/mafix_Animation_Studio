import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// A procedural 2D starter rig for MAFIX's built-in characters.
/// Imported single-layer images are intentionally not auto-rigged.
class CharacterRigArtwork extends StatelessWidget {
  const CharacterRigArtwork({
    super.key,
    required this.source,
    required this.motion,
    required this.expression,
    required this.phase,
  });

  final String source;
  final String motion;
  final String expression;
  final double phase;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _CharacterRigPainter(
          source: source,
          motion: motion,
          expression: expression,
          phase: phase,
        ),
        child: const SizedBox.expand(),
      );
}

class _CharacterRigPainter extends CustomPainter {
  const _CharacterRigPainter({
    required this.source,
    required this.motion,
    required this.expression,
    required this.phase,
  });

  final String source;
  final String motion;
  final String expression;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final female = source == 'char_woman';
    final skin = female ? const Color(0xFFB96F4D) : const Color(0xFF925A40);
    final hair = female ? const Color(0xFF29212A) : const Color(0xFF272B32);
    final clothes = female ? const Color(0xFFDB9D3D) : const Color(0xFF277D83);
    final line = Paint()
      ..color = const Color(0xFF25232A)
      ..strokeWidth = math.max(2.0, w * .025)
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final fill = Paint()..isAntiAlias = true;

    final moving = motion == 'Walk' || motion == 'Run';
    final speed = motion == 'Run' ? 2.8 : 1.65;
    final swing = moving ? math.sin(phase * math.pi * 2 * speed) : 0.0;
    final bob = moving ? math.cos(phase * math.pi * 4 * speed).abs() * (motion == 'Run' ? .035 : .018) : 0.0;
    final talk = motion == 'Talk' || motion == 'Laugh';
    final sit = motion == 'Sit';
    final angry = expression == 'Angry';
    final sad = expression == 'Sad' || motion == 'Cry';
    final surprised = expression == 'Surprised';
    final smile = expression == 'Happy' || motion == 'Laugh';

    canvas.save();
    canvas.translate(w * .5, h * (.49 - bob));
    final scale = math.min(w, h);
    canvas.scale(scale / 180, scale / 180);

    // Ground shadow.
    fill.color = Colors.black.withValues(alpha: .12);
    canvas.drawOval(Rect.fromCenter(center: Offset(0, 79), width: 90, height: 13), fill);

    // Leg rig: hip -> knee -> ankle. Angles are animated by the motion preset.
    final hipY = sit ? 24.0 : 22.0;
    final leftLegA = sit ? 1.18 : swing * (motion == 'Run' ? .72 : .48);
    final rightLegA = sit ? .28 : -swing * (motion == 'Run' ? .72 : .48);
    final legLength = sit ? 35.0 : 39.0;
    Offset legEnd(double angle, double side) => Offset(
          side * 13 + math.sin(angle) * legLength,
          hipY + math.cos(angle) * legLength,
        );
    final leftKnee = legEnd(leftLegA, -1);
    final rightKnee = legEnd(rightLegA, 1);
    final leftFoot = Offset(leftKnee.dx + math.sin(leftLegA * 1.15) * 28, leftKnee.dy + math.cos(leftLegA * 1.15) * 28);
    final rightFoot = Offset(rightKnee.dx + math.sin(rightLegA * 1.15) * 28, rightKnee.dy + math.cos(rightLegA * 1.15) * 28);
    line.strokeWidth = 9;
    canvas.drawLine(Offset(-12, hipY), leftKnee, line);
    canvas.drawLine(leftKnee, leftFoot, line);
    canvas.drawLine(Offset(12, hipY), rightKnee, line);
    canvas.drawLine(rightKnee, rightFoot, line);
    line.strokeWidth = 8;
    canvas.drawLine(leftFoot, leftFoot + const Offset(10, 1), line);
    canvas.drawLine(rightFoot, rightFoot + const Offset(10, 1), line);

    // Body / torso.
    fill.color = clothes;
    final torso = Path()
      ..moveTo(-22, -32)
      ..quadraticBezierTo(0, -43, 22, -32)
      ..lineTo(28, 22)
      ..quadraticBezierTo(0, 32, -28, 22)
      ..close();
    canvas.drawPath(torso, fill);
    line.strokeWidth = 2.5;
    canvas.drawPath(torso, line);

    // Arms: shoulder, elbow and hand joints.
    final armSwing = moving ? swing * (motion == 'Run' ? .75 : .52) : 0.0;
    final leftElbow = Offset(-29 + armSwing * 19, -2 + (sit ? 15 : 0));
    final rightElbow = Offset(29 - armSwing * 19, -2 + (sit ? 15 : 0));
    final leftHand = motion == 'Talk' || motion == 'Laugh'
        ? Offset(-42, -20 + math.sin(phase * math.pi * 2) * 5)
        : Offset(-35 + armSwing * 30, 23);
    final rightHand = motion == 'Talk' || motion == 'Laugh'
        ? Offset(42, -20 - math.sin(phase * math.pi * 2) * 5)
        : Offset(35 - armSwing * 30, 23);
    line.strokeWidth = 8;
    canvas.drawLine(Offset(-19, -27), leftElbow, line);
    canvas.drawLine(leftElbow, leftHand, line);
    canvas.drawLine(Offset(19, -27), rightElbow, line);
    canvas.drawLine(rightElbow, rightHand, line);
    fill.color = skin;
    canvas.drawCircle(leftHand, 5, fill);
    canvas.drawCircle(rightHand, 5, fill);

    // Neck and head.
    fill.color = skin;
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-8, -49, 16, 20), const Radius.circular(5)), fill);
    canvas.drawCircle(const Offset(0, -66), 24, fill);
    line.strokeWidth = 2;
    canvas.drawCircle(const Offset(0, -66), 24, line);

    // Hair silhouette and fringe.
    fill.color = hair;
    if (female) {
      canvas.drawOval(const Rect.fromLTWH(-27, -91, 54, 57), fill);
      fill.color = skin;
      canvas.drawOval(const Rect.fromLTWH(-19, -85, 38, 39), fill);
      fill.color = hair;
      canvas.drawArc(const Rect.fromLTWH(-21, -88, 42, 27), math.pi, math.pi, false, Paint()..color = hair..style = PaintingStyle.stroke..strokeWidth = 7);
    } else {
      canvas.drawArc(const Rect.fromLTWH(-23, -91, 46, 34), math.pi, math.pi, false, Paint()..color = hair..style = PaintingStyle.stroke..strokeWidth = 8);
      final fringe = Path()..moveTo(-18, -79)..quadraticBezierTo(-3, -91, 8, -80)..lineTo(18, -76)..lineTo(-17, -73)..close();
      canvas.drawPath(fringe, fill);
    }

    // Eyes and eyebrows.
    final eyeY = -67.0;
    final eyePaint = Paint()..color = const Color(0xFF241F20);
    if (surprised) {
      canvas.drawOval(Rect.fromCenter(center: Offset(-8, eyeY), width: 5, height: 8), eyePaint);
      canvas.drawOval(Rect.fromCenter(center: Offset(8, eyeY), width: 5, height: 8), eyePaint);
    } else {
      canvas.drawCircle(Offset(-8, eyeY), 2.2, eyePaint);
      canvas.drawCircle(Offset(8, eyeY), 2.2, eyePaint);
    }
    final brow = Paint()..color = hair..strokeWidth = 2.3..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(-13, angry ? -77 : -74), Offset(-4, angry ? -73 : -75), brow);
    canvas.drawLine(Offset(4, angry ? -73 : -75), Offset(13, angry ? -77 : -74), brow);

    // Mouth expression / simple talking flap.
    final mouth = Paint()..color = const Color(0xFF542B2A)..style = PaintingStyle.stroke..strokeWidth = 2.2..strokeCap = StrokeCap.round;
    if (talk) {
      final open = 3.0 + (math.sin(phase * math.pi * 8).abs() * 5);
      canvas.drawOval(Rect.fromCenter(center: const Offset(0, -54), width: 8, height: open), Paint()..color = const Color(0xFF542B2A));
    } else if (sad) {
      final path = Path()..moveTo(-6, -51)..quadraticBezierTo(0, -58, 6, -51);
      canvas.drawPath(path, mouth);
    } else if (smile) {
      final path = Path()..moveTo(-7, -57)..quadraticBezierTo(0, -47, 7, -57);
      canvas.drawPath(path, mouth);
    } else if (surprised) {
      canvas.drawOval(Rect.fromCenter(center: const Offset(0, -54), width: 7, height: 10), Paint()..color = const Color(0xFF542B2A));
    } else {
      canvas.drawLine(const Offset(-4, -54), const Offset(4, -54), mouth);
    }

    // Tears for the cry preset.
    if (motion == 'Cry' || expression == 'Sad') {
      final tear = Paint()..color = const Color(0xFF64B5E8);
      canvas.drawOval(Rect.fromCenter(center: Offset(-9, -55 + (phase * 10 % 8)), width: 3, height: 7), tear);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CharacterRigPainter oldDelegate) =>
      oldDelegate.source != source || oldDelegate.motion != motion ||
      oldDelegate.expression != expression || oldDelegate.phase != phase;
}
