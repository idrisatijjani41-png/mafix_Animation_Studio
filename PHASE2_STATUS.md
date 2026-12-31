# Phase 2 — Character library, animation and AI command foundation

## Existing animation system
- Procedural 2D starter rig for built-in male/female characters.
- Idle/Walk/Run/Sit/Stand/Talk/Laugh/Cry motion presets and Neutral/Happy/Sad/Angry/Surprised expressions for the human starter rig.
- Starter library categories: Humans (Male/Female), Animals (Dog/Cat), Birds (Parrot/Eagle) and Creatures (Robot/Monster). The current animal, bird and creature artwork is procedural starter artwork and does not yet have the human rig's full motion/expression system.
- Imported flat images are not automatically separated into body parts or rigged.
- Lite/Studio/Max rendering tiers are available for built-in characters. Lite uses a simpler face, Studio uses the standard rig detail, and Max adds extra highlights/details; these are local rendering-detail presets, not AI-generated higher-resolution assets.

## AI command foundation
- Typed command plans, action catalog, validation, agent/provider contract and transactional project runtime.
- Selection state, visual-effect metadata, extension bundle and per-project sidecar persistence.
- Runtime is connected to the editor project model. Natural-language generation requires the configured MAFIX Worker provider and a valid app token; no paid endpoint or hard-coded token is included.
