#!/usr/bin/env python3
"""Puts the app's icon in the folders that `flutter create` makes, instead of Flutter's. Running it twice changes nothing.

icon.svg is the drawing. The other files here are the same one in the sizes and formats of each platform.
"""
import json
import pathlib
import shutil

here = pathlib.Path(__file__).resolve().parent
app = here.parent

res = app / "android/app/src/main/res"
# Android makes any other size from this one.
for density in ("mdpi", "hdpi", "xhdpi", "xxhdpi"):
    (res / f"mipmap-{density}/ic_launcher.png").unlink(missing_ok=True)
shutil.copytree(here / "android", res, dirs_exist_ok=True)

icons = app / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
for old in icons.glob("*.png"):
    old.unlink()
shutil.copyfile(here / "ios/icon-1024.png", icons / "icon-1024.png")
# Xcode makes the other sizes from this one.
contents = {
    "images": [{"filename": "icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
    "info": {"author": "xcode", "version": 1},
}
(icons / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n", encoding="utf-8")

shutil.copytree(here / "web", app / "web", dirs_exist_ok=True)
manifest = app / "web/manifest.json"
data = json.loads(manifest.read_text(encoding="utf-8"))
data |= {"background_color": "#FFFFFF", "theme_color": "#FFFFFF"}
manifest.write_text(json.dumps(data, indent=4, ensure_ascii=False) + "\n", encoding="utf-8")
# An iPhone paints transparent corners black, and this one has none.
page = app / "web/index.html"
text = page.read_text(encoding="utf-8")
old, new = 'rel="apple-touch-icon" href="icons/Icon-192.png"', 'rel="apple-touch-icon" href="icons/Icon-maskable-192.png"'
if new not in text:
    if text.count(old) != 1:
        raise SystemExit(f"Expected one {old} in {page}")
    page.write_text(text.replace(old, new), encoding="utf-8")
