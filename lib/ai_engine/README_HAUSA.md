# MAFIX AI Foundation — Sabbin files

An ware wannan tsarin a `lib/ai_engine/`. Ba a gyara tsoffin files na editor,
project model, export ko storage ba.

Abubuwan da aka tanada:
- JSON command plan, catalog, validator da runtime contract.
- AI provider interface da agent mai transaction/rollback.
- Visual effects data: Flip, Opacity, Blur, Brightness, Speed, Shadow,
  Chroma Key da Rim Light.
- Multi-selection state.
- Generic timeline tracks/clips.
- Extension bundle mai versioning domin adana sidecar data.

Muhimmin bayani: waɗannan foundation modules ne. Ba su haɗu da editor ko
render pipeline ba tukuna. Commands ba za su yi aiki ba sai an rubuta concrete
runtime adapter. Effects ba za su bayyana a preview/export ba sai an gina
compositor. Timeline models ba su maye gurbin timeline UI ba. Ba a saka AI
provider ko API key ba; za a zaɓi free/offline provider daga baya.

Package name da aka tabbatar daga pubspec.yaml: `mafix_animation_studio`.
