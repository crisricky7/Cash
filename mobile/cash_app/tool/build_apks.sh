#!/bin/sh
# Builds the two APKs in build/apk. The arguments go to `flutter build apk`. It creates the android folder again.
#
# casmy.apk is for adults. casmy-ninos.apk is for a child's device: it adds the lock, which needs the accessibility
# permission. Play Protect can block an app that declares that permission when it comes from a browser, so the first one
# does not have it: https://developers.google.com/android/play-protect/warning-dev-guidance
# Both have the same id and signature, so one installs over the other and keeps its data.
set -eu
cd "$(dirname "$0")/.."
aapt2=$(ls "$ANDROID_HOME"/build-tools/*/aapt2 | sort -V | tail -1)
sensitive='BIND_ACCESSIBILITY_SERVICE|BIND_NOTIFICATION_LISTENER_SERVICE|READ_SMS|RECEIVE_SMS'
mkdir -p build/apk

build() {
  apk=build/apk/$1
  lock=$2
  shift 2
  rm -rf android
  CASH_DEVICE_LOCK=$lock tool/create_platforms.sh
  flutter build apk --release --dart-define=CASH_DEVICE_LOCK="$lock" "$@"
  mv build/app/outputs/flutter-apk/app-release.apk "$apk"
  "$aapt2" dump xmltree --file AndroidManifest.xml "$apk" > build/apk/manifest.txt
  found=$(grep -oE "$sensitive" build/apk/manifest.txt | sort -u | tr '\n' ' ')
  rm build/apk/manifest.txt
  echo "$apk: ${found:-no sensitive permissions}"
}

build casmy.apk false "$@"
if [ -n "$found" ]; then
  echo "Play Protect can block this APK."
  exit 1
fi
build casmy-ninos.apk true "$@"
if [ "$found" != "BIND_ACCESSIBILITY_SERVICE " ]; then
  echo "This APK should have the lock, and no other sensitive permission."
  exit 1
fi
