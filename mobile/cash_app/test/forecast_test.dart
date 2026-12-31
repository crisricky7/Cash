import 'package:cash_app/forecast.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

RecurringBillModel _bill(String title, double amount, int day,
        {bool income = false, String? paid, int every = 1, int month = 1}) =>
    RecurringBillModel(id: title, title: title, category: '', amount: amount, dueDay: day,
        isIncome: income, paidMonth: paid, everyMonths: every, dueMonth: month);

void main() {
  final now = DateTime(2026, 1, 20, 15);

  List<(String, DateTime, double)> steps(Forecast f) =>
      [for (final s in f.steps) (s.payment.title, s.date, s.balance)];

  test('adds and takes away each payment on its day, for 60 days', () {
    final plan = forecast(500, [
      _bill('Arriendo', 400, 5),
      _bill('Sueldo', 900, 30, income: true),
      _bill('Luz', 40, 10, paid: '2026-01'),
      _bill('Seguro', 100, 25, every: 12, month: 3),
    ], [], [], now);

    expect(steps(plan), [
      ('Arriendo', DateTime(2026, 1, 20), 100), // Atrasado: vencía el 5
      ('Sueldo', DateTime(2026, 1, 30), 1000),
      ('Arriendo', DateTime(2026, 2, 5), 600),
      ('Luz', DateTime(2026, 2, 10), 560),
      ('Sueldo', DateTime(2026, 2, 28), 1460),
      ('Arriendo', DateTime(2026, 3, 5), 1060),
      ('Luz', DateTime(2026, 3, 10), 1020),
      // El seguro del 25 de marzo queda fuera: los 60 días terminan el 21.
    ]);
    expect(plan.lowest!.balance, 100);
    expect(plan.firstShort, isNull);
  });

  test('says the first payment without enough money, before an income of the same day', () {
    final plan = forecast(50, [
      _bill('Internet', 30, 25),
      _bill('Arriendo', 200, 30),
      _bill('Sueldo', 900, 30, income: true),
    ], [], [], now);

    expect((plan.firstShort!.payment.title, plan.firstShort!.balance), ('Arriendo', -180));
    expect(shortText(plan.firstShort!), 'El 30/01 faltarían \$180.00 para pagar Arriendo.');
  });

  test('does not count an income that is late', () {
    final plan = forecast(0, [_bill('Sueldo', 900, 15, income: true)], [], [], now);
    expect(plan.steps.map((s) => s.date), [DateTime(2026, 2, 15), DateTime(2026, 3, 15)]);
    expect(plan.late.single.title, 'Sueldo');
  });

  test('installments stop at the last one and add up to the total', () {
    CreditInstallmentModel buy({int paid = 1}) => CreditInstallmentModel(
        id: 'i', cardName: 'Visa', description: 'TV', totalAmount: 100, totalMonths: 3, paidMonths: paid,
        paidAmount: paid * 33.33, paymentDueDay: 25);

    final plan = forecast(100, [], [buy()], [], now);
    expect(plan.steps.map((s) => (s.payment.title, s.payment.amount)),
        [('TV (cuota 2/3)', 33.33), ('TV (cuota 3/3)', 33.34)]);

    // La de este mes ya se pagó, así que la próxima es la de febrero.
    final paid = TxItem(id: 't', description: 'TV', amount: 33.33, type: 2, categoryName: '', accountName: '',
        memberName: '', date: DateTime(2026, 1, 10), installmentId: 'i');
    expect(steps(forecast(100, [], [buy(paid: 2)], [paid], now)),
        [('TV (cuota 3/3)', DateTime(2026, 2, 25), 66.66)]);
  });

  test('counts loans and debts on their date, once', () {
    AccountModel loan(String name, double balance, DateTime? date) =>
        AccountModel(id: name, name: name, type: AccountModel.loanType, balance: balance, dueDate: date);
    final plan = forecast(10, [], [], [], now, loans: [
      loan('Ana', 50, DateTime(2026, 2, 3)),
      loan('Luis', -20, DateTime(2025, 12, 1)),
      loan('Eva', -5, null),
      loan('Leo', -5, DateTime(2026, 6, 1)),
    ]);
    expect(steps(plan), [
      ('Deuda con Luis', DateTime(2026, 1, 20), -10),
      ('Préstamo a Ana', DateTime(2026, 2, 3), 40),
    ]);
  });

  test('warns only within 30 days, and only when the household has a fixed income', () {
    ForecastStep? warning(List<RecurringBillModel> bills) {
      final container = ProviderContainer(overrides: [
        todayProvider.overrideWithValue(DateTime(2026, 1, 20)),
        moneyAccountsProvider.overrideWithValue([AccountModel(id: 'b', name: 'Banco', type: 'Banco', balance: 10)]),
        loansProvider.overrideWithValue(const []),
        recurringBillsProvider.overrideWith((ref) => bills),
        installmentsProvider.overrideWith((ref) => []),
        transactionsListProvider.overrideWith((ref) => []),
      ]);
      addTearDown(container.dispose);
      return container.read(shortPaymentProvider);
    }

    final salary = _bill('Sueldo', 20, 28, income: true);
    expect(warning([_bill('Arriendo', 200, 25)]), isNull);
    expect(warning([salary, _bill('Arriendo', 200, 25)])!.payment.title, 'Arriendo');
    expect(warning([salary, _bill('Seguro', 200, 15, every: 12, month: 3)]), isNull);
  });
}
