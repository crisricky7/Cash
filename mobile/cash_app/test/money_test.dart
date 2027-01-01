import 'package:cash_app/models.dart';
import 'package:cash_app/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseAmount', () {
    const cases = {
      '8': 8.0,
      '8.50': 8.5,
      '8,50': 8.5,
      '1,200.50': 1200.5,
      '1.200,50': 1200.5,
      '1.200': 1200.0,
      '1,234,567': 1234567.0,
      '0.125': 0.125,
      r'$ 45.00': 45.0,
      '-20,5': -20.5,
    };
    cases.forEach((text, expected) =>
        test('reads $text', () => expect(parseAmount(text), expected)));
    test('rejects text', () => expect(parseAmount('abc'), isNull));
  });

  group('SmartInputParser', () {
    final accounts = [
      AccountModel(id: '1', name: 'Banco Uno', type: 'Banco', balance: 0),
      AccountModel(
          id: '2', name: 'Mi Billetera', type: 'Billetera Digital', balance: 0),
      AccountModel(id: '3', name: 'Bolsillo', type: 'Efectivo', balance: 0),
    ];
    final categories = [
      CategoryModel(
          id: '1', name: 'Supermercado', type: 2, monthlyBudget: 0),
      CategoryModel(
          id: '2', name: 'Servicios Básicos', type: 2, monthlyBudget: 0),
      CategoryModel(
          id: '3', name: 'Educación y Salud', type: 2, monthlyBudget: 0),
      CategoryModel(
          id: '4', name: 'Restaurantes y Ocio', type: 2, monthlyBudget: 0),
      CategoryModel(id: '5', name: 'Sueldo', type: 1, monthlyBudget: 0),
    ];
    parse(String text) => SmartInputParser.parse(text, accounts, categories);

    test('an expense with a wallet', () {
      final tx = parse('Almuerzo 8.50 deuna')!;
      expect((tx.amount, tx.type, tx.accountName, tx.category),
          (8.5, 2, 'Mi Billetera', 'Restaurantes y Ocio'));
      expect(tx.description, 'Almuerzo deuna');
    });

    test('the category does not depend on the list order', () {
      CategoryModel category(String name, [int type = 2]) =>
          CategoryModel(id: name, name: name, type: type, monthlyBudget: 0);
      final sorted = [
        category('Educación y Salud'),
        category('Honorarios / Otros Ingresos', 1),
        category('Mascotas'),
        category('Sueldo / Ingreso Principal', 1),
        category('Supermercado y Alimentación'),
      ];
      String of(String text) =>
          SmartInputParser.parse(text, accounts, sorted)!.category;
      expect(of('Supermercado 45.50'), 'Supermercado y Alimentación');
      expect(of('Varios 5'), 'Supermercado y Alimentación');
      expect(of('Comida mascotas 12'), 'Mascotas');
      expect(of('Farmacia 7'), 'Educación y Salud');
      expect(of('Sueldo 900'), 'Sueldo / Ingreso Principal');
      expect(of('Honorarios 300'), 'Honorarios / Otros Ingresos');
    });

    test('an income with a thousands separator', () {
      final tx = parse('Sueldo 1,200.50')!;
      expect((tx.amount, tx.type, tx.category), (1200.5, 1, 'Sueldo'));
    });

    test('words in English', () {
      final lunch = parse('Lunch 8.50 wallet')!;
      expect((lunch.type, lunch.accountName, lunch.category), (2, 'Mi Billetera', 'Restaurantes y Ocio'));
      final salary = parse('Salary 1200')!;
      expect((salary.type, salary.category), (1, 'Sueldo'));
      expect([for (final text in ['Pharmacy 7', 'Electricity 30', 'School fees 90']) parse(text)!.category],
          ['Educación y Salud', 'Servicios Básicos', 'Educación y Salud']);
    });

    test('the amount is not the first number', () {
      final tx = parse('Internet 2 meses 45')!;
      expect((tx.amount, tx.category), (45.0, 'Servicios Básicos'));
      expect(tx.description, 'Internet 2 meses');
      expect(parse(r'Pizza $12 para 4')!.amount, 12.0);
    });

    test('accents are optional and words match whole', () {
      expect(parse('Médico 30')!.category, 'Educación y Salud');
      expect(parse('Café 2')!.category, 'Restaurantes y Ocio');
      expect(parse('Aguacate 1.50')!.category, 'Supermercado');
    });

    test('shops and companies that a bank writes only by their name', () {
      final own = [
        for (final (i, name) in [
          'Supermercado y Alimentación', 'Servicios Básicos (Luz/Agua/Internet)', 'Educación y Salud', //
          'Transporte y Combustible', 'Restaurantes, Salidas y Ocio'
        ].indexed)
          CategoryModel(id: '$i', name: name, type: 2, monthlyBudget: 0)
      ];
      expect({
        for (final text in [
          'POS 0012 PRIMAX QUITO', 'UBER *TRIP', 'UBER *EATS', 'Netflix.com', 'FYBECA 120', 'CNEL EP PLANILLA', //
          'Restaurante El Sol', "McDonald's", 'MI COMISARIATO', 'SUPERMAXI', 'Gas'
        ])
          text: SmartInputParser.suggestCategory(text, own, 2)!.name.split(RegExp('[ ,]')).first
      }, {
        'POS 0012 PRIMAX QUITO': 'Transporte',
        'UBER *TRIP': 'Transporte',
        'UBER *EATS': 'Restaurantes',
        'Netflix.com': 'Restaurantes',
        'FYBECA 120': 'Educación',
        'CNEL EP PLANILLA': 'Servicios',
        'Restaurante El Sol': 'Restaurantes',
        "McDonald's": 'Restaurantes',
        'MI COMISARIATO': 'Supermercado',
        'SUPERMAXI': 'Supermercado',
        'Gas': 'Servicios',
      });
    });

    test('the cinema is leisure, or goes with the restaurants when they share a category', () {
      CategoryModel category(String name) => CategoryModel(id: name, name: name, type: 2, monthlyBudget: 0);
      String of(List<String> names) =>
          SmartInputParser.suggestCategory('Cine', [for (final name in names) category(name)], 2)!.name;
      expect(of(['Alimentación', 'Restaurantes', 'Ocio']), 'Ocio');
      expect(of(['Alimentación', 'Restaurantes']), 'Restaurantes');
    });

    test('a named account wins', () {
      expect(parse('Pan 2 bolsillo')!.accountName, 'Bolsillo');
    });

    test('text without an amount is rejected', () {
      expect(parse('Almuerzo'), isNull);
      expect(parse('Almuerzo 0'), isNull);
    });
  });

  group('movements', () {
    final accounts = [
      AccountModel(id: '1', name: 'A', type: 'Banco', balance: 100),
      AccountModel(id: '2', name: 'B', type: 'Banco', balance: 0),
    ];
    TxItem tx(int type, double amount, {DateTime? date}) => TxItem(
          id: '1',
          description: 'x',
          amount: amount,
          type: type,
          categoryName: 'c',
          accountName: 'A',
          destinationAccountName: type == 3 ? 'B' : null,
          memberName: 'm',
          date: date,
        );
    balances(List<AccountModel> list) => list.map((a) => a.balance).toList();

    test('income, expense and transfer change balances, and revert undoes them', () {
      for (final (movement, expected) in [
        (tx(1, 0.1), [100.1, 0.0]),
        (tx(2, 33.33), [66.67, 0.0]),
        (tx(3, 40), [60.0, 40.0]),
      ]) {
        final after = applyMovement(accounts, movement);
        expect(balances(after), expected);
        expect(balances(applyMovement(after, movement, revert: true)), [100.0, 0.0]);
      }
    });

    test('only movements of the month count', () {
      final items = [
        tx(2, 1, date: DateTime(2026, 1, 31, 23, 59)),
        tx(2, 2, date: DateTime(2026, 2, 1)),
        tx(2, 3, date: DateTime(2025, 2, 1)),
      ];
      expect(transactionsInMonth(items, DateTime(2026, 2, 15)).map((t) => t.amount), [2.0]);
    });

    test('renaming an account keeps its movements linked', () {
      final renamed = renameAccountInTransactions([tx(3, 5)], 'B', 'C').single;
      expect((renamed.accountName, renamed.destinationAccountName), ('A', 'C'));
    });
  });

  test('a bill is pending again the next month', () {
    final bill = RecurringBillModel(
        id: '1', title: 'Luz', category: 'x', amount: 10, dueDay: 5,
        paidMonth: '2026-01');
    expect(bill.isPaidIn(DateTime(2026, 1, 31)), isTrue);
    expect(bill.isPaidIn(DateTime(2026, 2, 1)), isFalse);
    expect(RecurringBillModel.fromJson(bill.toJson()).paidMonth, '2026-01');
  });

  group('installments', () {
    CreditInstallmentModel plan(double total, int months, {int paid = 0}) =>
        CreditInstallmentModel(
            id: '1',
            cardName: 'c',
            description: 'd',
            totalAmount: total,
            totalMonths: months,
            paidMonths: paid);

    List<double> payAll(CreditInstallmentModel item) {
      final quotas = <double>[];
      while (item.paidMonths < item.totalMonths) {
        quotas.add(item.nextQuota);
        item = item.withPayment(item.nextQuota);
      }
      expect(item.remainingBalance, 0);
      return quotas;
    }

    test('add up to the total', () {
      expect(payAll(plan(100, 3)), [33.33, 33.33, 33.34]);
      expect(payAll(plan(1.5, 120)).every((q) => q > 0), isTrue);
    });

    test('undoing an earlier payment leaves its amount pending', () {
      var item = plan(100, 3);
      for (var i = 0; i < 3; i++) {
        item = item.withPayment(item.nextQuota);
      }
      expect(item.withPayment(33.33, undo: true).nextQuota, 33.33);
    });

    test('data saved by older versions keeps its progress', () {
      final json = plan(120, 12, paid: 3).toJson()..remove('paidAmount');
      expect(CreditInstallmentModel.fromJson(json).remainingBalance, 90);
    });
  });

  group('SriInvoice', () {
    const xml = '<factura><razonSocial>Pan &amp; Sal</razonSocial><fechaEmision>05/11/2026</fechaEmision>'
        '<totalConImpuestos><totalImpuesto><codigo>2</codigo><codigoPorcentaje>0</codigoPorcentaje><valor>0.00</valor></totalImpuesto>'
        '<totalImpuesto>\n<codigo>2</codigo><codigoPorcentaje>4</codigoPorcentaje><valor>1.50</valor></totalImpuesto>'
        '<totalImpuesto><codigo>3</codigo><valor>9.00</valor></totalImpuesto></totalConImpuestos>'
        '<importeTotal>21.50</importeTotal></factura>';

    test('reads the VAT from the invoice instead of assuming a rate', () {
      final invoice = SriInvoice.parse(xml);
      expect((invoice.merchant, invoice.total, invoice.iva, invoice.date),
          ('Pan & Sal', 21.5, 1.5, DateTime(2026, 11, 5)));
    });

    test('text that is not an invoice gives nothing', () {
      final invoice = SriInvoice.parse('hola');
      expect((invoice.merchant, invoice.total, invoice.iva, invoice.date), (null, null, null, null));
    });
  });
}
