# Phase 2 — Character animation and AI command foundation

## Existing animation system
- Procedural 2D starter rig for built-in male/female characters.
- Idle/Walk/Run/Sit/Stand/Talk/Laugh/Cry motion presets.
- Neutral/Happy/Sad/Angry/Surprised expressions.
- Imported flat images are not automatically separated into body parts or rigged.

## AI command foundation
- Typed command plans, action catalog, validation, agent/provider contract and transactional project runtime.
- Selection state, visual-effect metadata, extension bundle and per-project sidecar persistence.
- Runtime is connected to the editor project model. Natural-language generation still requires a configured `StudioAiProvider`; no paid endpoint or key is bundled.
