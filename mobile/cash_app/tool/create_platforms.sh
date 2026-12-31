#!/bin/sh
# Creates the platform folders, which are not committed, without changing the app's own files.
set -eu
cd "$(dirname "$0")/.."
backup=$(mktemp -d)
cp lib/main.dart pubspec.yaml "$backup"
flutter create . --platforms=android,ios,web --project-name cash_app
cp "$backup/main.dart" lib/main.dart
cp "$backup/pubspec.yaml" pubspec.yaml
# flutter create adds a sample test for its sample app.
rm -f test/widget_test.dart
# Flutter only adds this permission to debug builds, and the app needs it to reach the API.
manifest=android/app/src/main/AndroidManifest.xml
if ! grep -q android.permission.INTERNET "$manifest"; then
  # perl, because sed -i is different on macOS.
  perl -pi -e 's|<application|<uses-permission android:name="android.permission.INTERNET"/>\n    <application|' "$manifest"
fi
grep -q android.permission.INTERNET "$manifest"
# The version for adults has no lock. tool/build_apks.sh says why.
if [ "${CASH_DEVICE_LOCK:-true}" = true ]; then python3 android_lock/install.py; fi
python3 android_reminders/install.py
python3 android_signing/install.py
# Without this, an iPhone does not show a reminder while the app is open.
delegate=ios/Runner/AppDelegate.swift
if ! grep -q UNUserNotificationCenter "$delegate"; then
  perl -pi -e 's|^(\s*)(return super\.application\(application, didFinishLaunching)|$1UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate\n$1$2|; s|^import UIKit$|import UIKit\nimport UserNotifications|' "$delegate"
fi
grep -q 'UNUserNotificationCenter.current().delegate' "$delegate"
# Only a Mac can build for iPhone and iPad. This needs the xcodeproj gem.
if [ "$(uname)" = Darwin ]; then ruby ios_lock/install.rb; fi
python3 app_icon/install.py
python3 tool/set_iphone_texts.py
python3 tool/set_name.py
flutter pub get
