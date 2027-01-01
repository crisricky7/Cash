import 'dart:convert';
import 'dart:typed_data';

import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'spreadsheet.dart';

// ============================================================================
// ESTADO DE CUENTA DEL BANCO (EXCEL, CSV O FILAS COPIADAS)
// ============================================================================
class StatementRow {
  final DateTime date;
  final String description;
  final double amount; // Negativo si salió dinero
  const StatementRow(this.date, this.description, this.amount);

  /// Un gasto como ingreso, o al revés.
  StatementRow get swapped => StatementRow(date, description, -amount);
}

class BankStatement {
  final List<StatementRow> rows;
  final double? balance; // El saldo del movimiento más reciente
  final int skipped; // Filas con datos que no se pudieron leer
  final bool canSwap; // Ninguna columna dice con palabras qué es gasto y qué es ingreso
  final bool isUnclear; // Tampoco lo dice el signo, y quedó como gasto
  const BankStatement(this.rows,
      {this.balance,
      this.skipped = 0,
      this.canSwap = false,
      this.isUnclear = false});

  BankStatement get swapped =>
      BankStatement([for (final r in rows) r.swapped],
          balance: balance, skipped: skipped, canSwap: canSwap);

  /// Lee el archivo del banco. Lanza [FormatException] con un texto para la persona.
  static BankStatement read(Uint8List bytes) {
    if (readSpreadsheet(bytes) case (final sheets, :final from1904)?) {
      return _find(sheets, from1904 ? 1462 : 0);
    }
    String text;
    if (bytes.length > 1 && bytes[0] == 0xff && bytes[1] == 0xfe) {
      // El "Texto Unicode" de Excel usa dos bytes por letra.
      final data = ByteData.sublistView(bytes);
      text = String.fromCharCodes([
        for (var i = 0; i + 1 < bytes.length; i += 2)
          data.getUint16(i, Endian.little)
      ]);
    } else {
      try {
        text = utf8.decode(bytes);
      } on FormatException {
        text = latin1.decode(bytes);
      }
    }
    if (text.startsWith('%PDF')) {
      throw FormatException(
          tr('Es un PDF. En la página de tu banco, descarga los movimientos en Excel, CSV o texto.'));
    }
    return parse(text);
  }

  /// Lee las filas copiadas de Excel, o el texto de un archivo.
  static BankStatement parse(String text) => _find(switch (readHtmlTables(text)) {
        final table? => [table],
        null => [';', '\t', ',', '|']
            .map((separator) => _split(text.replaceFirst('\ufeff', ''), separator)),
      });

  /// Reconoce las columnas por su título, en español o en inglés, porque cada banco usa su propio orden.
  static BankStatement _find(Iterable<Sheet> tables, [int daysLate = 0]) {
    for (final table in tables) {
      for (final (i, row) in table.indexed) {
        final columns = _Columns.find(row);
        if (columns != null) {
          return _read(table.sublist(i + 1), columns, daysLate);
        }
      }
    }
    throw FormatException(
        tr('No encontré los títulos de las columnas. Hace falta una fila con "Fecha" y con "Valor", "Monto" o "Débito" y "Crédito".'));
  }

