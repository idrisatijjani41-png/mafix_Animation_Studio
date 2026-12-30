class VisualEffects {
  const VisualEffects({this.flipX = false, this.flipY = false,
    this.opacity = 1, this.blur = 0, this.brightness = 1, this.rotation = 0, this.speed = 1,
    this.shadow = const ShadowEffect(), this.chromaKey = const ChromaKeyEffect(),
    this.rimLight = const RimLightEffect()});
  final bool flipX, flipY;
  final double opacity, blur, brightness, rotation, speed;
  final ShadowEffect shadow;
  final ChromaKeyEffect chromaKey;
  final RimLightEffect rimLight;
  Map<String, dynamic> toJson() => {'flipX': flipX, 'flipY': flipY,
    'opacity': opacity, 'blur': blur, 'brightness': brightness, 'rotation': rotation, 'speed': speed,
    'shadow': shadow.toJson(), 'chromaKey': chromaKey.toJson(),
    'rimLight': rimLight.toJson()};
  factory VisualEffects.fromJson(Map<String, dynamic> j) => VisualEffects(
    flipX: j['flipX'] as bool? ?? false, flipY: j['flipY'] as bool? ?? false,
    opacity: _num(j['opacity'], 1).clamp(0, 1).toDouble(),
    blur: _num(j['blur'], 0).clamp(0, 100).toDouble(),
    brightness: _num(j['brightness'], 1).clamp(0, 2).toDouble(),
    rotation: _num(j['rotation'], 0).clamp(-3600, 3600).toDouble(),
    speed: _num(j['speed'], 1).clamp(.1, 4).toDouble(),
    shadow: ShadowEffect.fromJson(_map(j['shadow'])),
    chromaKey: ChromaKeyEffect.fromJson(_map(j['chromaKey'])),
    rimLight: RimLightEffect.fromJson(_map(j['rimLight'])));
}
class ShadowEffect {
  const ShadowEffect({this.enabled = false, this.color = '#000000',
    this.opacity = .6, this.blur = 12, this.offsetX = 4, this.offsetY = 4});
  final bool enabled; final String color;
  final double opacity, blur, offsetX, offsetY;
  Map<String, dynamic> toJson() => {'enabled': enabled, 'color': color,
    'opacity': opacity, 'blur': blur, 'offsetX': offsetX, 'offsetY': offsetY};
  factory ShadowEffect.fromJson(Map<String, dynamic> j) => ShadowEffect(
    enabled: j['enabled'] as bool? ?? false, color: j['color'] as String? ?? '#000000',
    opacity: _num(j['opacity'], .6).clamp(0, 1).toDouble(),
    blur: _num(j['blur'], 12).clamp(0, 100).toDouble(),
    offsetX: _num(j['offsetX'], 4), offsetY: _num(j['offsetY'], 4));
}
class ChromaKeyEffect {
  const ChromaKeyEffect({this.enabled = false, this.color = '#00FF00',
    this.similarity = .25, this.smoothness = .1, this.spill = 0});
  final bool enabled; final String color;
  final double similarity, smoothness, spill;
  Map<String, dynamic> toJson() => {'enabled': enabled, 'color': color,
    'similarity': similarity, 'smoothness': smoothness, 'spill': spill};
  factory ChromaKeyEffect.fromJson(Map<String, dynamic> j) => ChromaKeyEffect(
    enabled: j['enabled'] as bool? ?? false, color: j['color'] as String? ?? '#00FF00',
    similarity: _num(j['similarity'], .25).clamp(0, 1).toDouble(),
    smoothness: _num(j['smoothness'], .1).clamp(0, 1).toDouble(),
    spill: _num(j['spill'], 0).clamp(0, 1).toDouble());
}
class RimLightEffect {
  const RimLightEffect({this.enabled = false, this.color = '#FFFFFF',
    this.intensity = .7, this.width = 5, this.angle = 180});
  final bool enabled; final String color;
  final double intensity, width, angle;
  Map<String, dynamic> toJson() => {'enabled': enabled, 'color': color,
    'intensity': intensity, 'width': width, 'angle': angle};
  factory RimLightEffect.fromJson(Map<String, dynamic> j) => RimLightEffect(
    enabled: j['enabled'] as bool? ?? false, color: j['color'] as String? ?? '#FFFFFF',
    intensity: _num(j['intensity'], .7).clamp(0, 1).toDouble(),
    width: _num(j['width'], 5).clamp(0, 50).toDouble(),
    angle: _num(j['angle'], 180).clamp(0, 360).toDouble());
}
double _num(dynamic v, double fallback) => v is num && v.isFinite ? v.toDouble() : fallback;
Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
