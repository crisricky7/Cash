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

// ============================================================================
// EXPORTACIÓN CSV (RFC 4180)
// ============================================================================
String escapeCsvField(String value) {
  final needsQuotes = value.contains(',') ||
      value.contains('"') ||
      value.contains('\n') ||
      value.contains('\r');
  return needsQuotes ? '"${value.replaceAll('"', '""')}"' : value;
}

String generateTransactionsCsv(List<TxItem> items) {
  final buffer = StringBuffer();
  buffer.writeln(tr(
      'Fecha,Tipo,Categoria,Descripcion,Cuenta_Billetera,Miembro,Monto_USD'));
  for (final t in items) {
    final tipo = switch (t.type) {
      1 => tr('INGRESO'),
      3 => tr('TRANSFERENCIA'),
      _ => tr('GASTO'),
    };
    final fecha = DateFormat('yyyy-MM-dd').format(t.date);
    buffer.writeln(
        '$fecha,$tipo,${escapeCsvField(trFilled(t.categoryName))},${escapeCsvField(trFilled(t.description))},${escapeCsvField(trFilled(t.accountName))},${escapeCsvField(t.memberName)},${t.amount.toStringAsFixed(2)}');
  }
  return buffer.toString();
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

  // Palabras frecuentes y una parte del nombre de la categoría que les corresponde. También los comercios que un
  // banco del Ecuador escribe solo con su nombre. Los supermercados no hacen falta: es lo que queda sin otra pista.
  static const _knownWords = [
    (['honorario', 'cobro', 'abono'], 'honorario'),
    // Antes que "uber", por Uber Eats.
    (['eats', 'pedidosya', 'rappi', 'kfc', 'mcdonald', 'restaurante', 'restaurant'], 'restaurante'),
    ([
      'taxi', 'uber', 'bus', 'gasolina', 'gasoline', 'parking', //
      'didi', 'indrive', 'cabify', 'primax', 'petroecuador', 'terpel', 'mobil',
      'gasolinera', 'combustible', 'peaje', 'parqueadero'
    ], 'transporte'),
    ([
      'luz', 'agua', 'internet', 'plan', 'electricity', 'phone', //
      'electrica', 'cnel', 'eeq', 'centrosur', 'epmaps', 'interagua', 'etapa',
      'cnt', 'claro', 'movistar', 'tuenti', 'netlife', 'xtrim', 'puntonet'
    ], 'servicio'),
    ([
      'farmacia', 'medico', 'medicina', 'pharmacy', 'doctor', 'medicine', //
      'fybeca', 'sanasana', 'medicity', 'clinica', 'hospital', 'dentista'
    ], 'salud'),
    (['colegio', 'escuela', 'universidad', 'school', 'tuition'], 'educa'),
    ([
      'cafe', 'cine', 'almuerzo', 'cena', 'salida', 'pizza', //
      'coffee', 'movie', 'breakfast', 'lunch', 'dinner'
    ], 'restaurante'),
    ([
      'cine', 'salida', 'movie', //
      'netflix', 'spotify', 'disney', 'hbo', 'cinemark', 'supercines', 'multicines'
    ], 'ocio'),
  ];

  static Set<String> _words(String text) =>
      normalizeText(text).split(RegExp(r'[^a-z0-9ñ]+')).toSet();

  static bool _mentions(Set<String> words, List<String> options) =>
      options.any((o) => words.contains(o) || words.contains('${o}s'));

  /// Si los dos textos comparten una palabra que dice algo, como "luz" en "PAGO LUZ" y "Luz de la casa".
  static bool shareWord(String a, String b) {
    const common = {
      'pago', 'pagos', 'mes', 'del', 'los', 'las', 'por', 'con', 'para', //
      'una', 'uno', 'pos', 'casa', 'hogar', 'cuota', 'servicio', //
      'payment', 'bill', 'the', 'for', 'and', 'home', 'house', 'month', 'service'
    };
    final words = _words(a);
    return _words(b).any((w) =>
        w.length > 2 &&
        !common.contains(w) &&
        double.tryParse(w) == null &&
        words.contains(w));
  }

  /// La categoría del [type] que mejor va con el texto. Null si no hay ninguna de ese tipo.
  static CategoryModel? suggestCategory(
      String text, List<CategoryModel> categories, int type) {
    final words = _words(text);
    final options = categories.where((c) => c.type == type).toList();
    CategoryModel? categoryNamed(String part) =>
        options.where((c) => normalizeText(c.name).contains(part)).firstOrNull;

    // Primero, una categoría cuyo nombre comparte una palabra con el texto. Sirve también
    // para las que crea la persona. Después, palabras conocidas.
    CategoryModel? found = options
        .where((c) => _words('${c.name} ${trFilled(c.name)}')
            .any((w) => w.length > 3 && words.contains(w)))
        .firstOrNull;
    if (found == null) {
      for (final (keywords, part) in _knownWords) {
        if (_mentions(words, keywords)) found = categoryNamed(part);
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
    final words = _words(text);
    bool mentions(List<String> options) => _mentions(words, options);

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
