import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cash_app/bank_statement.dart';
import 'package:cash_app/models.dart';
import 'package:flutter_test/flutter_test.dart';

// Made-up statements. Titles and order vary from bank to bank.
void main() {
  List<(int, int, String, double)> read(String text) => BankStatement.parse(text)
      .rows
      .map((r) => (r.date.month, r.date.day, r.description, r.amount))
      .toList();

  test('a type column, notes above and semicolons', () {
    final statement = BankStatement.parse('''
Banco Demo;;;;
Cuenta de Ahorros;Fecha de corte 24/12/2026;;;
Fecha;Concepto;Tipo;Monto;Saldo
24/12/2026;"PAGO; LUZ";D;41,20;1.058,80
23/12/2026;SUELDO;C;1.100,00;1.100,00
;;;Total;1.058,80
''');
    expect(statement.rows.map((r) => (r.date.day, r.description, r.amount)),
        [(24, 'PAGO; LUZ', -41.2), (23, 'SUELDO', 1100.0)]);
    expect((statement.balance, statement.skipped), (1058.8, 0));
  });

  test('separate debit and credit columns copied from a spreadsheet', () {
    final statement = BankStatement.parse(
        'Fecha\tFecha valor\tDescripción\tValor Débito\tValor Crédito\tSaldo\r\n'
        '2026-12-01\t2026-12-02\tDepósito\t\t\$ 200.00\t300.00\r\n'
        '2026-12-03\t2026-12-03\tFarmacia\t20.50\t0.00\t279.50\r\n');
    expect(statement.rows.map((r) => (r.date.day, r.description, r.amount)),
        [(1, 'Depósito', 200.0), (3, 'Farmacia', -20.5)]);
    expect(statement.balance, 279.5);
  });

  test('signed amounts, and a type that does not say the direction', () {
    expect(
        read('Fecha,Tipo,Detalle,Valor\n'
            '05-dic-26,Transferencia,"Ana ""A"" Demo",(15.00)\n'
            '6 de diciembre de 2026,Transferencia,Luis,"1,200.00"\n'),
        [(12, 5, 'Ana "A" Demo', -15.0), (12, 6, 'Luis', 1200.0)]);
  });

  test('titles, types and dates in English', () {
    expect(
        read('Date,Description,Type,Amount,Balance\n'
            '"Dec 24, 2026",Groceries,Debit,20.50,79.50\n'
            '23 Aug 2026,Salary,Credit,100.00,100.00\n'),
        [(12, 24, 'Groceries', -20.5), (8, 23, 'Salary', 100.0)]);
    expect(
        read('Transaction date;Details;Withdrawals;Deposits\n05/01/2026;Rent;300;\n06/01/2026;Ana;;50'),
        [(1, 5, 'Rent', -300.0), (1, 6, 'Ana', 50.0)]);
  });

  test('the month goes first only when a date proves it', () {
    expect(read('Fecha,Valor\n12/24/2026,-1\n12/03/2026,-2').map((r) => (r.$1, r.$2)),
        [(12, 24), (12, 3)]);
    expect(read('Fecha,Valor\n03/12/2026,-1\n04/12/2026,-2').map((r) => (r.$1, r.$2)),
        [(12, 3), (12, 4)]);
  });

  test('a total with text in the date column does not hide the direction', () {
    final statement = BankStatement.parse('Fecha;Tipo;Monto\n24/12/2026;D;10\nTotal;;10');
    expect((statement.rows.single.amount, statement.skipped), (-10, 1));
  });

  test('one unclear type does not turn the debits of other rows into income', () {
    expect(read('Fecha;Tipo;Monto\n24/12/2026;D;10\n23/12/2026;Transferencia;-5').map((r) => r.$4), [-10, -5]);
  });

  test('amounts without a direction are expenses, and it says so', () {
    final mixed = BankStatement.parse('Fecha;Tipo;Monto\n24/12/2026;C;10\n23/12/2026;Transferencia;5');
    expect(mixed.rows.map((r) => r.amount), [10, -5]);
    expect((mixed.isUnclear, mixed.canSwap), (true, true));
    expect(mixed.swapped.rows.map((r) => r.amount), [-10, 5]);
    expect((mixed.swapped.isUnclear, mixed.swapped.canSwap), (false, true));

    final signed = BankStatement.parse('Fecha;Monto\n24/12/2026;10\n23/12/2026;-5');
    expect((signed.isUnclear, signed.canSwap), (false, true));
    final typed = BankStatement.parse('Fecha;+/-;Monto\n24/12/2026;+;10\n23/12/2026;-;5');
    expect(typed.rows.map((r) => r.amount), [10, -5]);
    expect(typed.canSwap, false);
  });

  Uint8List file(String name) => File('test/files/$name').readAsBytesSync();

  // Apache POI keeps a short book in small sectors, and ClosedXML puts a prefix before each XML name.
  for (final name in ['apache_poi.xls', 'closedxml.xlsx']) {
    test('an Excel file: $name', () {
      final statement = BankStatement.read(file(name));
      expect(statement.rows.map((r) => (r.date.day, r.description, r.amount)),
          [(24, 'PAGO LUZ ÑANDÚ', -41.2), (23, 'SUELDO', 1100.0), (22, 'Farmacia “Cruz” & hijos', -12.5)]);
      expect((statement.balance, statement.skipped), (1058.8, 0));
    });
  }

  test('a book that counts its days from 1904', () {
    final xls = file('apache_poi.xls');
    final setting = [
      for (var i = 0; i + 4 < xls.length; i++)
        if (xls[i] == 0x22 && xls[i + 1] == 0 && xls[i + 2] == 2 && xls[i + 3] == 0) i
    ].single;
    xls[setting + 4] = 1;

    final xlsx = Archive();
    for (final part in ZipDecoder().decodeBytes(file('closedxml.xlsx'))) {
      var content = part.readBytes()!;
      if (part.name == 'xl/workbook.xml') {
        content = utf8.encode(utf8.decode(content).replaceFirst('workbookPr ', 'workbookPr date1904="1" '));
      }
      xlsx.addFile(ArchiveFile.bytes(part.name, content));
    }
    // The same numbers are 1,462 days later: https://support.microsoft.com/en-us/excel/date-systems-in-excel
    for (final book in [xls, ZipEncoder().encodeBytes(xlsx)]) {
      final date = BankStatement.read(book).rows.first.date;
      expect((date.year, date.month, date.day), (2030, 12, 25));
    }
  });

  test('a long .xls cuts its texts between records, and has formulas', () {
    final rows = BankStatement.read(file('apache_poi_long.xls')).rows.skip(3).toList();
    expect(rows.map((r) => r.description), [
      for (var i = 0; i < 100; i++)
        'Compra número $i ${i % 3 == 0 ? 'en “El Ñandú”' : 'en tienda'} ${'x' * i}'.trim()
    ]);
    expect(rows.map((r) => (r.amount * -100).round()), [for (var i = 1; i <= 100; i++) i]);
  });

  test('a web page called .xls, and the Unicode text of Excel', () {
    const page = '<html><table><tr><th colspan="2">Fecha</th><th>Descripci&oacute;n<th>Valor</tr>'
        '<TR class=x><TD>24/12/2026</TD><td></td><td><b>Pa\u00f1ales&nbsp;&amp; m&aacute;s</b></td><td>-1.200,50</td></tr></table>';
    const table = 'Fecha\tDescripción\tValor\r\n24/12/2026\tPañales & más\t-1.200,50\r\n';
    for (final bytes in [
      utf8.encode(page),
      latin1.encode(page),
      Uint8List.fromList([0xff, 0xfe, for (final c in table.codeUnits) ...[c & 0xff, c >> 8]]),
    ]) {
      final row = BankStatement.read(bytes).rows.single;
      expect((row.date.day, row.description, row.amount), (24, 'Pañales & más', -1200.5));
    }
  });

  test('a file that cannot be read says what to do', () {
    final locked = file('apache_poi.xls');
    // The record after the first one becomes the one that announces a password.
    final start = [
      for (var i = 0; i < locked.length; i++)
        if (locked[i] == 9 && locked[i + 1] == 8 && locked[i + 2] == 16 && locked[i + 6] == 5) i
    ].first;
    locked.setAll(start + 20, [0x2f, 0]);
    for (final (bytes, reason) in [
      (locked, 'contraseña'),
      (Uint8List.sublistView(file('closedxml.xlsx'), 0, 900), 'No se pudo leer'),
      (Uint8List.sublistView(file('apache_poi.xls'), 0, 900), 'No se pudo leer'),
      (utf8.encode('%PDF-1.7 Fecha;Valor'), 'Excel, CSV o texto'),
    ]) {
      expect(() => BankStatement.read(bytes),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(reason))));
    }
  });

  test('the final balance needs rows in order', () {
    double? balance(List<int> days) => BankStatement.parse(
        'Fecha,Valor,Saldo\n${days.map((d) => '$d/12/2026,-1,$d').join('\n')}').balance;
    expect([balance([22, 23, 23]), balance([24, 24, 22]), balance([22, 24, 23]), balance([24, 24])],
        [23, 24, null, null]);
  });

  test('a date is the same day for the household and for a device far away', () {
    final date = BankStatement.parse('Fecha,Valor\n01/12/2026,-1').rows.single.date;
    expect(date.toUtc(), DateTime.utc(2026, 12, 1, 12));
  });

  test('what cannot be read is counted or explained', () {
    expect(BankStatement.parse('Fecha,Valor\n31/02/2026,-1\n01/02/2026,abc\n01/02/2026,-3').skipped, 2);
    for (final (text, reason) in [
      ('hola', 'títulos'),
      ('Fecha,Valor\n', 'movimientos'),
    ]) {
      expect(() => BankStatement.parse(text),
          throwsA(isA<FormatException>().having((e) => e.message, 'message', contains(reason))));
    }
  });

  TxItem tx(int day, double amount, {int type = 2, String text = 'x', String category = '', String from = 'Banco', String? to}) =>
      TxItem(id: '$day$amount$text', description: text, amount: amount, type: type, categoryName: category,
          accountName: from, destinationAccountName: to, memberName: 'Ana', date: DateTime(2026, 12, day, 20));

  test('each recorded movement explains one row', () {
    final rows = [
      StatementRow(DateTime(2026, 12, 9, 12), 'near', -3.5),
      StatementRow(DateTime(2026, 12, 10, 12), 'same day', -3.5),
      StatementRow(DateTime(2026, 12, 10, 12), 'wrong direction', 3.5),
      StatementRow(DateTime(2026, 12, 15, 12), 'from another account', 50),
      StatementRow(DateTime(2026, 12, 20, 12), 'too far', -8),
    ];
    expect(
        alreadyRecorded(rows, [
          tx(10, 3.5),
          tx(9, 3.5, from: 'Efectivo'),
          tx(17, 50, type: 3, from: 'Efectivo', to: 'Banco'),
          tx(24, 8),
        ], 'Banco'),
        {1, 3});
  });

  test('a row gives up its movement when it can take another one', () {
    StatementRow row(int day) => StatementRow(DateTime(2026, 12, day, 12), 'x', -5);
    expect(alreadyRecorded([row(10), row(14)], [tx(11, 5), tx(9, 5)], 'Banco'), {0, 1});
    expect(alreadyRecorded([row(10), row(14)], [tx(11, 5)], 'Banco'), {0});
    final many = [for (var i = 0; i < 500; i++) row(1 + i % 28)];
    expect(alreadyRecorded(many, [for (var i = 0; i < 400; i++) tx(28 - i % 28, 5)], 'Banco').length, 400);
  });

  test('a row pays the bill with the same name, or offers the one with its amount', () {
    final now = DateTime(2026, 12, 24);
    RecurringBillModel bill(String title, double amount, {bool isIncome = false, String? paid}) =>
        RecurringBillModel(id: title, title: title, category: '', amount: amount, dueDay: 5, isIncome: isIncome, paidMonth: paid);
    StatementRow row(String text, double amount, {int month = 12}) =>
        StatementRow(DateTime(2026, month, 9, 12), text, amount);
    final found = billsFor([
      row('PAGO LUZ 0012', -40),
      row('PAGO LUZ 0013', -41),
      row('DEBITO 99', -30),
      row('ROL DE PAGOS SUELDO', 900),
      row('INTERNET', -25, month: 11),
      row('GIMNASIO', -20),
      row('AGUA', -5),
    ], {6}, [
      bill('Luz de la casa', 38),
      bill('Arriendo', 30),
      bill('Sueldo', 900, isIncome: true),
      bill('Internet', 25.5),
      bill('Gimnasio', 20, paid: '2026-12'),
      bill('Agua', 5),
    ], now);
    expect(found.map((i, f) => MapEntry(i, (f.bill.title, f.isSure))),
        {0: ('Luz de la casa', true), 3: ('Sueldo', true), 2: ('Arriendo', false)});
  });

  test('the other account comes from the last similar movement, or from who pays the card', () {
    String? other(double amount, String text, [List<TxItem> before = const []]) =>
        otherAccountFor(StatementRow(DateTime(2026, 12, 24), text, amount), before, 'Visa', cardPayer: 'Banco');
    expect([other(30, 'SU PAGO GRACIAS'), other(-30, 'Cine'), other(30, 'DEVOLUCIÓN Cine')], ['Banco', null, null]);
    final paid = tx(1, 9, type: 3, text: 'PAGO 01', from: 'Ahorros', to: 'Visa');
    expect(other(30, 'Pago 02', [paid]), 'Ahorros');
    expect(other(30, 'Pago 02', [paid, tx(2, 9, type: 1, text: 'PAGO 03', from: 'Visa')]), null);
    // The same words in another account are something else.
    expect(other(30, 'Pago 02', [paid, tx(3, 9, type: 1, text: 'PAGO 04', from: 'Banco')]), 'Ahorros');
    expect(other(30, 'Pago 02', [tx(4, 9, type: 3, text: 'PAGO 05', from: 'Ahorros', to: 'Mastercard')]), 'Banco');
    // The same words the other way round are something else.
    expect(other(-30, 'Pago 02', [paid]), null);
  });

  test('in the bank, the payment of a card goes to that card', () {
    String? card(String text, List<String> cards) =>
        otherAccountFor(StatementRow(DateTime(2026, 12, 24), text, -30), const [], 'Banco', cards: cards);
    const two = ['Tarjeta Visa Demo', 'Tarjeta Diners'];
    expect({
      for (final text in [
        'PAGO TARJETA DINERS', 'Pago TC Visa 0012', 'DÉBITO AUTOMÁTICO PAGO DE TARJETA', 'PAGO TARJETA MASTERCARD' //
      ])
        text: (card(text, two), card(text, two.sublist(0, 1)))
    }, {
      'PAGO TARJETA DINERS': ('Tarjeta Diners', null),
      'Pago TC Visa 0012': ('Tarjeta Visa Demo', 'Tarjeta Visa Demo'),
      'DÉBITO AUTOMÁTICO PAGO DE TARJETA': (null, 'Tarjeta Visa Demo'),
      'PAGO TARJETA MASTERCARD': (null, null),
    });
    for (final text in ['PAGO CON TARJETA DE DÉBITO', 'COMPRA TARJETA VISA', 'PAGO DEMO']) {
      expect(card(text, two.sublist(0, 1)), null, reason: text);
    }
  });

  test('the category comes from the last similar movement', () {
    final categories = [
      for (final (name, type) in [('Alimentación', 2), ('Transporte', 2), ('Sueldo', 1)])
        CategoryModel(id: name, name: name, type: type, monthlyBudget: 0)
    ];
    StatementRow row(String text, double amount) => StatementRow(DateTime(2026, 12, 9), text, amount);
    final before = [
      tx(1, 1, text: 'POS 0011 TIENDA DEMO', category: 'Alimentación'),
      tx(2, 1, text: 'POS 0012 TIENDA DEMO', category: 'Transporte'),
      tx(3, 1, text: 'POS 0013 TIENDA DEMO', category: 'Borrada'),
    ];
    expect(categoryFor(row('POS 9999 Tienda Demo', -2), before, categories), 'Transporte');
    expect(categoryFor(row('Taxi', -2), before, categories), 'Transporte');
    expect(categoryFor(row('POS 1 TIENDA DEMO', 2), before, categories), 'Sueldo');
  });
}
