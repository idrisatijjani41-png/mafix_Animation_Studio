# Yadda za ka gina APK ka gwada MAFIX Animation Studio

## Hanya mafi sauƙi: GitHub Actions

1. Ka sauke ZIP ɗin, ka buɗe shi (Extract).
2. Ka shiga folder `mafix_animation_studio`.
3. Ka ɗora **dukkan abubuwan da ke cikin folder ɗin** a root na repository ɗinka na GitHub. Kada ka ɗora folder ɗin a cikin wani subfolder idan kana son workflow ya gano shi kai tsaye.
4. Ka buɗe shafin repository ɗinka, ka shiga **Actions**.
5. Ka zaɓi **Build MAFIX Animation Studio APK** sannan ka danna **Run workflow** idan bai fara da kansa ba.
6. Idan workflow ya gama da nasara, buɗe build ɗin sannan ka sauke artifact mai suna `mafix-animation-studio-release-apk`.
7. Ka buɗe ZIP ɗin artifact ɗin, ka samo `app-release.apk`, ka saka shi a Samsung Galaxy A14.

## Abubuwan gwaji a waya

- Ƙirƙiri sabon project, rufe app, sake buɗe shi, ka tabbatar project ɗin yana nan.
- Ƙara Man da Woman, ka gwada Walk, Run, Sit, Talk da expressions.
- Ƙara background da prop; shigo da hoton da ke Gallery.
- Ja abu a canvas, canza girma da rotation.
- Ƙirƙiri keyframes a wurare daban-daban, danna Play, sannan ka gwada goge keyframe ta hanyar riƙe alamar diamond.
- Shigo da audio, kunna shi, ka tabbatar bakin built-in character yana motsi.
- Fara da export na **720p**. Ka duba bidiyon a Gallery cikin `Movies/MAFIX Animation Studio`.
- Bayan 720p ya yi aiki, sai ka gwada 1080p.

## Muhimman bayanai

- Wannan ZIP ɗin source project ne, ba APK da aka riga aka gwada ba.
- A wannan muhallin ba a da Flutter/Dart/Android SDK, saboda haka ba a gudanar da `flutter analyze`, `flutter test` ko gina APK ba. GitHub Actions zai yi waɗannan gwaje-gwajen lokacin da ka ɗora source ɗin.
- Idan workflow ya tsaya, ka turo min hoton ko cikakken log ɗin kuskuren; zan gyara source ɗin ba tare da rubuta komai a GitHub ɗinka ba.
- Ka fara gwajin export da 720p domin wayarka tana da 4 GB RAM.
