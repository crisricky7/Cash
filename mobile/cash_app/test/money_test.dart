import 'package:cash_app/main.dart';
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

    test('an income with a thousands separator', () {
      final tx = parse('Sueldo 1,200.50')!;
      expect((tx.amount, tx.type, tx.category), (1200.5, 1, 'Sueldo'));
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

  test('installments add up to the total', () {
    var item = CreditInstallmentModel(
        id: '1', cardName: 'c', description: 'd', totalAmount: 100,
        totalMonths: 3, paidMonths: 0);
    final quotas = <double>[];
    while (item.paidMonths < item.totalMonths) {
      quotas.add(item.nextQuota);
      item = item.copyWith(paidMonths: item.paidMonths + 1);
    }
    expect(quotas, [33.33, 33.33, 33.34]);
  });
}
