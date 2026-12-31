#!/bin/sh
# Needs a running emulator, an API on port 8080 and the release APKs already built with tool/build_apks.sh.
set -eu
cd "$(dirname "$0")/.."
screens=build/android-screens
mkdir -p "$screens"

package=$(sed -n 's/.*applicationId = "\(.*\)".*/\1/p' android/app/build.gradle.kts)
# The second one installs over the first one, as when a child's device needs the lock.
for apk in casmy casmy-ninos; do
  adb install -r "build/apk/$apk.apk"
  adb logcat -c
  adb shell monkey -p "$package" -c android.intent.category.LAUNCHER 1
  sleep 15
  adb exec-out screencap -p > "$screens/$apk.png"
  if ! adb shell pidof "$package"; then
    echo "$apk.apk closed after starting."
    adb logcat -d -t 200
    exit 1
  fi
done
adb uninstall "$package"

tool/test_release.sh
tool/test_lock.sh
flutter test integration_test/app_test.dart --dart-define=CASH_API_URL=http://10.0.2.2:8080
flutter test integration_test/reminders_test.dart
flutter test integration_test/receipt_test.dart
