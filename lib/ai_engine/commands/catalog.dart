class CommandSpec {
  const CommandSpec(this.action, {this.target = false, this.destructive = false});
  final String action;
  final bool target, destructive;
}

class StudioCommandCatalog {
  static const all = <CommandSpec>[
    CommandSpec('scene.create'), CommandSpec('scene.select'),
    CommandSpec('scene.duplicate'), CommandSpec('scene.delete', destructive: true),
    CommandSpec('scene.set_duration'), CommandSpec('scene.set_transition'), CommandSpec('object.add'),
    CommandSpec('object.remove', target: true, destructive: true),
    CommandSpec('object.select', target: true), CommandSpec('object.multi_select'),
    CommandSpec('object.move', target: true), CommandSpec('object.transform', target: true),
    CommandSpec('object.set_visual', target: true),
    CommandSpec('object.set_video_clip', target: true),
    CommandSpec('object.set_text', target: true),
    CommandSpec('object.set_state', target: true),
    CommandSpec('object.set_quality', target: true),
    CommandSpec('object.set_layer_order', target: true),
    CommandSpec('animation.add_keyframe', target: true),
    CommandSpec('animation.remove_keyframe', target: true, destructive: true),
    CommandSpec('animation.set_motion', target: true),
    CommandSpec('animation.set_expression', target: true),
    CommandSpec('audio.add'),
    CommandSpec('audio.update', target: true),
    CommandSpec('audio.split', target: true),
    CommandSpec('audio.remove', target: true, destructive: true),
    CommandSpec('timeline.seek'),
  ];
  static final byAction = {for (final item in all) item.action: item};
  static List<Map<String, dynamic>> toJson() => all.map((v) => {
    'action': v.action, 'requiresTarget': v.target,
    'destructive': v.destructive,
  }).toList();
}
