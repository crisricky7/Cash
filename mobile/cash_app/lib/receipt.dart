import 'dart:math';
import 'dart:ui';

import 'package:text_reader/text_reader.dart';

import 'money.dart';

/// Lo que se entiende de la foto de una factura. Lo que no está claro queda vacío, para que la persona lo escriba.
SriInvoice readReceipt(List<ReadLine> lines, DateTime today) {
  final rows = _rows(lines);
  final total = _total(rows);
  return SriInvoice(
    merchant: _merchant(rows),
    total: total,
    iva: total == null ? null : _iva(rows, total),
    date: _date(rows, today),
  );
}

/// Un renglón ya enderezado, con sus bordes en píxeles.
class _Piece {
  final String text;
  final double left, right, top, bottom;
  const _Piece(this.text, this.left, this.right, this.top, this.bottom);
  double get middle => (top + bottom) / 2;
  double get height => bottom - top;
}

/// Una fila de la factura. El lector suele separar "TOTAL" de su monto, porque están en columnas distintas.
class _Row {
  final List<_Piece> pieces;
  _Row(this.pieces);

  double get middle =>
      pieces.fold(0.0, (sum, p) => sum + p.middle) / pieces.length;

  bool accepts(_Piece piece) =>
      (middle - piece.middle).abs() <
          pieces.map((p) => min(p.height, piece.height)).reduce(min) * 0.6 &&
      pieces.every((p) => piece.left >= p.right || piece.right <= p.left);

  late final text = normalizeText(
      ([...pieces]..sort((a, b) => a.left.compareTo(b.left)))
          .map((p) => p.text)
          .join(' '));

  late final amounts = _amountsIn(text);
}

List<_Row> _rows(List<ReadLine> lines) {
  // Una foto casi nunca sale derecha: se gira hasta que los renglones queden horizontales.
  final slope = lines
      .fold(Offset.zero, (sum, l) => sum + l.corners[1] - l.corners[0])
      .direction;
  Offset turn(Offset p) => Offset(p.dx * cos(slope) + p.dy * sin(slope),
      p.dy * cos(slope) - p.dx * sin(slope));
  final pieces = [
    for (final line in lines)
      if (line.corners.map(turn).toList() case [final a, final b, final c, final d])
        _Piece(line.text, min(a.dx, d.dx), max(b.dx, c.dx),
            (a.dy + b.dy) / 2, (c.dy + d.dy) / 2)
  ]..sort((a, b) => a.middle.compareTo(b.middle));

  final rows = <_Row>[];
  for (final piece in pieces) {
    // La fila puede no ser la última, si el papel está arrugado.
    final row = rows.reversed.take(3).where((r) => r.accepts(piece)).firstOrNull;
    row == null ? rows.add(_Row([piece])) : row.pieces.add(piece);
  }
  return rows;
}

/// Los montos llevan dos decimales. Así no se confunden con cantidades, códigos ni porcentajes.
final _amount = RegExp(
    r'(?:^|[^\d.,/-])((?:\d{1,3}(?:[.,]\d{3})+|\d+)\s?[.,]\s?\d{2})(?!\d|\s?%|[.,/-]\d)');

List<double> _amountsIn(String text) {
  // El lector confunde el 0 con la o, y el 1 con la l o la i.
  final clean = text.replaceAllMapped(
      RegExp(r'[\doli]*\d[\doli]*\s?[.,]\s?[\doli]{2}(?![a-z])'),
      (m) => m[0]!.replaceAll('o', '0').replaceAll(RegExp('[li]'), '1'));
  return [
    for (final m in _amount.allMatches(clean)) parseAmount(m[1]!) ?? 0
  ].where((a) => a > 0).toList();
}

final _isTotal = RegExp(r'\bt[o0]ta[l1i]\b|\ba pagar\b|\bimporte\b');
final _isOtherTotal = RegExp(
    r'sub\s?-?\s?t[o0]ta[l1i]|\bsin\b|\bde?sct|descuento|ahorro|\bitems?\b|articulos|unidades|productos|cantidad|puntos|impuesto|\bice\b|propina');

