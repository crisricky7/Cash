#!/bin/bash
# The device lock on a running emulator: opens other apps and checks which one is on the screen.
set -euo pipefail
cd "$(dirname "$0")/.."
screens=build/android-screens
mkdir -p "$screens"
package=$(sed -n 's/.*applicationId = "\(.*\)".*/\1/p' android/app/build.gradle.kts)
settings=com.android.settings
# An ordinary app that comes with the emulator and is not a phone, a keyboard or a home screen.
other=$(adb shell pm list packages | tr -d '\r' | sed 's/package://' | grep -xE 'com.android.chrome|com.google.android.deskclock|com.google.android.calendar|com.android.camera2' | head -1)
echo "Ordinary app: $other"

adb logcat -c
flutter test integration_test/lock_test.dart &
test=$!
trap 'kill $test 2>/dev/null || true' EXIT

phase() {
  for _ in $(seq 600); do
    # Without -q: closing the pipe early would make adb fail, and with it the whole condition.
    if adb logcat -d -s flutter | grep "CASH_LOCK_PHASE $1" > /dev/null; then echo "Phase: $1"; return; fi
    if ! kill -0 "$test" 2>/dev/null; then echo "The test ended before: $1"; exit 1; fi
    sleep 1
  done
  echo "Timed out before: $1"; exit 1
}
top() { adb shell dumpsys activity activities | tr -d '\r' | grep -m1 -E 'topResumedActivity|mResumedActivity' || true; }
# expect_top <text> <seconds> <screenshot>
expect_top() {
  for _ in $(seq "$2"); do
    if top | grep -F "$1" > /dev/null; then echo "On screen: $1"; adb exec-out screencap -p > "$screens/$3.png"; return; fi
    sleep 1
  done
  echo "Expected $1, but found: $(top)"
  adb exec-out screencap -p > "$screens/$3-failed.png"
  adb logcat -d -t 200
  exit 1
}
open_app() { adb shell monkey -p "$1" -c android.intent.category.LAUNCHER 1 > /dev/null; }

phase waiting-permission
adb shell settings put secure enabled_accessibility_services "$package/com.crisricky7.cash.lock.LockService"
adb shell settings put secure accessibility_enabled 1

phase no-minutes
open_app "$other"
expect_top BlockActivity 15 lock-app
adb shell am start -a android.settings.SETTINGS > /dev/null
sleep 2
expect_top BlockActivity 15 lock-settings
adb shell input keyevent KEYCODE_BACK
sleep 2
if top | grep -F "$settings" > /dev/null; then echo "Going back opened the settings"; exit 1; fi

phase using-minutes
open_app "$other"
expect_top "$other" 15 lock-using
sleep 4
expect_top "$other" 1 lock-still-using
# Nobody touches anything: the time runs out while the app is open.
expect_top BlockActivity 45 lock-time-over

phase off
open_app "$other"
sleep 3
expect_top "$other" 10 lock-off
wait "$test"
trap - EXIT
