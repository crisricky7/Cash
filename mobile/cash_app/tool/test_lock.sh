#!/bin/bash
# The device lock on a running emulator: opens other apps and checks which one is on the screen.
set -euo pipefail
cd "$(dirname "$0")/.."
screens=build/android-screens
mkdir -p "$screens"
package=$(sed -n 's/.*applicationId = "\(.*\)".*/\1/p' android/app/build.gradle.kts)
settings=com.android.settings
# An ordinary app that comes with the emulator, is not a phone, a keyboard or a home screen, and asks nothing when it opens.
installed=$(adb shell pm list packages | tr -d '\r' | sed 's/package://')
other=""
for app in com.android.deskclock com.google.android.deskclock com.android.contacts com.android.gallery3d com.android.camera2; do
  if grep -xF "$app" <<< "$installed" > /dev/null; then other=$app; break; fi
done
echo "Ordinary app: ${other:?None of the expected apps is installed: $installed}"
adb shell pm grant "$other" android.permission.POST_NOTIFICATIONS 2> /dev/null || true

# The test answers as the household's server, without https. Only this debug build may talk to it.
debug=android/app/src/debug/AndroidManifest.xml
grep usesCleartextTraffic "$debug" > /dev/null ||
  sed -i 's|</manifest>|    <application android:usesCleartextTraffic="true"/>\n</manifest>|' "$debug"

adb logcat -c
# What the test prints does not reach the device's log, and the reporter for GitHub holds it until the end.
log=build/lock-test.log
flutter test -r expanded integration_test/lock_test.dart > "$log" 2>&1 &
test=$!
trap 'kill $test 2>/dev/null || true' EXIT

phase() {
  for _ in $(seq 600); do
    if grep "CASH_LOCK_PHASE $1" "$log" > /dev/null; then echo "Phase: $1"; return; fi
    if ! kill -0 "$test" 2>/dev/null; then echo "The test ended before: $1"; cat "$log"; exit 1; fi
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

phase remote-using
open_app "$other"
expect_top "$other" 15 lock-remote-using
phase remote-stop
expect_top BlockActivity 40 lock-remote-stop
phase remote-start
open_app "$other"
# The lock shows at first, asks the server and closes by itself.
sleep 8
expect_top "$other" 5 lock-remote-start

phase off
open_app "$other"
sleep 3
expect_top "$other" 10 lock-off
wait "$test" || { cat "$log"; exit 1; }
echo "The lock works."
trap - EXIT
