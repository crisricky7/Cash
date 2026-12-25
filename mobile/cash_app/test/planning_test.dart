import 'package:cash_app/models.dart';
import 'package:cash_app/planning.dart';
import 'package:cash_app/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

TxItem _tx(double amount, DateTime date,
        {int type = 2, String category = 'Comida', String? installmentId}) =>
    TxItem(
        id: '$amount$date',
        description: 'x',
        amount: amount,
        type: type,
        categoryName: category,
        accountName: 'Banco',
        memberName: 'Ana',
        date: date,
        installmentId: installmentId);

void main() {
  final now = DateTime(2026, 2, 20);

  test('a yearly bill counts only in its month, and is announced 30 days before', () {
    RecurringBillModel bill(int every, int month, {int day = 15, String? paid}) => RecurringBillModel(
        id: '$every$month', title: 'Seguro', category: 'Comida', amount: 240, dueDay: day, everyMonths: every, dueMonth: month, paidMonth: paid);

    expect([for (var m = 1; m <= 12; m++) if (bill(3, 11).isDueIn(DateTime(2026, m))) m], [2, 5, 8, 11]);
    expect(duePayments([bill(12, 2), bill(12, 3), bill(6, 8), bill(1, 7)], [], [], now).length, 3);
    expect(nextDueDate(bill(12, 1), now), DateTime(2027, 1, 15));
    expect(nextDueDate(bill(12, 2, day: 31, paid: '2026-02'), now), DateTime(2027, 2, 28));
    expect(nextDueDate(bill(6, 8), now), DateTime(2026, 2, 15));

    // Hoy es 20 de febrero.
    final coming = comingPayments([bill(12, 3, day: 22), bill(12, 3, day: 23), bill(12, 2), bill(1, 1), bill(2, 1, day: 5)], now);
    expect(coming.map((p) => p.date), [DateTime(2026, 3, 5), DateTime(2026, 3, 22)]);
  });

  test('months start at the first one with movements and cross the year', () {
    final months = summarizeMonths([
      _tx(700, DateTime(2025, 12, 31, 23), type: 1),
      _tx(20.1, DateTime(2025, 12, 1)),
      _tx(10.2, DateTime(2025, 12, 2)),
      _tx(500, DateTime(2025, 12, 2), type: 3),
      _tx(5, DateTime(2026, 2, 1), category: 'Ocio'),
    ], now, 12);

    expect(months.map((m) => m.month),
        [DateTime(2025, 12), DateTime(2026), DateTime(2026, 2)]);
    final december = months.first;
    expect((december.income, december.expense, december.balance),
        (700, 30.3, 669.7));
    expect(december.expenseByCategory, {'Comida': 30.3});
    expect((december.smallCount, december.smallTotal), (1, 10.2));
    expect(months[1].isEmpty, isTrue);
    expect(summarizeMonths([], now, 12).single.month, DateTime(2026, 2));
  });

  test('movements still to be sent count in their month', () {
    TxItem pending(double amount, DateTime date) => TxItem(
        id: '$amount', description: 'x', amount: amount, type: 2, categoryName: 'Comida',
        accountName: 'Banco', memberName: 'Ana', date: date, isExtra: true);
    final months = mergeMonths([
      MonthSummary(DateTime(2025, 12)),
      MonthSummary(DateTime(2026), expense: 50, expenseByCategory: const {'Comida': 50}),
      MonthSummary(DateTime(2026, 2), expense: 999),
    ], [
      pending(8, DateTime(2025, 12, 5)),
      pending(20, DateTime(2026, 1, 5)),
      pending(3, DateTime(2026, 2, 5)),
      _tx(50, DateTime(2026, 1, 6)),
    ], now);
    // The server decides the month, so its total wins over the list.
    expect(months.map((m) => m.expense), [8, 70, 1002]);
    // Data saved last month says nothing about this one.
    expect(
        mergeMonths([], [pending(3, DateTime(2026, 2, 5)), _tx(4, DateTime(2026, 2, 6))], now)
            .single.expense,
        7);
    expect(months[1].expenseByCategory, {'Comida': 70});
    expect(months[1].smallCount, 0);
    expect(months[0].smallCount, 1);
  });

  testWidgets('an app left open moves on to the next month', (tester) async {
    var clock = DateTime(2026, 1, 31, 23, 50);
    final container = ProviderContainer(
        overrides: [clockProvider.overrideWithValue(() => clock)]);
    container.listen(todayProvider, (_, __) {});
    expect(container.read(todayProvider), DateTime(2026, 1, 31));
    clock = DateTime(2026, 2, 1, 0, 1);
    await tester.pump(const Duration(minutes: 11));
    expect(container.read(todayProvider), DateTime(2026, 2, 1));
    container.dispose();
  });

  test('people with the same name are different people', () {
    final members = [
      for (final id in ['1', '2'])
        HouseholdMember(id: id, name: 'Ana', email: '$id@example.com'),
      HouseholdMember(id: '3', name: 'Luis', email: ''),
    ];
    TxItem by(String name, String? id, double amount) => TxItem(
        id: '$amount', description: 'x', amount: amount, type: 2, categoryName: '',
        accountName: '', memberName: name, memberId: id);
    expect(
        spentByMember(members,
            [by('Ana', '1', 30), by('Ana', '2', 9), by('Luis', null, 6), by('Ana', null, 5), by('Luis', '9', 4), by('Luis', '1', 2)]),
        {'1': 30, '2': 9, '3': 8});
  });

  test('due payments leave out what was paid this month', () {
    final bills = [
      RecurringBillModel(
          id: 'a', title: 'Luz', category: '', amount: 40, dueDay: 31),
      RecurringBillModel(
          id: 'b', title: 'Internet', category: '', amount: 30, dueDay: 5, paidMonth: '2026-02'),
      RecurringBillModel(
          id: 'c', title: 'Agua', category: '', amount: 10, dueDay: 18, paidMonth: '2026-01'),
    ];
    CreditInstallmentModel plan(String id, int paid) => CreditInstallmentModel(
        id: id, cardName: 'Visa', description: id, totalAmount: 100, totalMonths: 4, paidMonths: paid, paymentDueDay: 20);
    final due = duePayments(
        bills,
        [plan('tv', 1), plan('paid', 2), plan('done', 4)],
        [
          _tx(25, DateTime(2026, 2, 2), installmentId: 'paid'),
          _tx(25, DateTime(2026, 1, 2), installmentId: 'tv'),
        ],
        now);

    expect(due.map((p) => (p.title, p.amount, p.daysFrom(now))), [
      ('Agua', 10.0, -2),
      ('tv (cuota 2/4)', 25.0, 0),
      ('Luz', 40.0, 8), // February has no day 31.
    ]);
  });

  test('loans with a date are due until they are paid', () {
    AccountModel loan(String name, double balance, DateTime? date) =>
        AccountModel(id: name, name: name, type: AccountModel.loanType, balance: balance, dueDate: date);
    final loans = [
      loan('Rosa', -300, DateTime(2026, 1, 10)),
      loan('Juan', 40, DateTime(2026, 2, 28)),
      loan('Eva', -5, DateTime(2026, 3, 1)),
      loan('Leo', -5, DateTime(2026, 6, 1)),
      loan('Pagado', 0, DateTime(2026, 2, 1)),
      loan('Sin fecha', 9, null),
    ];
    expect(duePayments([], [], [], now, loans: loans).map((p) => (p.title, p.amount, p.isIncome)),
        [('Deuda con Rosa', 300.0, false), ('Préstamo a Juan', 40.0, true)]);
    expect(comingPayments([], now, loans: loans).map((p) => p.title), ['Deuda con Eva']);
    expect(AccountModel.fromJson(loans.first.toJson()).dueDate, DateTime(2026, 1, 10));
  });

  test('budgets warn from 85%, the most exceeded first', () {
    CategoryModel category(String name, double budget) => CategoryModel(
        id: name, name: name, type: 2, monthlyBudget: budget);
    final alerts = budgetAlerts(
        [category('A', 100), category('B', 100), category('C', 0), category('D', 100)],
        MonthSummary(now, expenseByCategory: const {'A': 85, 'B': 130.5, 'C': 50, 'D': 84.9}));
    expect(alerts.map((a) => (a.category.name, a.isOver, a.difference)),
        [('B', true, 30.5), ('A', false, 15.0)]);
  });

  group('settleUp', () {
    List<(String, String, double)> settle(Map<String, double> spent) =>
        settleUp(spent).map((s) => (s.from, s.to, s.amount)).toList();

    test('two people', () => expect(settle({'Ana': 30, 'Luis': 10}), [('Luis', 'Ana', 10.0)]));
    test('one person pays two', () => expect(settle({'Ana': 60, 'Luis': 0, 'Eva': 45}),
        [('Luis', 'Ana', 25.0), ('Luis', 'Eva', 10.0)]));
    test('cents that cannot be divided create no debt', () {
      expect(settle({'Ana': 10.01, 'Luis': 10}), isEmpty);
      expect(settle({'Ana': 100, 'Luis': 0, 'Eva': 0}),
          [('Eva', 'Ana', 33.33), ('Luis', 'Ana', 33.33)]);
    });
    test('nothing to settle', () {
      expect(settle({'Ana': 0, 'Luis': 0}), isEmpty);
      expect(settle({'Ana': 20}), isEmpty);
    });
  });

  test('a goal says how much to save each month', () {
    SavingsGoalModel goal(String deadline, double saved) => SavingsGoalModel(
        id: '1', title: 'Viaje', targetAmount: 100, currentAmount: saved, deadline: deadline);
    expect(goal('15/04/2026', 0).monthlyNeeded(now), 33.34);
    expect(goal('28/02/2026', 40).monthlyNeeded(now), 60);
    expect(goal('01/01/2026', 40).monthlyNeeded(now), isNull);
    expect(goal('15/04/2026', 100).monthlyNeeded(now), isNull);
    expect(goal('en diciembre', 0).monthlyNeeded(now), isNull);
  });
}
