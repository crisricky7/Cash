import 'package:intl/intl.dart';

import 'language.dart';
import 'models.dart';

// ============================================================================
// MONTOS Y MOVIMIENTOS
// ============================================================================
/// Un monto como se lee en toda la app: $1,234.50.
final currency = NumberFormat.currency(symbol: '\$', decimalDigits: 2);

/// En minúsculas y sin tildes, para comparar textos.
String normalizeText(String text) {
  const accents = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u'};
  return text.toLowerCase().split('').map((c) => accents[c] ?? c).join();
}

/// Lee montos como "8.50", "8,50", "1,200.50" o "1.200,50". Devuelve null si no es un número.
double? parseAmount(String raw) {
  var text = raw.replaceAll(RegExp(r'[\s\$]'), '');
  final lastSeparator = text.lastIndexOf(RegExp(r'[.,]'));
  if (lastSeparator >= 0) {
    final decimals = text.length - lastSeparator - 1;
    final separators = RegExp(r'[.,]').allMatches(text).map((m) => m.group(0));
    // "1.200" son mil doscientos. "1.200,50" y "0.125" usan el último separador como decimal.
    final isThousands = decimals == 3 &&
        separators.toSet().length == 1 &&
        !RegExp(r'^-?0*[.,]').hasMatch(text);
    final whole = text.substring(0, lastSeparator).replaceAll(RegExp(r'[.,]'), '');
    final rest = text.substring(lastSeparator + 1);
    text = isThousands ? '$whole$rest' : '$whole.$rest';
  }
  return double.tryParse(text);
}

List<TxItem> transactionsInMonth(List<TxItem> items, DateTime month) => items
    .where((t) => t.date.year == month.year && t.date.month == month.month)
    .toList();

/// Aplica un movimiento a los saldos, o lo deshace con [revert].
List<AccountModel> applyMovement(List<AccountModel> accounts, TxItem tx,
    {bool revert = false}) {
  final sign = revert ? -1 : 1;
  return accounts.map((acc) {
    var delta = 0.0;
    if (acc.name == tx.accountName) {
      delta += tx.type == 1 ? tx.amount : -tx.amount;
    }
    if (tx.type == 3 && acc.name == tx.destinationAccountName) {
      delta += tx.amount;
    }
    if (delta == 0) return acc;
    return acc.copyWith(
        balance: ((acc.balance + sign * delta) * 100).round() / 100);
  }).toList();
}

/// Los movimientos se vinculan a la cuenta por nombre, así que un cambio de nombre debe llegar a ellos.
List<TxItem> renameAccountInTransactions(
        List<TxItem> items, String oldName, String newName) =>
    items
        .map((t) => t.copyWith(
              accountName: t.accountName == oldName ? newName : null,
              destinationAccountName:
                  t.destinationAccountName == oldName ? newName : null,
            ))
        .toList();

/// Los movimientos y pagos fijos se vinculan a la categoría por nombre.
List<TxItem> renameCategoryInTransactions(
        List<TxItem> items, String oldName, String newName) =>
    items
        .map((t) => t.type != 3 && t.categoryName == oldName
            ? t.copyWith(categoryName: newName)
            : t)
        .toList();

/// Palabras frecuentes, y los comercios que un banco del Ecuador escribe solo con su nombre. Sin tildes y en singular.
abstract final class KnownWords {
  static const delivery = ['eats', 'pedidosya', 'rappi', 'kfc', 'mcdonald', 'restaurante', 'restaurant'];
  static const transport = [
    'taxi', 'uber', 'bus', 'gasolina', 'gasoline', 'parking', //
    'didi', 'indrive', 'cabify', 'primax', 'petroecuador', 'terpel', 'mobil',
    'gasolinera', 'combustible', 'peaje', 'parqueadero'
  ];
  static const utilities = [
    'luz', 'agua', 'gas', 'electricity', //
    'electrica', 'cnel', 'eeq', 'centrosur', 'epmaps', 'interagua', 'etapa'
  ];
  static const internet = ['internet', 'cnt', 'netlife', 'xtrim', 'puntonet'];
  static const phone = ['plan', 'phone', 'claro', 'movistar', 'tuenti'];
  static const health = [
    'farmacia', 'medico', 'medicina', 'pharmacy', 'doctor', 'medicine', //
    'fybeca', 'sanasana', 'medicity', 'clinica', 'hospital', 'dentista'
  ];
  static const school = ['colegio', 'escuela', 'universidad', 'school', 'tuition'];
  static const meals = ['cafe', 'almuerzo', 'cena', 'pizza', 'coffee', 'breakfast', 'lunch', 'dinner'];
  static const cinema = ['cine', 'movie', 'cinemark', 'supercines', 'multicines'];
  static const streaming = ['netflix', 'spotify', 'disney', 'hbo'];
}

