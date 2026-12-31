import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../ai_engine/extension/visual_effects.dart';
import '../services/chroma_key_processor.dart';
import 'asset_artwork.dart';

class ChromaKeyArtwork extends StatefulWidget {
  const ChromaKeyArtwork({
    super.key,
    required this.source,
    required this.effect,
    this.fit = BoxFit.contain,
  });

  final String source;
  final ChromaKeyEffect effect;
  final BoxFit fit;

  static final Map<String, Uint8List> _cache = <String, Uint8List>{};

  static void _cacheResult(String key, Uint8List bytes) {
    if (bytes.lengthInBytes > 32 * 1024 * 1024) return;
    while (_cache.length >= 8 ||
        _cache.values.fold<int>(0, (sum, value) => sum + value.lengthInBytes) +
                bytes.lengthInBytes >
            64 * 1024 * 1024) {
      if (_cache.isEmpty) break;
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = bytes;
  }

  static Future<void> prepare(String source, ChromaKeyEffect effect) async {
    if (!source.startsWith('file:')) return;
    final file = File(source.substring(5));
    if (!await file.exists()) return;
    final key = await _cacheKey(file, effect);
    if (_cache.containsKey(key)) return;
    final result = await ChromaKeyProcessor.processBytes(await file.readAsBytes(), effect);
    _cacheResult(key, result);
  }

  static Future<String> _cacheKey(File file, ChromaKeyEffect effect) async =>
      '${file.path}|${effect.color}|${effect.similarity}|${effect.smoothness}|'
      '${effect.spill}|${await file.lastModified()}';

  @override
  State<ChromaKeyArtwork> createState() => _ChromaKeyArtworkState();
}

class _ChromaKeyArtworkState extends State<ChromaKeyArtwork> {
  late Future<Uint8List?> _processed;

  @override
  void initState() {
    super.initState();
    _processed = _loadProcessed();
  }

  @override
  void didUpdateWidget(covariant ChromaKeyArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source || oldWidget.effect != widget.effect) {
      _processed = _loadProcessed();
    }
  }

  Future<Uint8List?> _loadProcessed() async {
    if (!widget.source.startsWith('file:')) return null;
    final path = widget.source.substring(5);
    final file = File(path);
    if (!await file.exists()) return null;
    final key = await ChromaKeyArtwork._cacheKey(file, widget.effect);
    final cached = ChromaKeyArtwork._cache[key];
    if (cached != null) return cached;
    final result = await ChromaKeyProcessor.processBytes(
      await file.readAsBytes(),
      widget.effect,
    );
    ChromaKeyArtwork._cacheResult(key, result);
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _processed,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return AssetArtwork(source: widget.source, fit: widget.fit);
        return Image.memory(
          bytes,
          fit: widget.fit,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => AssetArtwork(source: widget.source, fit: widget.fit),
        );
      },
    );
  }
}
