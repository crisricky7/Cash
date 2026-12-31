import 'dart:io';

import 'package:cash_app/english.dart';
import 'package:cash_app/language.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/movements.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A call to tr() in the source: its Spanish text and how many values it gets.
typedef _Call = ({String place, String? text, int values});

final _literal = RegExp(r"""\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")""", dotAll: true);

String _unescape(String source) =>
    source.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1] == 'n' ? '\n' : m[1]!);

/// The adjacent literals that start at [at], as one text, and where they end.
(String?, int) _textAt(String code, int at) {
  String? text;
  while (true) {
    final m = _literal.matchAsPrefix(code, at);
    if (m == null) return (text, at);
    text = (text ?? '') + _unescape(m[1] ?? m[2]!);
    at = m.end;
  }
}

/// How many values the list that starts at [at] has.
int _countValues(String code, int at) {
  final start = RegExp(r'\s*,\s*\[').matchAsPrefix(code, at);
  if (start == null) return 0;
  var depth = 0, count = 0;
  var isEmpty = true;
  for (var i = start.end;; i++) {
    final literal = "'\"".contains(code[i]) ? _literal.matchAsPrefix(code, i) : null;
    if (literal != null) {
      // What goes inside a text, such as ${a('x', [1])}, can have quotes and commas of its own.
      isEmpty = false;
      i = _endOfText(code, i);
      continue;
    }
    if (')]}'.contains(code[i])) {
      if (depth == 0) return isEmpty ? count : count + 1;
      depth--;
    } else if ('([{'.contains(code[i])) {
      depth++;
    } else if (code[i] == ',' && depth == 0) {
      if (!isEmpty) count++;
      isEmpty = true;
      continue;
    }
    if (code[i].trim().isNotEmpty) isEmpty = false;
  }
}

/// The position of the quote that closes the text that starts at [at].
int _endOfText(String code, int at) {
  for (var i = at + 1;; i++) {
    if (code[i] == r'\') {
      i++;
    } else if (code[i] == code[at]) {
      return i;
    } else if (code.startsWith(r'${', i)) {
      var depth = 0;
      for (i++;; i++) {
        if ("'\"".contains(code[i])) {
          i = _endOfText(code, i);
        } else if (code[i] == '{') {
          depth++;
        } else if (code[i] == '}' && --depth == 0) {
          break;
        }
      }
    }
  }
}

List<_Call> _calls() => [
      for (final file in Directory('lib').listSync().whereType<File>())
        if (!['language.dart', 'english.dart'].any(file.path.endsWith)) ..._callsIn(file)
    ];

Iterable<_Call> _callsIn(File file) sync* {
  final code = file.readAsStringSync();
  for (final m in RegExp(r'\btr\(').allMatches(code)) {
    final line = '\n'.allMatches(code.substring(0, m.start)).length + 1;
    final (text, end) = _textAt(code, m.end);
    yield (place: '${file.path}:$line', text: text, values: _countValues(code, end));
  }
}

int _gaps(String text) => '{}'.allMatches(text).length;

/// What the server says to a person, with {} where it puts a value.
Iterable<String> _serverMessages() sync* {
  for (final file in Directory('../../backend/src').listSync(recursive: true).whereType<File>()) {
    if (!file.path.endsWith('.cs') || RegExp('/(obj|bin|Migrations)/|ApiDocs|PlainText').hasMatch(file.path)) continue;
    for (final m in RegExp(r'"((?:[^"\\]|\\.)*\.)"').allMatches(file.readAsStringSync())) {
      final text = m[1]!.replaceAll(RegExp(r'\{[^}]*\}'), '{}');
      // Only who installs the server sees the ones about its variables.
      if (RegExp(r'^[A-ZÁÉÍÓÚ].* ').hasMatch(text) && !text.contains('__')) yield text;
    }
  }
}