  static BankStatement _read(Sheet table, _Columns columns, int daysLate) {
    final monthFirst = _isMonthFirst(table, columns.date);
    final rows = <StatementRow>[];
    final balances = <double?>[];
    var skipped = 0;
    var hasNegative = false;
    var hasType = columns.amount == null;
    final unclear = <int>{}; // Montos sin signo, en filas que no dicen si entró o salió dinero
    String cellOf(List<String> row, int? i) =>
        i == null || i >= row.length ? '' : row[i].trim();
    for (final row in table) {
      String cell(int? i) => cellOf(row, i);
      if (cell(columns.date).isEmpty) continue; // Totales y notas al pie
      final date = _date(cell(columns.date),
          monthFirst: monthFirst, daysLate: daysLate);
      // "Tipo" también puede decir "Transferencia", que no indica si entró o salió dinero.
      final direction = _Columns.direction(cell(columns.type));
      final amount = columns.amountOf(cell, direction);
      if (date == null || amount == null || amount == 0) {
        skipped++;
        continue;
      }
      if (columns.amount != null) {
        hasNegative |= _number(cell(columns.amount))! < 0;
        hasType |= direction != null;
        if (direction == null) unclear.add(rows.length);
      }
      final description = columns.descriptions
          .map(cell)
          .firstWhere((d) => d.isNotEmpty, orElse: () => 'Movimiento del banco')
          .replaceAll(RegExp(r'\s+'), ' ');
      rows.add(StatementRow(date, description, amount));
      balances.add(_number(cell(columns.balance)));
    }
    if (rows.isEmpty) {
      throw FormatException(tr('No encontré movimientos en el archivo.'));
    }
    final isUnclear = unclear.isNotEmpty && !hasNegative;
    if (isUnclear) {
      for (final i in unclear) {
        rows[i] = rows[i].swapped;
      }
    }
    // Unos bancos ponen primero lo más reciente y otros al final. Sin un orden claro
    // no se sabe cuál es el saldo final.
    var ascending = true, descending = true;
    for (var i = 1; i < rows.length; i++) {
      final order = rows[i].date.compareTo(rows[i - 1].date);
      if (order < 0) ascending = false;
      if (order > 0) descending = false;
    }
    return BankStatement(rows,
        balance: rows.length > 1 && ascending == descending
            ? null
            : ascending
                ? balances.last
                : balances.first,
        skipped: skipped,
        canSwap: !hasType || isUnclear,
        isUnclear: isUnclear);
  }

  /// Filas y columnas de un CSV, con campos entre comillas.
  static Sheet _split(String text, String separator) {
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var quoted = false;
    void endField() {
      row.add(field.toString());
      field.clear();
    }

    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c != '"') {
          field.write(c);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else if (c == '"' && field.toString().trim().isEmpty) {
        field.clear();
        quoted = true;
      } else if (c == separator) {
        endField();
      } else if (c == '\n' || c == '\r') {
        endField();
        rows.add(row);
        row = [];
      } else {
        field.write(c);
      }
    }
    endField();
    rows.add(row);
    return rows.where((r) => r.any((f) => f.trim().isNotEmpty)).toList();
  }

  static final _numericDate = RegExp(r'^(\d{1,4})[/\-.](\d{1,2})[/\-.](\d{2,4})');
  static final _namedDate = RegExp(r'^(\d{1,2})[/\-. ]+(?:de )?([a-z]{3})[a-z]*\.?[/\-. ]+(?:de )?(\d{2,4})');
  static const _months = [
    'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
    'jul', 'ago', 'sep', 'oct', 'nov', 'dic'
  ];
  static const _englishMonths = {'jan': 1, 'apr': 4, 'aug': 8, 'dec': 12};

  /// "12/24/2026" solo puede tener el mes primero. Si ninguna fecha lo demuestra, va primero el día.
  static bool _isMonthFirst(Sheet table, int column) {
    var found = false;
    for (final row in table) {
      if (column >= row.length) continue;
      final m = _numericDate.firstMatch(row[column].trim());
      if (m == null || m.group(1)!.length > 2) continue;
      if (int.parse(m.group(1)!) > 12) return false;
      if (int.parse(m.group(2)!) > 12) found = true;
    }
    return found;
  }

  static DateTime? _date(String raw,
      {required bool monthFirst, required int daysLate}) {
    final text = normalizeText(raw);
    // En Excel, el día 1 es el primero de 1900. Desde marzo de ese año cuenta uno de más.
    if (RegExp(r'^[3-7]\d{4}(\.\d+)?$').hasMatch(text)) {
      return DateTime.utc(
              1899, 12, 30 + daysLate + double.parse(text).floor(), 12)
          .toLocal();
    }
    int year, month, day;
    final numeric = _numericDate.firstMatch(text);
    if (numeric != null) {
      final [a, b, c] = [
        for (var i = 1; i <= 3; i++) int.parse(numeric.group(i)!)
      ];
      (year, month, day) = a > 31
          ? (a, b, c)
          : monthFirst
              ? (c, a, b)
              : (c, b, a);
    } else {
      // "Dec 24, 2026" se lee como "24 dec 2026".
      final named = _namedDate.firstMatch(text.replaceFirstMapped(
          RegExp(r'^([a-z]+)\.? (\d{1,2}),? '), (m) => '${m[2]} ${m[1]} '));
      if (named == null) return null;
      day = int.parse(named.group(1)!);
      month = _englishMonths[named.group(2)!] ??
          _months.indexOf(named.group(2)!) + 1;
      year = int.parse(named.group(3)!);
    }
    if (year < 100) year += 2000;
    // Al mediodía UTC es el mismo día en Ecuador y en casi todo el mundo, así que la fecha
    // no cambia aunque el teléfono tenga otra zona horaria que el hogar.
    final date = DateTime.utc(year, month, day, 12);
    return year < 2000 || year > 2100 || date.month != month || date.day != day
        ? null
        : date.toLocal();
  }

  static double? _number(String raw) {
    var text = raw.replaceAll(RegExp(r'USD|US\$|\$|\s', caseSensitive: false), '');
    final negative =
        text.startsWith('-') || text.endsWith('-') || text.startsWith('(');
    text = text.replaceAll(RegExp(r'[()+\-]'), '');
    if (text.isEmpty) return null;
    final value = parseAmount(text);
    return value == null ? null : (negative ? -value : value);
  }
}

