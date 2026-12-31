import 'package:material_ui/material_ui.dart';

import '../models/studio_project.dart';

class TextOverlayArtwork extends StatelessWidget {
  const TextOverlayArtwork({super.key, required this.item});

  final StudioItem item;

  @override
  Widget build(BuildContext context) {
    final color = _parseColor(item.textColor);
    final align = switch (item.textAlign) {
      'left' => TextAlign.left,
      'right' => TextAlign.right,
      _ => TextAlign.center,
    };
    final outline = item.textOutline
        ? <Shadow>[
            const Shadow(color: Colors.black, offset: Offset(-1.5, -1.5), blurRadius: 0),
            const Shadow(color: Colors.black, offset: Offset(1.5, -1.5), blurRadius: 0),
            const Shadow(color: Colors.black, offset: Offset(-1.5, 1.5), blurRadius: 0),
            const Shadow(color: Colors.black, offset: Offset(1.5, 1.5), blurRadius: 0),
            const Shadow(color: Colors.black, blurRadius: 3),
          ]
        : const <Shadow>[];
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Text(
          item.source,
          textAlign: align,
          maxLines: 5,
          overflow: TextOverflow.visible,
          style: TextStyle(
            color: color,
            fontSize: item.textFontSize.clamp(8, 96).toDouble(),
            fontWeight: item.textBold ? FontWeight.bold : FontWeight.normal,
            height: 1.15,
            shadows: outline,
          ),
        ),
      ),
    );
  }

  static Color _parseColor(String value) {
    final raw = value.trim().replaceFirst('#', '');
    final parsed = raw.length == 6 ? int.tryParse('FF$raw', radix: 16) : null;
    return Color(parsed ?? 0xFFFFFFFF);
  }
}
