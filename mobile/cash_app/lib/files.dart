import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'api_client.dart';
import 'language.dart';

/// Guarda [text] en un archivo: la web lo descarga, y un teléfono pregunta a dónde enviarlo.
/// [button] es de donde sale: un iPad muestra las opciones a su lado.
Future<void> saveTextFile(
    BuildContext button, String name, String text, String mimeType) async {
  final box = button.findRenderObject() as RenderBox?;
  final file =
      XFile.fromData(utf8.encode(text), name: name, mimeType: mimeType);
  try {
    if (kIsWeb) {
      await file.saveTo(name);
    } else {
      await SharePlus.instance.share(ShareParams(
          files: [file],
          fileNameOverrides: [name],
          sharePositionOrigin:
              box == null ? null : box.localToGlobal(Offset.zero) & box.size));
    }
  } catch (_) {
    throw CashActionException(tr('No se pudo guardar el archivo.'));
  }
}