class _Columns {
  final int date;
  final List<int> descriptions; // De la más útil a la menos útil
  final int? amount, debit, credit, type, balance;
  _Columns(this.date, this.descriptions,
      {this.amount, this.debit, this.credit, this.type, this.balance});

  static _Columns? find(List<String> row) {
    final titles = row.map((t) => normalizeText(t).trim()).toList();
    int? first(List<String> names, {Set<int?> except = const {}}) {
      for (final name in names) {
        for (final (i, title) in titles.indexed) {
          // Un título es corto. Una frase larga es una nota del banco.
          if (title.length < 40 && title.contains(name) && !except.contains(i)) {
            return i;
          }
        }
      }
      return null;
    }

    final date = first(['fecha', 'date']);
    if (date == null) return null;
    final dates = {
      for (final (i, title) in titles.indexed)
        if (title.contains('fecha') || title.contains('date')) i
    };
    final balance = first(['saldo', 'balance'], except: dates);
    final both = titles.indexWhere((t) =>
        t.contains('debit') && t.contains('credit') ||
        ['d/c', 'c/d', '+/-', '-/+'].contains(t));
    final used = <int?>{...dates, balance, if (both >= 0) both};
    // "Valor débito" y "Valor crédito" son columnas aparte, no una columna "Valor".
    int? debit = first(
        ['debit', 'cargo', 'retiro', 'egreso', 'debe', 'withdrawal'],
        except: used);
    int? credit = first(['credit', 'abono', 'deposit', 'ingreso', 'haber'],
        except: {...used, debit});
    int? amount, type;
    if (debit == null || credit == null) {
      debit = credit = null;
      amount = first(
          ['monto', 'valor', 'importe', 'cantidad', 'amount', 'value'],
          except: used);
      if (amount == null) return null;
      type = both >= 0
          ? both
          : first(['tipo', 'signo', 'naturaleza', 'type'],
              except: {...used, amount});
    }
    final taken = {...used, amount, debit, credit, type};
    return _Columns(
      date,
      [
        for (final name in [
          'descripcion', 'concepto', 'detalle', 'transaccion', //
          'movimiento', 'referencia', 'beneficiario', 'comentario', //
          'description', 'detail', 'transaction', 'merchant', 'payee', 'memo'
        ])
          if (first([name], except: taken) case final i?) i
      ],
      amount: amount,
      debit: debit,
      credit: credit,
      type: type,
      balance: balance,
    );
  }

