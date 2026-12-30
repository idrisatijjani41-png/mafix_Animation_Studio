# MAFIX AI Animation Foundation — Phase 2

Wannan kashi ya ƙara:
- `ProjectCommandRuntime`: yana aiwatar da commands a kan ainihin `StudioProject`.
- `CommandPreview`: yana shirya jerin abin da AI zai yi kafin a amince.
- `StudioExtensionStore`: yana adana AI effects/selection/timeline metadata a wani sidecar file daban.

## Muhimman iyakoki
1. Wannan runtime yana amfani da `StudioProject`, `StudioItem`, `StudioKeyframe` da `StudioAudioClip` na yanzu.
2. Ba a haɗa shi da `StudioEditorScreen` ba. A lokacin integration, a ba shi `onPersist` da `onSeek` callbacks daga editor.
3. Effects suna cikin metadata kawai a yanzu. Har sai an haɗa compositor/painter, flip/blur/brightness/shadow/chroma key ba za su canza hoton da ake gani ko fitarwa ba.
4. `animation.set_speed`, `project.undo`, `project.redo` ba su aiki a runtime saboda samfurin project na yanzu bai wakilta su ba ko kuma editor ne ke sarrafa su.
5. `render.export` yana buƙatar a haɗa `onExport` callback daga editor; ba ya ƙirƙirar MP4 da kansa.
6. Audio commands suna amfani da file path na app-private copy; AI bai kamata ya ƙirƙiri ko ya zaɓi wani arbitrary path ba. Dole ne UI ta tabbatar da cewa file ɗin an shigo da shi cikin app.
7. Ba a yi Flutter analyze ko Android build a wannan environment ba. A yi `flutter analyze` da tests kafin a haɗa da editor.

## Tsarin amfani
- A ƙirƙiri `ProjectCommandRuntime(project: project, onPersist: () => projectStore.save(project), onSeek: (ms) => editorSeek(ms))`.
- A kira `CommandPreview.fromPlan(plan)` a nuna wa mai amfani.
- A kira `agent.execute(plan, confirmed: userApproved)` ne kawai bayan an nuna preview.
- A adana `StudioExtensionBundle` ta `StudioExtensionStore`, kada a canza tsohon `.mafix` JSON.
