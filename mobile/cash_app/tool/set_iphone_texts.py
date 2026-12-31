#!/usr/bin/env python3
"""Adds the texts that iOS shows for the app, in Spanish and English. Running it twice changes nothing."""
import pathlib
import plistlib

plist = pathlib.Path(__file__).resolve().parent.parent / "ios/Runner/Info.plist"
data = plistlib.loads(plist.read_bytes())
data |= {
    # The windows that belong to iOS, such as the list of photos, open in one of these.
    "CFBundleLocalizations": ["es", "en"],
    # One text for both languages: the app has its own setting, and iOS would only follow the language of the phone.
    "NSCameraUsageDescription": "Para leer el total de una factura en una foto. La foto no se guarda ni se envía."
    " / To read the total of an invoice from a photo. The photo is not saved or sent.",
    "NSPhotoLibraryUsageDescription": "Para leer el total de una factura en una foto que ya tomaste. La foto no se envía."
    " / To read the total of an invoice from a photo that you already took. The photo is not sent.",
}
plist.write_bytes(plistlib.dumps(data, sort_keys=False))