  /// 1 si entró dinero, -1 si salió. Null si el texto no lo dice.
  static int? direction(String text) {
    final kind = normalizeText(text).trim();
    if (RegExp(r'^(d|nd|-|n/d|db)$|debit|cargo|egreso|retiro|gasto|consumo|withdrawal|expense|purchase')
        .hasMatch(kind)) {
      return -1;
    }
    if (RegExp(r'^(c|nc|\+|n/c|cr)$|credit|abono|ingreso|deposit|income')
        .hasMatch(kind)) return 1;
    return null;
  }

  /// El signo menos del banco manda. Sin él, decide [direction].
  double? amountOf(String Function(int?) cell, int? direction) {
    if (amount == null) {
      final out = BankStatement._number(cell(debit))?.abs() ?? 0;
      final into = BankStatement._number(cell(credit))?.abs() ?? 0;
      return into - out;
    }
    final value = BankStatement._number(cell(amount));
    return value == null || value < 0 ? value : value * (direction ?? 1);
  }
}

/// Las filas que ya están anotadas en [account]: mismo monto y sentido, con hasta 3 días de diferencia.
/// Cada movimiento anotado explica una sola fila.
Set<int> alreadyRecorded(
    List<StatementRow> rows, List<TxItem> existing, String account) {
  int cents(double value) => (value * 100).round();
  int days(DateTime a, DateTime b) => DateTime.utc(a.year, a.month, a.day)
      .difference(DateTime.utc(b.year, b.month, b.day))
      .inDays
      .abs();
  final free = [
    for (final t in existing)
      if (t.accountName == account)
        (t.date, cents(t.type == 1 ? t.amount : -t.amount))
      else if (t.type == 3 && t.destinationAccountName == account)
        (t.date, cents(t.amount))
  ];
  final rowOf = <int, int>{}; // De cada movimiento anotado, la fila que explica
  int distance(int row, int f) => free[f].$2 == cents(rows[row].amount)
      ? days(free[f].$1, rows[row].date)
      : 4;
  // Primero lo que coincide en el día, para que una fila cercana no le quite su movimiento.
  final found = <int>{};
  for (var d = 0; d <= 3; d++) {
    for (var row = 0; row < rows.length; row++) {
      if (found.contains(row)) continue;
      for (var f = 0; f < free.length; f++) {
        if (rowOf.containsKey(f) || distance(row, f) != d) continue;
        rowOf[f] = row;
        found.add(row);
        break;
      }
    }
  }
  // Si a una fila no le quedó movimiento, otra puede cederle el suyo y tomar uno distinto.
  bool take(int row, Set<int> seen) {
    for (var f = 0; f < free.length; f++) {
      if (distance(row, f) > 3 || !seen.add(f)) continue;
      final other = rowOf[f];
      if (other == null || take(other, seen)) {
        rowOf[f] = row;
        return true;
      }
    }
    return false;
  }

  for (var row = 0; row < rows.length; row++) {
    if (!found.contains(row) && take(row, {})) found.add(row);
  }
  return found;
}

/// Lo que no cambia en el texto de un gasto que se repite. Los números sí: "POS 0012 MI COMISARIATO". El IVA lo añade
/// una factura.
String textKey(String text) => normalizeText(text)
    .replaceAll(RegExp(r'\(iva:[^)]*\)'), '')
    .replaceAll(RegExp(r'[^a-zñ]+'), ' ')
    .trim();

/// Si dos movimientos se llaman igual.
bool isSameText(String a, String b) =>
    textKey(a).isNotEmpty && textKey(a) == textKey(b);

