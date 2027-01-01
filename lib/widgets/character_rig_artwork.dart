import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

class _P3 {
  const _P3(this.x, this.y, this.z);
  final double x;
  final double y;
  final double z;
  _P3 operator +(_P3 o) => _P3(x + o.x, y + o.y, z + o.z);
}

/// A procedural starter rig for MAFIX's built-in characters.
/// Imported single-layer images are intentionally not auto-rigged.
class CharacterRigArtwork extends StatelessWidget {
  const CharacterRigArtwork({
    super.key,
    required this.source,
    required this.motion,
    required this.expression,
    required this.phase,
    this.qualityLevel = 'Studio',
  });

  final String source;
  final String motion;
  final String expression;
  final double phase;
  final String qualityLevel;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _CharacterRigPainter(
          source: source,
          motion: motion,
          expression: expression,
          phase: phase,
          qualityLevel: qualityLevel,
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
    required this.qualityLevel,
  });

  final String source;
  final String motion;
  final String expression;
  final double phase;
  final String qualityLevel;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (source.startsWith('animal_') || source.startsWith('bird_') ||
        source.startsWith('creature_')) {
      _paintNonHuman(canvas, size);
      return;
    }
    _paintHuman3D(canvas, size);
  }

  /// A lightweight 3D mannequin: joints live in x/y/z, are turned and
  /// projected with perspective, then drawn back to front. It is painted on
  /// the normal canvas so MP4 export captures it.
  void _paintHuman3D(Canvas canvas, Size size) {
    final female = source == 'char_woman';
    final skin = female ? const Color(0xFFB96F4D) : const Color(0xFF925A40);
    const hair = Color(0xFF29232B);
    final shirt = female ? const Color(0xFFDB9D3D) : const Color(0xFF277D83);
    final pants = female ? const Color(0xFF8A4F7D) : const Color(0xFF34495E);
    const shoe = Color(0xFF22242A);

    final walking = motion == 'Walk';
    final running = motion == 'Run';
    final moving = walking || running;
    final sitting = motion == 'Sit';
    final talking = motion == 'Talk' || motion == 'Laugh';
    final t = phase * math.pi * 2 * (running ? 2 : 1);
    final yaw = moving ? 1.05 : (sitting ? .8 : .4);

    var lift = 0.0;
    var crouch = 0.0;
    var air = 0.0;
    if (motion == 'Jump') {
      if (phase < .25) {
        crouch = math.sin(phase / .25 * math.pi);
      } else {
        air = math.sin((phase - .25) / .75 * math.pi);
        lift = air * 34;
      }
    }

    const hipY = 18.0;
    final legs = <List<_P3>>[];
    final arms = <List<_P3>>[];
    for (final side in const [-1.0, 1.0]) {
      final step = t + (side > 0 ? math.pi : 0);
      var thigh = 0.0;
      var knee = 0.0;
      var shoulder = .08;
      var elbow = .15;
      if (moving) {
        thigh = math.sin(step) * (running ? .85 : .5);
        knee = math.max(0.0, math.cos(step)) * (running ? 1.5 : .8);
        shoulder = -math.sin(step) * (running ? .9 : .45);
        elbow = running ? 1.4 : .35;
      } else if (sitting) {
        thigh = 1.5;
        knee = 1.5;
        shoulder = .45;
        elbow = .8;
      } else if (motion == 'Jump') {
        thigh = crouch * .8 + air * .5;
        knee = crouch * 1.5 + air * 1.0;
        shoulder = -crouch * .6 + air * 2.7;
        elbow = .2;
      } else if (talking) {
        shoulder = .3 + math.sin(t + side) * .2;
        elbow = 1.2 + math.sin(t * 2 + side) * .4;
      }
      final hip = _P3(side * 9, hipY, 0);
      final kneeAt = hip + _P3(side, math.cos(thigh) * 31, math.sin(thigh) * 31);
      final foot = kneeAt +
          _P3(0, math.cos(thigh - knee) * 31, math.sin(thigh - knee) * 31);
      legs.add([hip, kneeAt, foot]);

      final top = _P3(side * 17, hipY - 39, 0);
      final elbowAt = top +
          _P3(side * 5, math.cos(shoulder) * 22, math.sin(shoulder) * 22);
      final hand = elbowAt +
          _P3(side, math.cos(shoulder + elbow) * 20,
              math.sin(shoulder + elbow) * 20);
      arms.add([top, elbowAt, hand]);
    }

    // Keep the lower foot on the ground (y = 78), minus the jump height.
    final ground = 78 - math.max(legs[0][2].y, legs[1][2].y) - lift;

    canvas.save();
    canvas.translate(size.width * .5, size.height * .5);
    final scale = math.min(size.width, size.height) / 180;
    canvas.scale(scale, scale);

    final sinY = math.sin(yaw);
    final cosY = math.cos(yaw);
    double depth(_P3 q) => -q.x * sinY + q.z * cosY;
    double zoom(_P3 q) => 420 / (420 - depth(q));
    Offset project(_P3 q) => Offset(
          (q.x * cosY + q.z * sinY) * zoom(q),
          (q.y + ground) * zoom(q),
        );

    final paint = Paint()..isAntiAlias = true;
    paint.color = Colors.black.withValues(alpha: .25 - air * .12);
    canvas.drawOval(
      Rect.fromCenter(
          center: const Offset(0, 80), width: 62 - air * 20, height: 12),
      paint,
    );

    final parts = <MapEntry<double, void Function()>>[];
    void limb(_P3 from, _P3 to, double width, Color color) {
      parts.add(MapEntry((depth(from) + depth(to)) / 2, () {
        final p1 = project(from);
        final p2 = project(to);
        final wide = width * zoom(from);
        paint
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round;
        // Dark edge, base colour, then a highlight to look rounded.
        paint
          ..color = Color.lerp(color, Colors.black, .35)!
          ..strokeWidth = wide;
        canvas.drawLine(p1, p2, paint);
        paint
          ..color = color
          ..strokeWidth = wide * .72;
        canvas.drawLine(p1, p2, paint);
        paint
          ..color = Color.lerp(color, Colors.white, .22)!
          ..strokeWidth = wide * .25;
        canvas.drawLine(p1 - Offset(wide * .14, 0), p2 - Offset(wide * .14, 0), paint);
        paint.style = PaintingStyle.fill;
      }));
    }

    void ball(Offset c, double r, Color color) {
      paint
        ..style = PaintingStyle.fill
        ..shader = RadialGradient(
          center: const Alignment(-.4, -.4),
          radius: .95,
          colors: [
            Color.lerp(color, Colors.white, .3)!,
            color,
            Color.lerp(color, Colors.black, .35)!,
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r));
      canvas.drawCircle(c, r, paint);
      paint.shader = null;
    }

    for (final leg in legs) {
      limb(leg[0], leg[1], 13, pants);
      limb(leg[1], leg[2], 11, pants);
      limb(leg[2], leg[2] + const _P3(0, 0, 9), 9, shoe);
    }
    for (final arm in arms) {
      limb(arm[0], arm[1], 10, shirt);
      limb(arm[1], arm[2], 8, skin);
    }
    limb(const _P3(0, hipY - 36, 0), const _P3(0, hipY - 2, 0), 31, shirt);
    limb(const _P3(-7, hipY, 0), const _P3(7, hipY, 0), 16, pants);

    const head = _P3(0, hipY - 59, 0);
    parts.add(MapEntry(depth(head) + 1, () {
      final centre = project(head);
      ball(centre + Offset(-sinY * 3, female ? 1 : -3), female ? 18 : 15.5, hair);
      ball(centre + Offset(sinY * 1.5, 1.5), 15, skin);
      void eye(double x) {
        final q = head + _P3(x, -1, 13.5);
        if (depth(q) <= 0) return;
        paint.color = Colors.white;
        canvas.drawCircle(project(q), 2.8, paint);
        paint.color = hair;
        canvas.drawCircle(project(q), 1.5, paint);
      }

      eye(-5);
      eye(5);
      final open = talking
          ? 1.5 + math.sin(phase * math.pi * 12).abs() * 3.5
          : (expression == 'Surprised' ? 4.0 : 1.5);
      paint.color = const Color(0xFF5A1F22);
      canvas.drawOval(
        Rect.fromCenter(
          center: project(head + const _P3(0, 8, 13)),
          width: expression == 'Happy' ? 9 : 6,
          height: open,
        ),
        paint,
      );
    }));

    parts.sort((x, y) => x.key.compareTo(y.key));
    for (final part in parts) {
      part.value();
    }
    canvas.restore();
  }

  void _paintNonHuman(Canvas canvas, Size size) {
    final scale = math.min(size.width, size.height) / 180;
    canvas.save();
    canvas.translate(size.width / 2, size.height * .52);
    canvas.scale(scale);
    final fill = Paint()..isAntiAlias = true;
    final stroke = Paint()
      ..color = const Color(0xFF25232A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final eye = Paint()..color = const Color(0xFF171717);

    if (source.startsWith('animal_')) {
      final cat = source == 'animal_cat';
      final coat = cat ? const Color(0xFFDBA65E) : const Color(0xFFB97848);
      fill.color = coat;
      canvas.drawOval(const Rect.fromLTWH(-42, -8, 84, 64), fill);
      canvas.drawCircle(const Offset(0, -35), 31, fill);
      final ears = Path()
        ..moveTo(-25, -52)..lineTo(-35, -83)..lineTo(-8, -62)..close()
        ..moveTo(25, -52)..lineTo(35, -83)..lineTo(8, -62)..close();
      canvas.drawPath(ears, fill);
      canvas.drawPath(ears, stroke);
      fill.color = const Color(0xFFFFD8C4);
      canvas.drawCircle(const Offset(-12, -34), 3, eye);
      canvas.drawCircle(const Offset(12, -34), 3, eye);
      canvas.drawCircle(const Offset(0, -22), 4, fill);
      fill.color = coat;
      for (final x in [-25.0, 25.0]) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 7, 34, 14, 35), const Radius.circular(6)), fill);
      }
      final tail = Path()..moveTo(38, 12)..cubicTo(70, 5, 65, -35, 48, -30);
      canvas.drawPath(tail, stroke);
    } else if (source.startsWith('bird_')) {
      fill.color = source == 'bird_parrot'
          ? const Color(0xFF18A66A)
          : const Color(0xFF65717D);
      canvas.drawOval(const Rect.fromLTWH(-30, -20, 60, 76), fill);
      canvas.drawCircle(const Offset(0, -43), 25, fill);
      final wing = Path()..moveTo(-20, -5)..quadraticBezierTo(-65, -5, -52, 30)..quadraticBezierTo(-20, 27, -12, 10)..close();
      canvas.drawPath(wing, fill);
      canvas.drawPath(wing, stroke);
      final beak = Path()..moveTo(20, -43)..lineTo(43, -35)..lineTo(20, -26)..close();
      fill.color = const Color(0xFFFFB52E);
      canvas.drawPath(beak, fill);
      canvas.drawCircle(const Offset(8, -48), 3, eye);
      fill.color = const Color(0xFFFFB52E);
      canvas.drawLine(const Offset(-8, 54), const Offset(-8, 70), stroke);
      canvas.drawLine(const Offset(8, 54), const Offset(8, 70), stroke);
    } else {
      final robot = source == 'creature_robot';
      fill.color = robot ? const Color(0xFF8D9AA8) : const Color(0xFF6E9B65);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-36, -78, 72, 64), const Radius.circular(18)), fill);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-40, -8, 80, 72), const Radius.circular(18)), fill);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-36, -78, 72, 64), const Radius.circular(18)), stroke);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-40, -8, 80, 72), const Radius.circular(18)), stroke);
      fill.color = robot ? const Color(0xFF52D8E8) : const Color(0xFFFFE16A);
      canvas.drawCircle(const Offset(-14, -48), 7, fill);
      canvas.drawCircle(const Offset(14, -48), 7, fill);
      canvas.drawLine(const Offset(-12, -24), const Offset(12, -24), stroke);
      canvas.drawLine(const Offset(-23, 64), const Offset(-30, 82), stroke);
      canvas.drawLine(const Offset(23, 64), const Offset(30, 82), stroke);
    }
    if (qualityLevel == 'Max') {
      final highlight = Paint()..color = Colors.white.withValues(alpha: .45);
      canvas.drawCircle(const Offset(-10, -60), 3, highlight);
      canvas.drawCircle(const Offset(10, -60), 3, highlight);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CharacterRigPainter oldDelegate) =>
      oldDelegate.source != source || oldDelegate.motion != motion ||
      oldDelegate.expression != expression || oldDelegate.phase != phase ||
      oldDelegate.qualityLevel != qualityLevel;
}
