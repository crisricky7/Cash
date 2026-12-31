#!/bin/bash
# A release build on a running emulator. It leaves out the code and the images that seem unused, and the other tests run
# a debug build, so this adds a child, reads a receipt and waits for a reminder in one like the app that people install.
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
sleep 3
typed=
for _ in $(seq 120); do
  sleep 1
  if [ -z "$typed" ] && results | grep -F 'Type Mateo and Enter now' > /dev/null; then
    adb shell input text Mateo
    adb shell input keyevent KEYCODE_ENTER
    typed=1
  fi
  if results | grep -E 'All tests passed!|Some tests failed' > /dev/null || ! adb shell pidof "$package" > /dev/null; then break; fi
done
results
if ! results | grep -F 'All tests passed!' > /dev/null; then
  echo "The release build does not do what the debug one does."
  adb logcat -d -t 300
  exit 1
fi

# The reminder is for half a minute later, and it usually arrives with the app closed. Android can deliver it a bit late:
# up to three quarters of the time that was left. Changing the clock would not help, because it keeps that margin.
adb shell input keyevent KEYCODE_HOME
sleep 1
adb shell am kill "$package"
arrived() { adb shell dumpsys notification --noredact | tr -d '\r' | grep -F 'vence un pago'; }
for _ in $(seq 120); do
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

adb uninstall "$package"
echo "The release build adds a child and reads a receipt, and its reminder arrives."
