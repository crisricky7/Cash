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
python3 android_lock/install.py
python3 android_reminders/install.py
# Only a Mac can build for iPhone and iPad. This needs the xcodeproj gem.
if [ "$(uname)" = Darwin ]; then ruby ios_lock/install.rb; fi
python3 tool/set_name.py
flutter pub get