void main() {
  Future<ProviderContainer> start(Map<String, Object> saved) async {
    SharedPreferences.setMockInitialValues(saved);
    globalPrefs = await SharedPreferences.getInstance();
    final container = ProviderContainer();
    addTearDown(() {
      container.read(languageProvider.notifier).choose(Language.spanish);
      container.dispose();
    });
    return container;
  }

  test('every text of the app is in English', () {
    final calls = _calls();
    expect(calls.length, greaterThan(500), reason: 'The search does not find the texts');
    final problems = {
      for (final call in calls)
        if (call.text == null)
          '${call.place}: tr() needs the text itself, not a variable'
        else if (!english.containsKey(call.text))
          '${call.place}: lib/english.dart does not have "${call.text}"'
        else if (_gaps(call.text!) != call.values)
          '${call.place}: ${_gaps(call.text!)} gaps and ${call.values} values in "${call.text}"',
      for (final text in english.keys.toSet().difference({for (final call in calls) call.text}))
        'lib/english.dart: nothing uses "$text"',
      for (final MapEntry(:key, :value) in {...english, ...englishFilled}.entries)
        if (!_fits(key, value)) 'lib/english.dart: "$value" does not use the values of "$key"',
    };
    expect(problems.join('\n'), isEmpty);
  });

  test('every message of the server is in English', () {
    final messages = _serverMessages().toSet();
    expect(messages.length, greaterThan(50), reason: 'The search does not find the messages');
    expect(
        messages.where((m) => !englishFilled.containsKey(m) && (m.contains('{}') || !english.containsKey(m))).join('\n'),
        isEmpty);
  });

  test('a text that is already filled finds its own translation', () async {
    final container = await start({});
    for (final MapEntry(:key, :value) in englishFilled.entries) {
      if (!key.contains('{}')) continue;
      var (a, b) = (0, 0);
      final spanish = key.replaceAllMapped('{}', (_) => '${++a}');
      final expected = value.replaceAllMapped(RegExp(r'\{(\d?)\}'), (m) => m[1]!.isEmpty ? '${++b}' : m[1]!);
      container.read(languageProvider.notifier).choose(Language.spanish);
      expect(trFilled(spanish), spanish);
      container.read(languageProvider.notifier).choose(Language.english);
      expect(trFilled(spanish), expected);
    }
    expect(trFilled('Ana Demo'), 'Ana Demo');
  });

  test('a name that the app gave is translated inside another text, and correcting it keeps the stored one', () async {
    final container = await start({});
    container.read(languageProvider.notifier).choose(Language.english);
    expect(trFilled('Transferencia: Cuenta Bancaria Principal → Mi banco'), 'Transfer: Main bank account → Mi banco');
    expect(corrected('Efectivo Disponible', 'Cash on hand'), 'Efectivo Disponible');
    expect(corrected('Efectivo Disponible', 'Pocket'), 'Pocket');
    expect(corrected(null, 'Cash on hand'), 'Cash on hand');

    final payment = TxItem(
        id: '1', description: 'Abono a Luis', amount: 5, type: 3, categoryName: 'Transferencia',
        accountName: 'Efectivo Disponible', memberName: 'Ana Demo', date: DateTime(2026, 12, 24));
    for (final text in ['payment to', 'abono', 'cash on']) {
      expect(MovementFilter(text: text).matches(payment), isTrue, reason: text);
    }

    // The server looks in what is stored, so it gets the words in Spanish too.
    const names = ['Mi banco', 'Efectivo Disponible'];
    expect(storedTexts('Payment to', names), {'Abono a'});
    expect(storedTexts('cash on', names), {'Efectivo Disponible'});
    expect(storedTexts('invoice', names), {'Factura'});
    expect(storedTexts('banco', names), isEmpty, reason: 'The same word already finds it');
    container.read(languageProvider.notifier).choose(Language.spanish);
    expect(storedTexts('cash on', names), isEmpty);
  });

  test('the first time, the app takes the language of the device', () async {
    for (final (device, expected) in [
      (const Locale('en', 'US'), Language.english),
      (const Locale('es', 'EC'), Language.spanish),
      (const Locale('de'), Language.spanish),
    ]) {
      final container = await start({});
      await chooseFirstLanguage(device);
      expect(container.read(languageProvider), expected);
    }
  });

  test('whoever already used the app keeps Spanish, and what they choose stays', () async {
    final container = await start({'cash_prod_last_bio_email_v2': 'ana@example.com'});
    await chooseFirstLanguage(const Locale('en'));
    expect(container.read(languageProvider), Language.spanish);
    expect(tr('Hoy'), 'Hoy');

    container.read(languageProvider.notifier).choose(Language.english);
    expect(tr('Hoy'), 'Today');
    final later = ProviderContainer();
    addTearDown(later.dispose);
    expect(later.read(languageProvider), Language.english);
  });
}

/// The translation has the same gaps, in order, or numbered when the order changes.
bool _fits(String spanish, String translated) {
  final gaps = RegExp(r'\{(\d?)\}').allMatches(translated).map((m) => m[1]!).toList();
  final count = _gaps(spanish);
  return gaps.every((g) => g.isEmpty)
      ? gaps.length == count
      : gaps.every((g) => g.isNotEmpty && int.parse(g) >= 1 && int.parse(g) <= count) && gaps.toSet().length == count;
}
