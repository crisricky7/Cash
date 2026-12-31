import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'english.dart';
import 'money.dart';
import 'storage.dart';

// ============================================================================
// IDIOMA: LOS TEXTOS SE ESCRIBEN EN ESPAÑOL, Y english.dart TIENE LOS OTROS
// ============================================================================
enum Language {
  spanish('Español', Locale('es')),
  // Con el día antes del mes, como en Ecuador.
  english('English', Locale('en', 'GB'));

  final String label;
  final Locale locale;
  const Language(this.label, this.locale);

  Language get other => this == spanish ? english : spanish;
}

/// También lo leen las pantallas de bloqueo de Android y de iPhone.
const _key = 'cash_language';

Language _current = Language.spanish;

final languageProvider =
    NotifierProvider<LanguageNotifier, Language>(LanguageNotifier.new);

class LanguageNotifier extends Notifier<Language> {
  @override
  Language build() {
    final saved = globalPrefs.getString(_key);
    return _current = Language.values
            .where((l) => l.locale.languageCode == saved)
            .firstOrNull ??
        Language.spanish;
  }

  void choose(Language language) {
    globalPrefs.setString(_key, language.locale.languageCode);
    state = _current = language;
  }
}

/// La primera vez que se abre, la app usa el idioma del dispositivo. Para quien ya la usaba no cambia nada.
Future<void> chooseFirstLanguage(Locale device) async {
  if (globalPrefs.getKeys().isNotEmpty) return;
  final language = Language.values
          .where((l) => l.locale.languageCode == device.languageCode)
          .firstOrNull ??
      Language.spanish;
  await globalPrefs.setString(_key, language.locale.languageCode);
}

/// El texto en el idioma elegido. Cada {} se llena, en orden, con uno de los [values].
String tr(String spanish, [List<Object?> values = const []]) {
  final text = _current == Language.english ? english[spanish] : null;
  return _fill(text ?? spanish, values);
}

/// Como [tr], para un texto que llega completo: lo que responde el servidor, o lo que la app anota con sus propias
/// palabras, como "Abono a Luis". Lo que escribió una persona se queda igual.
String trFilled(String text) => _current == Language.spanish
    ? text
    : _filled[text] ??= _translate(text);

final _filled = <String, String>{};

String _translate(String text) {
  final whole = englishFilled[text] ?? english[text];
  if (whole != null) return whole;
  for (final (pattern, translated) in _patterns) {
    final match = pattern.firstMatch(text);
    if (match != null) {
      return _fill(translated, [
        // El nombre de una cuenta puede ser también uno de los que pone la app.
        for (var i = 1; i <= match.groupCount; i++) trFilled(match[i]!)
      ]);
    }
  }
  return text;
}

/// Lo que está guardado en español sin [wanted], y se muestra con él. El servidor busca en lo guardado.
/// [names] son los nombres de las cuentas y las categorías.
Set<String> storedTexts(String wanted, Iterable<String> names) {
  if (_current == Language.spanish) return const {};
  final text = normalizeText(wanted.trim());
  bool has(String value) => normalizeText(value).contains(text);
  // De "Abono a {}" se busca lo que no cambia.
  String longest(String value) =>
      value.split('{}').reduce((a, b) => b.length > a.length ? b : a).trim();
  return {
    for (final name in names)
      if (has(trFilled(name))) name,
    for (final MapEntry(:key, :value) in englishWritten.entries)
      if (value.split('{}').any(has)) longest(key),
  }..removeWhere(has);
}

/// Lo que se guarda al corregir [stored], que se mostró con [trFilled]. Si la persona no lo cambió, queda como estaba.
String corrected(String? stored, String typed) =>
    stored != null && typed == trFilled(stored) ? stored : typed;

final _patterns = [
  for (final MapEntry(:key, :value) in englishFilled.entries)
    if (key.contains('{}'))
      (RegExp('^${key.split('{}').map(RegExp.escape).join('(.+)')}\$'), value)
];

String _fill(String text, List<Object?> values) {
  if (values.isEmpty) return text;
  var next = 0;
  return text.replaceAllMapped(RegExp(r'\{(\d?)\}'),
      (m) => '${values[m[1]!.isEmpty ? next++ : int.parse(m[1]!) - 1]}');
}
