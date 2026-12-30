import 'dart:io';
import 'package:material_ui/material_ui.dart';

class AssetArtwork extends StatelessWidget {
  const AssetArtwork({
    super.key,
    required this.source,
    this.fit = BoxFit.contain,
  });
  final String source;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (source.startsWith('file:')) {
      final file = File(source.substring(5));
      if (file.existsSync()) {
        return Image.file(
          file,
          fit: fit,
          errorBuilder: (_, __, ___) => const _Fallback(),
        );
      }
    }
    return CustomPaint(painter: _ArtworkPainter(source), child: const SizedBox.expand());
  }
}

class _Fallback extends StatelessWidget {
  const _Fallback();
  @override
  Widget build(BuildContext context) =>
      const Center(child: Icon(Icons.image_not_supported_outlined));
}

class _ArtworkPainter extends CustomPainter {
  _ArtworkPainter(this.keyName);
  final String keyName;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final p = Paint()..isAntiAlias = true;
    if (keyName.startsWith('bg_')) {
      final sky = keyName == 'bg_night' ? const Color(0xFF172B49) : const Color(0xFF8DD9F2);
      p.shader = LinearGradient(colors: [sky, const Color(0xFFFFD28B)]).createShader(rect);
      canvas.drawRect(rect, p);
      p.shader = null;
      p.color = const Color(0xFF79B95C);
      canvas.drawOval(Rect.fromLTWH(-size.width * .1, size.height * .66, size.width * 1.2, size.height * .5), p);
      p.color = const Color(0xFF8C6239);
      canvas.drawRect(Rect.fromLTWH(size.width * .68, size.height * .4, size.width * .2, size.height * .36), p);
      p.color = const Color(0xFF32834C);
      canvas.drawCircle(Offset(size.width * .77, size.height * .36), size.shortestSide * .22, p);
      p.color = const Color(0xFFF6D88C);
      canvas.drawCircle(Offset(size.width * .15, size.height * .18), size.shortestSide * .07, p);
      return;
    }
    if (keyName.startsWith('prop_')) {
      p.color = const Color(0xFF9B6A42);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(size.width*.18,size.height*.35,size.width*.64,size.height*.38), const Radius.circular(8)), p);
      p.color = const Color(0xFF60412F);
      canvas.drawRect(Rect.fromLTWH(size.width*.24,size.height*.73,size.width*.08,size.height*.18), p);
      canvas.drawRect(Rect.fromLTWH(size.width*.68,size.height*.73,size.width*.08,size.height*.18), p);
      return;
    }
    final cx = size.width / 2;
    final headR = size.shortestSide * .19;
    p.color = keyName == 'char_woman' ? const Color(0xFFB76F48) : const Color(0xFF8C563C);
    canvas.drawCircle(Offset(cx, size.height*.25), headR, p);
    p.color = keyName == 'char_woman' ? const Color(0xFF29212A) : const Color(0xFF272B32);
    if (keyName == 'char_woman') {
      canvas.drawOval(Rect.fromCenter(center: Offset(cx, size.height*.24), width: headR*2.5, height: headR*2.6), p);
      p.color = const Color(0xFFB76F48);
      canvas.drawCircle(Offset(cx, size.height*.26), headR*.82, p);
    }
    p.color = const Color(0xFF242A35);
    canvas.drawCircle(Offset(cx-headR*.35,size.height*.25), headR*.09, p);
    canvas.drawCircle(Offset(cx+headR*.35,size.height*.25), headR*.09, p);
    p.color = keyName == 'char_woman' ? const Color(0xFFDB9D3D) : const Color(0xFF277D83);
    final body = Path()
      ..moveTo(cx-headR*1.35,size.height*.48)
      ..quadraticBezierTo(cx,size.height*.4,cx+headR*1.35,size.height*.48)
      ..lineTo(cx+headR*1.8,size.height*.94)
      ..lineTo(cx-headR*1.8,size.height*.94)
      ..close();
    canvas.drawPath(body,p);
  }

  @override
  bool shouldRepaint(covariant _ArtworkPainter oldDelegate) => oldDelegate.keyName != keyName;
}
