#!/bin/sh
# Needs a running emulator, an API on port 8080 and the release APK already built.
set -eu
cd "$(dirname "$0")/.."
screens=build/android-screens
mkdir -p "$screens"

adb install -r build/app/outputs/flutter-apk/app-release.apk
package=$(sed -n 's/.*applicationId = "\(.*\)".*/\1/p' android/app/build.gradle.kts)
adb logcat -c
adb shell monkey -p "$package" -c android.intent.category.LAUNCHER 1
sleep 15
adb exec-out screencap -p > "$screens/release.png"
if ! adb shell pidof "$package"; then
  echo "The release app closed after starting."
  adb logcat -d -t 200
  exit 1
fi
adb uninstall "$package"

tool/test_lock.sh
flutter test integration_test/app_test.dart --dart-define=CASH_API_URL=http://10.0.2.2:8080
flutter test integration_test/reminders_test.dart
