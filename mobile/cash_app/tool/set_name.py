#!/usr/bin/env python3
"""Puts the name from lib/app_name.dart in the folders that `flutter create` makes. Running it twice changes nothing."""
import json
import pathlib
import re

app = pathlib.Path(__file__).resolve().parent.parent
NAME = re.search(r"^const appName = '([^'&<>\"\\]+)';$", (app / "lib/app_name.dart").read_text(encoding="utf-8"), re.M).group(1)
DESCRIPTION = "Control de gastos personal y familiar"


def replace(path, *changes):
    text = (app / path).read_text(encoding="utf-8")
    for pattern, new in changes:
        text, count = re.subn(pattern, lambda match: match[1] + new + match[2], text)
        if count != 1:
            raise SystemExit(f"Expected one {pattern} in {path}, found {count}")
    (app / path).write_text(text, encoding="utf-8")


replace("android/app/src/main/AndroidManifest.xml", (r'(<application\s[^>]*?android:label=")[^"]*(")', NAME))
if (app / "android/app/src/main/res/values/cash_lock.xml").exists():
    replace("android/app/src/main/res/values/cash_lock.xml", (r'(name="cash_lock_label">)[^:]*(:)', NAME))
replace(
    "ios/Runner/Info.plist",
    (r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)", NAME),
    (r"(<key>CFBundleName</key>\s*<string>)[^<]*(</string>)", NAME),
)
if (app / "ios/Lock").exists():
    replace("ios/Lock/monitor/Info.plist", (r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)", NAME))
replace(
    "web/index.html",
    (r"(<title>)[^<]*(</title>)", NAME),
    (r'(name="apple-mobile-web-app-title" content=")[^"]*(")', NAME),
    (r'(name="description" content=")[^"]*(")', DESCRIPTION),
)
manifest = app / "web/manifest.json"
data = json.loads(manifest.read_text(encoding="utf-8"))
data |= {"name": NAME, "short_name": NAME, "description": DESCRIPTION}
manifest.write_text(json.dumps(data, indent=4, ensure_ascii=False) + "\n", encoding="utf-8")
