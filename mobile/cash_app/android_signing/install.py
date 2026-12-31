#!/usr/bin/env python3
"""Gives the app its own id, and signs release builds with the key in CASH_KEYSTORE, in the Android folder that `flutter create` makes.
Running it twice changes nothing.

Android only installs a new version over the old one when both have the same id and signature. Without CASH_KEYSTORE,
the build keeps the debug key, which is different on each machine.
"""
import pathlib
import re

gradle = pathlib.Path(__file__).resolve().parent.parent / "android/app/build.gradle.kts"

# With another id, Android would install the next version as a separate app, without the data of the installed one.
APP_ID = "io.github.crisricky7.cash"

CONFIG = """    signingConfigs {
        System.getenv("CASH_KEYSTORE")?.takeIf { it.isNotEmpty() }?.let { keystore ->
            create("casmy") {
                storeFile = file(keystore)
                storeType = "PKCS12"
                storePassword = System.getenv("CASH_KEYSTORE_PASSWORD")
                keyAlias = "casmy"
                keyPassword = System.getenv("CASH_KEYSTORE_PASSWORD")
            }
        }
    }

    buildTypes {
"""

text = gradle.read_text(encoding="utf-8")
text, count = re.subn(r'(?<=applicationId = ")[^"]+', APP_ID, text)
if count != 1:
    raise SystemExit(f"Expected one applicationId in {gradle}")
if "CASH_KEYSTORE" not in text:
    for old, new in (
        ("    buildTypes {\n", CONFIG),
        (
            'signingConfig = signingConfigs.getByName("debug")',
            'signingConfig = signingConfigs.findByName("casmy") ?: signingConfigs.getByName("debug")',
        ),
    ):
        if text.count(old) != 1:
            raise SystemExit(f"Expected one {old!r} in {gradle}")
        text = text.replace(old, new)
gradle.write_text(text, encoding="utf-8")
