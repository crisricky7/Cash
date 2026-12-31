import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('matchMedia')
external JSObject _matchMedia(JSString query);

@JS('navigator.storage')
external JSObject? get _storage;

/// Si está en una pestaña, y no abierta como app desde la pantalla de inicio.
bool get isInBrowserTab {
  final media = _matchMedia('(display-mode: standalone)'.toJS);
  return !media.getProperty<JSBoolean>('matches'.toJS).toDart;
}

/// Pide al navegador que no borre lo guardado cuando le falte espacio. Firefox le pregunta a la persona, y los demás
/// deciden solos.
Future<void> keepBrowserData() async {
  try {
    await _storage?.callMethod<JSPromise>('persist'.toJS).toDart;
  } catch (_) {
    // Un navegador antiguo no sabe hacerlo.
  }
}
