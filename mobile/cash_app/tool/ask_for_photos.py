#!/usr/bin/env python3
"""Adds what an iPhone shows when the app asks for the camera and the photos. Running it twice changes nothing."""
import pathlib
import plistlib

plist = pathlib.Path(__file__).resolve().parent.parent / "ios/Runner/Info.plist"
data = plistlib.loads(plist.read_bytes())
data |= {
    "NSCameraUsageDescription": "Para leer el total de una factura en una foto. La foto no se guarda ni se envía.",
    "NSPhotoLibraryUsageDescription": "Para leer el total de una factura en una foto que ya tomaste. La foto no se envía.",
}
plist.write_bytes(plistlib.dumps(data, sort_keys=False))