// ============================================================================
// MOTOR INTELIGENTE DE LENGUAJE NATURAL (REGISTRO EN 3 SEGUNDOS)
// ============================================================================
class SmartInputParser {
  // Con varios números gana el que lleva \$, luego el que tiene decimales y luego el último:
  // en "Internet 2 meses 45" el monto es 45.
  static RegExpMatch? _findAmount(String text) {
    final numbers = RegExp(r'\d+(?:[.,]\d+)*').allMatches(text).toList();
    if (numbers.isEmpty) return null;
    return numbers
            .where((m) => text.substring(0, m.start).trimRight().endsWith('\$'))
            .firstOrNull ??
        numbers.where((m) => m.group(0)!.contains(RegExp(r'[.,]'))).firstOrNull ??
        numbers.last;
  }

  // Cada lista de palabras con una parte del nombre de la categoría que les corresponde. Los supermercados no hacen
  // falta: es lo que queda sin otra pista.
  static const _knownWords = [
    (['honorario', 'cobro', 'abono'], 'honorario'),
    // Antes que "uber", por Uber Eats.
    (KnownWords.delivery, 'restaurante'),
    (KnownWords.transport, 'transporte'),
    ([...KnownWords.utilities, ...KnownWords.internet, ...KnownWords.phone], 'servicio'),
    (KnownWords.health, 'salud'),
    (KnownWords.school, 'educa'),
    (KnownWords.meals, 'restaurante'),
    ([...KnownWords.cinema, ...KnownWords.streaming, 'salida'], 'ocio'),
    ([...KnownWords.cinema, 'salida'], 'restaurante'),
  ];

  static Set<String> wordsOf(String text) =>
      normalizeText(text).split(RegExp(r'[^a-z0-9ñ]+')).toSet();

  /// Si [words] tiene una de las [options], también en plural.
  static bool mentions(Set<String> words, List<String> options) =>
      options.any((o) => words.contains(o) || words.contains('${o}s'));

  /// Si los dos textos comparten una palabra que dice algo, como "luz" en "PAGO LUZ" y "Luz de la casa".
  static bool shareWord(String a, String b) {
    const common = {
      'pago', 'pagos', 'mes', 'del', 'los', 'las', 'por', 'con', 'para', //
      'una', 'uno', 'pos', 'casa', 'hogar', 'cuota', 'servicio', //
      'payment', 'bill', 'the', 'for', 'and', 'home', 'house', 'month', 'service'
    };
    final words = wordsOf(a);
    return wordsOf(b).any((w) =>
        w.length > 2 &&
        !common.contains(w) &&
        double.tryParse(w) == null &&
        words.contains(w));
  }

  /// La categoría del [type] que mejor va con el texto. Null si no hay ninguna de ese tipo.
  static CategoryModel? suggestCategory(
      String text, List<CategoryModel> categories, int type) {
    final words = wordsOf(text);
    final options = categories.where((c) => c.type == type).toList();
    CategoryModel? categoryNamed(String part) =>
        options.where((c) => normalizeText(c.name).contains(part)).firstOrNull;

    // Primero, una categoría cuyo nombre comparte una palabra con el texto. Sirve también
    // para las que crea la persona. Después, palabras conocidas.
    CategoryModel? found = options
        .where((c) => wordsOf('${c.name} ${trFilled(c.name)}')
            .any((w) => w.length > 3 && words.contains(w)))
        .firstOrNull;
    if (found == null) {
      for (final (keywords, part) in _knownWords) {
        if (mentions(words, keywords)) found = categoryNamed(part);
        if (found != null) break;
      }
    }
    return found ??
        categoryNamed(type == 1 ? 'sueldo' : 'aliment') ??
        options.firstOrNull;
  }

