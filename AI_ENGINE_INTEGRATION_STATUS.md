# MAFIX AI Engine — Phase 2 + Phase 3 integration status

## Integrated in this source package

- All original Phase 2 AI command, validation, agent contract, selection, effects, extension-bundle and sidecar-storage files are included under `lib/ai_engine/`.
- Phase 3 effects renderer is used by the editor stage. Because export captures the same stage widget, supported effects are also present in captured MP4 frames.
- Effects are stored in the per-project `.ai-extension.json` sidecar. The legacy `.mafix` project JSON format remains backward compatible.
- Existing StudioProject and StudioItem models remain the source of truth for scenes, objects and keyframes.
- Audio clips now persist an optional `sourceStartMs` field; older project files default it to zero.
- Audio timeline UI supports moving clips, changing source trim/duration, splitting at the playhead and changing volume.
- MP4 export now applies each audio clip's source trim, timeline delay, duration and volume before mixing.
- Command runtime supports visual effects, existing object/keyframe/scene commands and audio split/update commands with transaction rollback.
- Timeline editing and validation are covered by new source tests.

## Boundaries and limitations

- `StudioAiProvider` remains an interface. No AI model endpoint or API key is embedded in the Android app. An actual AI provider must be explicitly configured before natural-language AI planning can run; no paid provider is added.
- Preview/export renderer currently applies opacity, blur, brightness, horizontal/vertical flip, and rotation. Chroma key and rim-light metadata are retained in the extension model but are not rendered by the current widget compositor.
- Audio clip speed changes are not exposed in the editor or export path; timeline speed remains 1.0.
- This environment has no Flutter or Dart SDK, so Flutter formatting, analysis, tests and APK build cannot be executed here. The added tests are source files, not claimed passing results. The FFmpeg trim/delay/mix filter graph was separately exercised with local audio fixtures and produced a valid five-second MP4.
- No GitHub repository or remote deployment was modified.
