#!/usr/bin/env python3
"""Adds the device lock to the Android folder that `flutter create` makes. Running it twice changes nothing."""
import pathlib
import re
import shutil

here = pathlib.Path(__file__).resolve().parent
main = here.parent / "android/app/src/main"

for source in (here / "kotlin").glob("*.kt"):
    target = main / "kotlin/com/crisricky7/cash/lock" / source.name
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)
shutil.copytree(here / "res", main / "res", dirs_exist_ok=True)

activity = next((main / "kotlin").rglob("MainActivity.kt"))
package = re.search(r"^package .+$", activity.read_text(), re.M).group()
activity.write_text(f"""{package}

import com.crisricky7.cash.lock.LockChannel
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {{
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        LockChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
    }}
}}
""")

COMPONENTS = """
        <activity
            android:name="com.crisricky7.cash.lock.BlockActivity"
            android:excludeFromRecents="true"
            android:exported="false"
            android:launchMode="singleTask"
            android:taskAffinity="com.crisricky7.cash.lock"
            android:theme="@android:style/Theme.DeviceDefault.NoActionBar" />
        <service
            android:name="com.crisricky7.cash.lock.LockService"
            android:exported="false"
            android:label="@string/cash_lock_label"
            android:permission="android.permission.BIND_ACCESSIBILITY_SERVICE">
            <intent-filter>
                <action android:name="android.accessibilityservice.AccessibilityService" />
            </intent-filter>
            <meta-data
                android:name="android.accessibilityservice"
                android:resource="@xml/cash_lock_service" />
        </service>
    </application>"""
# What the lock may look up: the apps that open from the home screen, and the ones it must never or always protect.
QUERIES = """<queries>
        <intent>
            <action android:name="android.intent.action.MAIN" />
        </intent>
        <intent>
            <action android:name="android.intent.action.DELETE" />
            <data android:scheme="package" />
        </intent>
        <intent>
            <action android:name="android.settings.SETTINGS" />
        </intent>
        <intent>
            <action android:name="android.settings.ACCESSIBILITY_SETTINGS" />
        </intent>
        <intent>
            <action android:name="android.view.InputMethod" />
        </intent>"""

manifest = main / "AndroidManifest.xml"
text = manifest.read_text()
if "LockService" not in text:
    for old, new in (("</application>", COMPONENTS.strip("\n")), ("<queries>", QUERIES)):
        if text.count(old) != 1:
            raise SystemExit(f"Expected one {old} in {manifest}")
        text = text.replace(old, new)
    manifest.write_text(text)
