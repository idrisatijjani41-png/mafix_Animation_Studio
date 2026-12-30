# MAFIX AI Animation Foundation — Phase 3

## Abubuwan da Phase 3 ya ƙara

- `EffectsRenderer`: Flutter preview composition na opacity, blur, brightness,
  horizontal/vertical flip, rotation da shadow.
- `TimelineEditingEngine`: move, trim, split, audio volume da keyframe creation.
- `TimelineValidator`: duba track/clip IDs, track references, asset IDs, timing,
  speed, volume da optional maximum duration.
- `TimelineExtensionService`: load, validate da save timeline ta Phase 2
  `StudioExtensionStore`, tare da kiyaye effects da selections da aka riga aka ajiye.
- `VisualEffects.rotation`: sabon property mai default `0`; tsoffin JSON files
  da ba su da rotation za su ci gaba da karantawa.
- `ProjectCommandRuntime`: `object.set_visual` yanzu yana karɓar rotation.
- `StudioCommandValidator`: an ƙara iyakar rotation daga -3600 zuwa 3600 degrees.
- `CommandPreview`: yana bayyana visual effects a preview summary.

## Muhimman iyakoki

1. `EffectsRenderer` yana aiki a Flutter widget preview. Dole ne a haɗa shi da
   editor widget kafin mai amfani ya ga effects a editor.
2. Ba a tabbatar cewa effects sun shiga MP4 export ba. Export pipeline yana
   buƙatar aiwatar da effects a frame renderer ɗinsa daban.
3. Timeline yana adanawa a sidecar `.ai-extension.json` ta `StudioExtensionStore`;
   ba a canza legacy `.mafix` project JSON ba.
4. `TimelineEditingEngine.addKeyframe` yana amfani da `StudioItem.putKeyframe`
   na ainihin project model.
5. `TimelineDocument` da `TimelineClip` suna amfani da APIs na Phase 2 da aka
   bayar. Clip duration yana nufin lokacin da clip ke ɗauka a timeline.
6. Ba a gudanar da `flutter analyze`, `flutter test` ko Android build ba a
   wannan environment saboda Flutter/Dart SDK ba ya nan. A yi waɗannan a
   ainihin project kafin a haɗa shi da editor.

## Hanyar amfani

- Yi `TimelineExtensionService.load(projectId)` domin samun timeline.
- Yi editing ta `moveClip`, `trimClip`, `splitClip` ko `setAudioVolume`.
- Yi `validate` kafin `save`.
- Yi `save(projectId, timeline)` domin adanawa tare da sauran extension metadata.

## Tsaron project

An haɗa dukkan files na Phase 2 da Phase 3 a cikin wannan ZIP. Ba a gyara
GitHub repository ba. Ba a share tsohon project file ba.
