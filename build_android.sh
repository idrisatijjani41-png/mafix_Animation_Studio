#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

if ! command -v flutter >/dev/null 2>&1; then
  echo "Flutter SDK is required. Install Flutter stable (3.44 or later) and Android SDK." >&2
  exit 1
fi
if ! command -v java >/dev/null 2>&1; then
  echo "Java 17 is required. Install JDK 17 and retry." >&2
  exit 1
fi

printf '\n== Flutter version ==\n'
flutter --version
printf '\n== Resolve packages ==\n'
flutter pub get
printf '\n== Format Dart source ==\n'
dart format lib test
printf '\n== Static analysis ==\n'
flutter analyze --no-fatal-infos
printf '\n== Unit and widget tests ==\n'
flutter test
printf '\n== Build release APK ==\n'
flutter build apk --release --target-platform android-arm64

APK="$ROOT/build/app/outputs/flutter-apk/app-release.apk"
if [[ ! -s "$APK" ]]; then
  echo "Build command completed but APK was not found at: $APK" >&2
  exit 1
fi
printf '\nAPK created successfully: %s\n' "$APK"
