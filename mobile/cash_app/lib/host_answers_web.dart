import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('fetch')
external JSPromise _fetch(JSString url, JSObject options);

/// El navegador oculta las respuestas que llegan sin permiso (CORS), y así son las de un servidor apagado.
/// Preguntar sin leer la respuesta permite distinguir eso de no tener conexión.
Future<bool> hostAnswers(String url) async {
  final options = JSObject();
  options['mode'] = 'no-cors'.toJS;
  options['cache'] = 'no-store'.toJS;
  try {
    await _fetch(url.toJS, options).toDart;
    return true;
  } catch (_) {
    return false;
  }
}
