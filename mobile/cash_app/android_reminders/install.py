#!/usr/bin/env python3
"""Adds what flutter_local_notifications needs to the Android folder that `flutter create` makes. Running it twice changes nothing."""
import pathlib
import shutil

here = pathlib.Path(__file__).resolve().parent
app = here.parent / "android/app"

shutil.copytree(here / "res", app / "src/main/res", dirs_exist_ok=True)


def edit(path, marker, *changes):
    text = path.read_text(encoding="utf-8")
    if marker in text:
        return
    for old, new in changes:
        if text.count(old) != 1:
            raise SystemExit(f"Expected one {old!r} in {path}")
        text = text.replace(old, new)
    path.write_text(text, encoding="utf-8")


# The receivers show each reminder, and schedule them again after the phone restarts or the app is updated.
RECEIVERS = """
        <receiver
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"
            android:exported="false" />
        <receiver
            android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver"
            android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON" />
            </intent-filter>
        </receiver>
    </application>"""
edit(
    app / "src/main/AndroidManifest.xml",
    "ScheduledNotificationReceiver",
    ("<application", '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n    <application'),
    ("</application>", RECEIVERS.strip("\n")),
)
edit(
    app / "build.gradle.kts",
    "isCoreLibraryDesugaringEnabled",
    ("compileSdk = flutter.compileSdkVersion", "compileSdk = maxOf(flutter.compileSdkVersion, 37)"),
    ("    compileOptions {\n", "    compileOptions {\n        isCoreLibraryDesugaringEnabled = true\n"),
    (
        'flutter {\n    source = "../.."\n}\n',
        'flutter {\n    source = "../.."\n}\n\ndependencies {\n'
        '    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n',
    ),
)
