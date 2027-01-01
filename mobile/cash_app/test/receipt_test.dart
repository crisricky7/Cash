import 'dart:math';

import 'package:cash_app/money.dart';
import 'package:cash_app/receipt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:text_reader/text_reader.dart';

/// What the phone reads from a receipt. Each `|` moves to the next column, which the phone reads as a separate line.
List<ReadLine> _photo(String receipt, {double degrees = 0}) {
  final angle = degrees * pi / 180;
  Offset turn(double x, double y) => Offset(x * cos(angle) - y * sin(angle), x * sin(angle) + y * cos(angle));
  return [
    for (final (row, line) in receipt.trim().split('\n').indexed)
      for (final (column, text) in line.split('|').indexed)
        if (text.trim().isNotEmpty)
          ReadLine(text.trim(), [
            turn(column * 400, row * 34),
            turn(column * 400 + text.trim().length * 11, row * 34),
            turn(column * 400 + text.trim().length * 11, row * 34 + 22),
            turn(column * 400, row * 34 + 22),
          ]),
  ]..shuffle(Random(1));
}

final _today = DateTime(2026, 12, 31, 10);
(String?, double?, double?, DateTime?) _read(String receipt, {double degrees = 0}) {
  final SriInvoice(:merchant, :total, :iva, :date) = readReceipt(_photo(receipt, degrees: degrees), _today);
  return (merchant, total, iva, date);
}

const _supermarket = '''
SUPERMERCADO EJEMPLO S.A.
R.U.C. 1790012345001
MATRIZ: AV. DEMO N12-34 Y CALLE B
FACTURA 001-002-000123456
FECHA: 28/12/2026 | HORA: 18:32
CLIENTE: ANA DEMO
CANT DESCRIPCION | TOTAL
1 LECHE ENTERA 1L | 1.15
2 PAN INTEGRAL 450G | 4.20
1 DETERGENTE 2KG | 7.85
SUBTOTAL 15% | 7.85
SUBTOTAL 0% | 5.35
SUBTOTAL SIN IMPUESTOS | 13.20
TOTAL DESCUENTO | 0.00
IVA 15% | 1.18
VALOR TOTAL | 14.38
EFECTIVO | 20.00
CAMBIO | 5.62
''';

void main() {
  test('a zero inside a word of the name is a letter', () {
    String? shop(String name) => _read('$name\nTOTAL | 5.00').$1;
    expect(shop('SUPERMERCAD0 EJEMPLO S.A.'), 'SUPERMERCADO EJEMPLO S.A.');
    expect(shop('P0ll0s Ejempl0'), 'Pollos Ejemplo');
    for (final name in ['Tienda 100', 'Mercado 20', 'Farmacia10', 'Estudio A0']) {
      expect(shop(name), name);
    }
  });

  test('the total, the tax, the shop and the day of a supermarket receipt', () {
    final expected = ('SUPERMERCADO EJEMPLO S.A.', 14.38, 1.18, DateTime(2026, 12, 28));
    expect(_read(_supermarket), expected);
    // Photos are rarely straight.
    for (final degrees in [-12.0, 7.0, 90.0, 180.0]) {
      expect(_read(_supermarket, degrees: degrees), expected, reason: '$degrees degrees');
    }
  });

  test('other ways to write them', () {
    expect(_read('''
Cafetería La Esquina
RUC: 1700000001001
NOTA DE VENTA No. 0001234
Quito, 5 de noviembre de 2026
2 Almuerzos | 7,00
TOTAL | S 7,OO
'''), ('Cafetería La Esquina', 7.0, null, DateTime(2026, 11, 5)));
    // Fuel shows what it would cost without the subsidy.
    expect(_read('''
ESTACION DE SERVICIO DEMO
Fecha Autorizacion: 02/01/2026
Fecha Emision: 2026-12-30T08:15:00
EXTRA 10.417 GL | 2.40 | 25.00
IVA 15% | 3.26
TOTAL USD 25.00
TOTAL SIN SUBSIDIO | 31.25
AHORRO POR SUBSIDIO | 6.25
'''), ('ESTACION DE SERVICIO DEMO', 25.0, 3.26, DateTime(2026, 12, 30)));
    // The amount below its label, and thousands.
    expect(_read('''
Muebles Demo Cía. Ltda.
15-DIC-26
TOTAL A PAGAR
\$ 1,234.56
'''), ('Muebles Demo Cía. Ltda.', 1234.56, null, DateTime(2026, 12, 15)));
    expect(_read('Bazar Demo\nPrecio total | 9.99').$2, 9.99);
    expect(_read('''
Farmacia Demo
Total IVA incluido: 3.45
Valido hasta 31/12/2027
'''), ('Farmacia Demo', 3.45, null, null));
  });

  test('the tax of several rates is added up once', () {
    double? iva(String rows, double total) => _read('Ferretería Demo\n$rows\nTOTAL | ${total.toStringAsFixed(2)}').$3;
    const both = 'SUBTOTAL 5% | 20.00\nSUBTOTAL 15% | 60.00\nIVA 5% | 1.00\nIVA 15% | 9.00';
    expect(iva(both, 90), 10.0);
    // Some print a rate again, or the sum too.
    expect(iva('$both\nIVA 15% | 9.00\nIVA | 10.00', 90), 10.0);
    // What the tax is calculated on is not the tax.
    expect(iva('IVA 0% | 5.00\nBASE IVA 15% | 1.50\nIVA 15.00% | 0.23', 6.73), 0.23);
    expect(iva('IVA 5% | 12.00\nIVA 5% | 0.60', 72.6), 0.6);
  });

  test('without the word total, it is the largest amount that was not handed over', () {
    expect(_read('''
Panaderia Demo
Pan 0.60
Leche 1.10
1.70
Efectivo 5.00
Cambio 3.30
''').$2, 1.7);
  });

  test('a total that cannot be read stays empty, instead of showing the price of a product', () {
    expect(_read('''
Tienda Demo
Arroz | 7.00
Atún | 2.75
TOTAL \$ | 570
'''), ('Tienda Demo', null, null, null));
    // The titles of the table say "total" too.
    for (final bottom in ['', 'VALOR TOTAL']) {
      expect(_read('''
Tienda Demo
CANT DESCRIPCION | TOTAL
1 PAN | 2.00
1 LECHE | 1.10
$bottom
''').$2, null);
    }
    expect(_read('Tienda Demo\nTOTAL\n1 PAN | 2.00').$2, null);
    // But a lost point is easy to put back.
    expect(_read('''
Tienda Demo
28/12/2026 | 18 32
Arroz | 2 | 7.85
IVA 15% | 1 | 18
VALOR TOTAL | 14 | 38
'''), ('Tienda Demo', 14.38, 1.18, DateTime(2026, 12, 28)));
  });

  test('a photo that is not a receipt gives nothing', () {
    expect(_read('A\n123\n50% 02-234-5678'), (null, null, null, null));
    expect(readReceipt(const [], _today).total, null);
  });
}