  static ({
    double amount,
    String description,
    String category,
    String accountName,
    int type,
  })? parse(String rawText, List<AccountModel> accounts, List<CategoryModel> categories) {
    final text = rawText.trim();
    if (text.isEmpty || accounts.isEmpty) return null;

    final match = _findAmount(text);
    if (match == null) return null;
    final amount = parseAmount(match.group(0)!) ?? 0.0;
    if (amount <= 0) return null;

    final cleanWords = text
        .replaceRange(match.start, match.end, '')
        .replaceAll('\$', '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final lower = normalizeText(text);
    final words = wordsOf(text);
    bool mentions(List<String> options) =>
        SmartInputParser.mentions(words, options);

    final isIncome = mentions([
      'sueldo', 'ingreso', 'abono', 'cobro', 'salario', 'honorario', //
      'salary', 'income', 'paycheck'
    ]);

    // Buscar si el texto menciona el nombre de alguna cuenta creada por el usuario
    final named = accounts
        .where((a) => [a.name, trFilled(a.name)]
            .any((name) => lower.contains(normalizeText(name))))
        .firstOrNull;
    String selectedAccount = (named ?? accounts.first).name;
    if (named == null) {
      if (mentions(['deuna', 'payphone', 'billetera', 'wallet', 'qr'])) {
        final wallet = accounts.where((a) => a.type == 'Billetera Digital').firstOrNull;
        if (wallet != null) selectedAccount = wallet.name;
      } else if (mentions(['efectivo', 'caja', 'cash'])) {
        final cash = accounts.where((a) => a.type == 'Efectivo').firstOrNull;
        if (cash != null) selectedAccount = cash.name;
      }
    }

    final found = suggestCategory(text, categories, isIncome ? 1 : 2);
    final category = found?.name ?? (isIncome ? 'Ingresos' : 'General');

    final finalDesc = cleanWords.isEmpty
        ? (isIncome ? 'Ingreso registrado' : category)
        : '${cleanWords[0].toUpperCase()}${cleanWords.substring(1)}';

    return (
      amount: amount,
      description: finalDesc,
      category: category,
      accountName: selectedAccount,
      type: isIncome ? 1 : 2,
    );
  }
}

/// Datos de una factura electrónica del SRI. Lo que no está en el XML queda en null.
class SriInvoice {
  final String? merchant;
  final double? total;
  final double? iva;
  final DateTime? date;
  const SriInvoice({this.merchant, this.total, this.iva, this.date});

  static SriInvoice parse(String xml) {
    // El XML autorizado puede traer la factura con los signos < y > escapados.
    final text = xml.contains('&lt;importeTotal')
        ? xml.replaceAll('&lt;', '<').replaceAll('&gt;', '>')
        : xml;
    String? tag(String name, String source) =>
        RegExp('<$name>(.*?)</$name>', caseSensitive: false, dotAll: true)
            .firstMatch(source)
            ?.group(1)
            ?.trim();

    double? iva;
    for (final tax in RegExp(r'<totalImpuesto>(.*?)</totalImpuesto>',
            caseSensitive: false, dotAll: true)
        .allMatches(text)) {
      // En las tablas del SRI, el código 2 es el IVA.
      if (tag('codigo', tax.group(1)!) != '2') continue;
      final value = double.tryParse(tag('valor', tax.group(1)!) ?? '');
      if (value != null) iva = (iva ?? 0) + value;
    }
    final day = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$')
        .firstMatch(tag('fechaEmision', text) ?? '');
    return SriInvoice(
      merchant: tag('razonSocial', text)
          ?.replaceAll('&quot;', '"')
          .replaceAll('&apos;', "'")
          .replaceAll('&amp;', '&'),
      total: double.tryParse(tag('importeTotal', text) ?? ''),
      iva: iva,
      date: day == null
          ? null
          : DateTime(int.parse(day[3]!), int.parse(day[2]!), int.parse(day[1]!)),
    );
  }
}
