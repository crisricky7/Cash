/// En Android y iPhone la app guarda sus datos aparte, y ningún navegador los borra.
bool get isInBrowserTab => false;

Future<void> keepBrowserData() async {}
