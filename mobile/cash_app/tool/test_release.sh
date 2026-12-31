#!/bin/bash
# A release build on a running emulator. It leaves out the code and the images that seem unused, and the other tests run
# a debug build, so this reads a receipt and waits for a reminder in one like the app that people install.
set -euo pipefail
cd "$(dirname "$0")/.."
screens=build/android-screens
mkdir -p "$screens"
package=$(sed -n 's/.*applicationId = "\(.*\)".*/\1/p' android/app/build.gradle.kts)

flutter build apk --release --target-platform android-x64 --target integration_test/release_build.dart
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell pm grant "$package" android.permission.POST_NOTIFICATIONS
adb logcat -c
adb shell monkey -p "$package" -c android.intent.category.LAUNCHER 1 > /dev/null

results() { adb logcat -d -s flutter | tr -d '\r'; }
for _ in $(seq 120); do
  sleep 1
  if results | grep -E 'All tests passed!|Some tests failed' > /dev/null || ! adb shell pidof "$package" > /dev/null; then break; fi
done
results
if ! results | grep -F 'All tests passed!' > /dev/null; then
  echo "The release build does not do what the debug one does."
  adb logcat -d -t 300
  exit 1
fi

# The reminder is for one hour later, so the clock of the emulator goes forward. Only root can change it.
set_clock() { adb shell date -u "$(date -u -d "$1" +%m%d%H%M%Y.%S)"; }
adb root
adb wait-for-device
adb shell settings put global auto_time 0
set_clock '+2 hours'
arrived() { adb shell dumpsys notification --noredact | tr -d '\r' | grep -F 'vence un pago'; }
for _ in $(seq 60); do
  if arrived > /dev/null; then break; fi
  sleep 1
done
adb shell cmd statusbar expand-notifications
sleep 2
adb exec-out screencap -p > "$screens/reminder.png"
adb shell cmd statusbar collapse
if ! arrived; then
  echo "The reminder did not arrive."
  adb shell dumpsys alarm | tr -d '\r' | grep -F "$package" || true
  adb logcat -d -t 300
  exit 1
fi

set_clock now
adb shell settings put global auto_time 1
adb unroot
adb wait-for-device
adb uninstall "$package"
echo "The release build reads a receipt, and its reminder arrives."
