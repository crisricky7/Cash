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
  sed -i 's|<application|<uses-permission android:name="android.permission.INTERNET"/>\n    <application|' "$manifest"
fi
grep -q android.permission.INTERNET "$manifest"
python3 android_lock/install.py
flutter pub get