/// Los títulos de las columnas de los productos también dicen "TOTAL".
final _isHeader = RegExp(
    r'\bcant|\bdescrip|\bdetalle\b|\bproducto\b|\bprecio\b|\b[pv]\.?\s?unit');
final _isTax = RegExp(r'\bi\s?\.?\s?v\s?\.?\s?a\b');
final _isIncluded = RegExp(r'\binc|\bcon iva\b');
final _isTaxBase = RegExp(r'\bbase\b|imponible');
final _rate = RegExp(r'(\d{1,2})(?:[.,]0+)?\s?%');

/// Lo que se entregó para pagar puede ser más que el total.
final _isPayment = RegExp(r'efectivo|recib|cambio|vuelto|entreg|saldo|cupo');

/// En la fila del total o del IVA, "14 38" es un monto que perdió el punto. En otra, sería una hora o una cantidad.
final _withoutPoint = RegExp(r'(?:^|[\s$])(\d{1,4})\s(\d{2})$');

/// Un monto y nada más. Con una palabra al lado, es el precio de un producto.
bool _isOnlyAmount(String text) => RegExp(r'^[\doli.,\s]+$')
    .hasMatch(text.replaceAll(RegExp(r'us\$|usd|\$|\bs\b'), ''));

List<double> _amountsOf(_Row row) {
  final split = row.amounts.isEmpty ? _withoutPoint.firstMatch(row.text) : null;
  return split == null
      ? row.amounts
      : [double.parse('${split[1]}.${split[2]}')];
}

double? _total(List<_Row> rows) {
  final found = <double>[];
  var isNamed = false;
  for (final (i, row) in rows.indexed) {
    if (!_isTotal.hasMatch(row.text)) continue;
    if (row.amounts.isEmpty && _isHeader.hasMatch(row.text)) {
      isNamed = true;
      continue;
    }
    if (_isOtherTotal.hasMatch(row.text) || _isPayment.hasMatch(row.text)) {
      continue;
    }
    if (_isTax.hasMatch(row.text) && !_isIncluded.hasMatch(row.text)) continue;
    isNamed = true;
    var amounts = _amountsOf(row);
    // El monto también puede estar solo, debajo.
    if (amounts.isEmpty &&
        i + 1 < rows.length &&
        _isOnlyAmount(rows[i + 1].text)) {
      amounts = _amountsOf(rows[i + 1]);
    }
    if (amounts.isNotEmpty) found.add(amounts.last);
  }
  // Si dice "TOTAL" pero su monto no se lee, el mayor de los otros sería el precio de un producto.
  if (!isNamed) {
    for (final row in rows) {
      if (!_isPayment.hasMatch(row.text)) found.addAll(row.amounts);
    }
  }
  return found.isEmpty ? null : found.reduce(max);
}

/// La suma de cada tarifa. Una factura puede tener varias, y repetir una o imprimir también la suma.
double? _iva(List<_Row> rows, double total) {
  final byRate = <int, double>{};
  var withoutRate = 0.0;
  for (final row in rows) {
    if (!_isTax.hasMatch(row.text) ||
        _isTotal.hasMatch(row.text) ||
        _isOtherTotal.hasMatch(row.text) ||
        _isTaxBase.hasMatch(row.text)) {
      continue;
    }
    final amount = _amountsOf(row).lastOrNull;
    final rate = int.tryParse(_rate.firstMatch(row.text)?[1] ?? '');
    // El impuesto no pasa de su tarifa sobre todo el total. Sería la base. Ninguna tarifa llega al 25%.
    final most = total * (rate ?? 25) / (100 + (rate ?? 25)) + 0.02;
    if (amount == null || rate == 0 || amount > most) continue;
    if (rate == null) {
      withoutRate = max(withoutRate, amount);
    } else {
      byRate[rate] = max(byRate[rate] ?? 0, amount);
    }
  }
  final iva = max(withoutRate, byRate.values.fold(0.0, (a, b) => a + b));
  return iva == 0 ? null : double.parse(iva.toStringAsFixed(2));
}

