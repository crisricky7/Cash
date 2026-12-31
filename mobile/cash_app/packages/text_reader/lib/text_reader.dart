import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Un renglón de una foto.
class ReadLine {
  final String text;

  /// Sus esquinas en píxeles: el comienzo y el final por arriba, y el final y el comienzo por abajo.
  final List<Offset> corners;
  const ReadLine(this.text, this.corners);
}

const _channel = MethodChannel('text_reader');

/// La web no tiene un lector propio.
bool get canReadText =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Lo que dice la foto guardada en [path]. La lee el propio teléfono, sin conexión.
/// Lanza [PlatformException] si no es una imagen.
Future<List<ReadLine>> readText(String path) async {
  final lines = await _channel.invokeListMethod<Map>('read', {'path': path});
  return [
    for (final line in lines!)
      ReadLine(line['text'], [
        for (var i = 0; i < 8; i += 2)
          Offset((line['corners'][i] as num).toDouble(),
              (line['corners'][i + 1] as num).toDouble()),
      ])
  ];
}
