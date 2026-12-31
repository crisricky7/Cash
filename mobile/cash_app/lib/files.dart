import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import 'api_client.dart';
import 'language.dart';

/// Las pruebas los cambian, porque no tienen a dónde guardar.
final saveTextFileProvider = Provider((_) => saveTextFile);
final saveFileProvider = Provider((_) => saveFile);

Future<bool> saveTextFile(
        BuildContext button, String name, String text, String mimeType) =>
    saveFile(button, name, utf8.encode(text), mimeType);

/// Guarda [bytes] en un archivo: la web lo descarga, y un teléfono pregunta a dónde enviarlo.
/// [button] es de donde sale: un iPad muestra las opciones a su lado.
/// Devuelve false si la persona cerró las opciones sin elegir ninguna.
Future<bool> saveFile(
    BuildContext button, String name, Uint8List bytes, String mimeType) async {
  final box = button.findRenderObject() as RenderBox?;
  final file = XFile.fromData(bytes, name: name, mimeType: mimeType);
  try {
    if (kIsWeb) {
      await file.saveTo(name);
      return true;
    }
    final result = await SharePlus.instance.share(ShareParams(
        files: [file],
        fileNameOverrides: [name],
        sharePositionOrigin:
            box == null ? null : box.localToGlobal(Offset.zero) & box.size));
    return result.status != ShareResultStatus.dismissed;
  } catch (_) {
    throw CashActionException(tr('No se pudo guardar el archivo.'));
  }
}