/// Los movimientos de [existing] que se llaman como [row], primero los más recientes.
List<TxItem> _sameText(StatementRow row, List<TxItem> existing) => [
      for (final t in existing)
        if (isSameText(row.description, t.description)) t
    ]..sort((a, b) => b.date.compareTo(a.date));

/// La categoría que la persona usó la última vez para algo igual, o la que mejor va con el texto.
String? categoryFor(
    StatementRow row, List<TxItem> existing, List<CategoryModel> categories) {
  final type = row.amount > 0 ? 1 : 2;
  final names =
      categories.where((c) => c.type == type).map((c) => c.name).toSet();
  return _sameText(row, existing)
          .where((t) => t.type == type && names.contains(t.categoryName))
          .firstOrNull
          ?.categoryName ??
      SmartInputParser.suggestCategory(row.description, categories, type)?.name;
}

/// La otra cuenta, si [row] pasó dinero entre [account] y una cuenta del hogar. Null si es un gasto o un ingreso.
///
/// Vale lo que la persona eligió la última vez para algo igual. Sin eso, lo que baja la deuda de una tarjeta es un
/// pago desde [cardPayer], salvo que sea una devolución. Y en el banco, "PAGO TARJETA VISA" va a una de [cards].
String? otherAccountFor(StatementRow row, List<TxItem> existing, String account,
    {String? cardPayer, List<String> cards = const []}) {
  final isIncoming = row.amount > 0;
  for (final t in _sameText(row, existing)) {
    final (mine, other) = isIncoming && t.type == 3
        ? (t.destinationAccountName, t.accountName)
        : (t.accountName, t.destinationAccountName);
    // En otra cuenta, el mismo texto puede ser otra cosa.
    if (mine == account && (t.type == 3 || isIncoming == (t.type == 1))) {
      return other;
    }
  }
  final text = normalizeText(row.description);
  bool has(String pattern) => RegExp(pattern).hasMatch(text);
  if (isIncoming) {
    return has('devol|revers|reembols|refund|anula') ? null : cardPayer;
  }
  final hasBrand = has(r'\b(visa|mastercard|diners|amex|american|discover)\b');
  if (!has(r'\b(pago|abono|payment)\b') ||
      !hasBrand && !has(r'\b(tarjeta|tc|card)\b') ||
      has('tarjeta (de )?debito|debit card')) {
    return null;
  }
  final named = cards.where((c) => SmartInputParser.shareWord(
      text.replaceAll(RegExp('tarjeta|card'), ''), c));
  final options = named.isEmpty && !hasBrand ? cards : named;
  return options.length == 1 ? options.single : null;
}

/// El pago fijo pendiente de este mes que cubre cada fila. Cada uno se usa una sola vez.
/// [isSure] es falso si solo coincide el monto.
Map<int, ({RecurringBillModel bill, bool isSure})> billsFor(
    List<StatementRow> rows,
    Set<int> skipped,
    List<RecurringBillModel> bills,
    DateTime now) {
  final found = <int, ({RecurringBillModel bill, bool isSure})>{};
  final month = RecurringBillModel.monthKey(now);
  for (final isSure in [true, false]) {
    for (final (i, row) in rows.indexed) {
      if (skipped.contains(i) ||
          found.containsKey(i) ||
          RecurringBillModel.monthKey(row.date) != month) continue;
      final bill = bills
          .where((b) =>
              b.isDueIn(now) &&
              !b.isPaidIn(now) &&
              b.isIncome == row.amount > 0 &&
              !found.values.any((f) => f.bill.id == b.id) &&
              (isSure
                  ? SmartInputParser.shareWord(row.description, b.title)
                  : (b.amount - row.amount.abs()).abs() < 0.005))
          .firstOrNull;
      if (bill != null) found[i] = (bill: bill, isSure: isSure);
    }
  }
  return found;
}