final _yearFirst = RegExp(r'\b(20\d{2})\s?[/.-]\s?(\d{1,2})\s?[/.-]\s?(\d{1,2})(?!\d)');
final _dayFirst =
    RegExp(r'\b(\d{1,2})\s?[/.-]\s?(\d{1,2})\s?[/.-]\s?(20\d{2}|\d{2})(?!\d)');
const _months = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
final _withName = RegExp(
    '\\b(\\d{1,2})\\s?(?:de|[/.-])?\\s?(${_months.join('|')})[a-z]*\\.?\\s?(?:del?|[/.,-])?\\s?(20\\d{2}|\\d{2})(?!\\d)');

DateTime? _date(List<_Row> rows, DateTime today) {
  DateTime? valid(int year, int month, int day) {
    if (year < 100) year += 2000;
    if (month > 12 && day <= 12) (month, day) = (day, month);
    final date = DateTime(year, month, day);
    // Una fecha futura es la de caducidad, y una muy vieja está mal leída.
    return month > 12 ||
            date.month != month ||
            date.isAfter(today) ||
            date.isBefore(DateTime(today.year - 2, today.month, today.day))
        ? null
        : date;
  }

  DateTime? dateIn(String text) {
    for (final m in _yearFirst.allMatches(text)) {
      final date = valid(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
      if (date != null) return date;
    }
    for (final m in _dayFirst.allMatches(text)) {
      final date = valid(int.parse(m[3]!), int.parse(m[2]!), int.parse(m[1]!));
      if (date != null) return date;
    }
    for (final m in _withName.allMatches(text)) {
      final date = valid(
          int.parse(m[3]!), _months.indexOf(m[2]!) + 1, int.parse(m[1]!));
      if (date != null) return date;
    }
    return null;
  }

  // La de la autorización del SRI puede ser de meses antes.
  int rank(_Row row) => row.text.contains(RegExp('autoriz|caduc|valid'))
      ? 2
      : row.text.contains(RegExp('fecha|emision'))
          ? 0
          : 1;
  for (var wanted = 0; wanted < 3; wanted++) {
    for (final row in rows) {
      if (rank(row) != wanted) continue;
      final date = dateIn(row.text);
      if (date != null) return date;
    }
  }
  return null;
}

final _isNotAName = RegExp(
    r'factura|nota de venta|ticket|recibo|comprobante|r\s?\.?\s?u\s?\.?\s?c\b|matriz|sucursal|direcc|\bdir\b|telf|\btel|fecha|\bhora\b|cliente|consumidor|contribuyente|obligado|contabilidad|autoriz|ambiente|emision|clave|regimen|rimpe|agente|retencion|resolucion|www|https?|@|bienvenid|gracias|original|\bcopia|\bcaja|cajer|\bav\b|avenida|\bcalle|razon social|documento');

/// El teléfono a veces lee un cero donde hay una O. En una palabra de varias letras y sin otras cifras, es una letra.
String _withLetters(String name) =>
    name.replaceAllMapped(RegExp(r'[a-zA-ZÀ-ÿ0]+(?![1-9])\b'), (m) {
      final word = m[0]!;
      final letters = word.replaceAll('0', '');
      if (letters.length < 4 || (m.start > 0 && RegExp('[1-9]').hasMatch(name[m.start - 1]))) return word;
      return word.replaceAll('0', letters == letters.toUpperCase() ? 'O' : 'o');
    });

/// El nombre va arriba, antes de la dirección y del RUC.
String? _merchant(List<_Row> rows) {
  for (final piece in rows.take(10).expand((r) => r.pieces)) {
    final letters = piece.text.replaceAll(RegExp(r'[^a-zA-ZÀ-ÿ]'), '').length;
    if (letters >= 4 &&
        letters > piece.text.replaceAll(' ', '').length * 0.6 &&
        !_isNotAName.hasMatch(normalizeText(piece.text))) {
      return _withLetters(piece.text.replaceAll(RegExp(r'\s+'), ' ').trim());
    }
  }
  return null;
}
