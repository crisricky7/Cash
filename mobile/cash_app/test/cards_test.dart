import 'package:cash_app/forecast.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/movement_form.dart';
import 'package:cash_app/planning.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/reminders.dart';
import 'package:cash_app/storage.dart';
import 'package:cash_app/today_view.dart';
import 'package:cash_app/wallets_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final now = DateTime(2026, 12, 30, 10); // Two days left to spend in
  AccountModel card(double balance, {String name = 'Visa', DateTime? due}) =>
      AccountModel(id: name, name: name, type: AccountModel.cardType, balance: balance, dueDate: due);

  test('only what is owed on a card is a payment', () {
    final due = DateTime(2027, 1, 15);
    expect(
        loanPayments([card(-40, due: due), card(-5, name: 'Mi Tarjeta', due: due), card(-7), card(500, due: due)])
            .map((p) => (p.title, p.amount, p.isIncome)),
        [('Tarjeta Visa', 40, false), ('Mi Tarjeta', 5, false)]);
  });

  test('a card is paid every month', () {
    expect(nextMonthly(DateTime(2027, 1, 31), now), DateTime(2027, 2, 28));
    expect(nextMonthly(DateTime(2026, 12, 30), now), DateTime(2027, 1, 30));
    expect(nextMonthly(DateTime(2026, 8, 31), now), DateTime(2026, 12, 31));
    expect(
        plannedReminders([], [], [], now, loans: [card(-40, due: DateTime(2026, 12, 31))])
            .map((r) => (r.at.month, r.at.day, r.body)),
        [
          (12, 30, 'Tarjeta Visa'), (12, 31, 'Tarjeta Visa'), //
          (1, 30, 'Tarjeta Visa'), (1, 31, 'Tarjeta Visa'),
          (2, 27, 'Tarjeta Visa'), (2, 28, 'Tarjeta Visa'),
        ]);
  });

  test('a payment moves the date, unless it was for the month before', () {
    final due = DateTime(2026, 12, 15);
    expect([
      for (final paid in [DateTime(2026, 11, 20), DateTime(2026, 12, 2), DateTime(2026, 12, 18), DateTime(2027, 1, 20)])
        dueAfterPayment(due, paid)
    ], [due, DateTime(2027, 1, 15), DateTime(2027, 1, 15), DateTime(2027, 2, 15)]);
  });

  test('a card is not late for what was bought after its date', () {
    TxItem bought(int day, double amount) => TxItem(
        id: '$day', description: 'Cine', amount: amount, type: 2, categoryName: 'Ocio', //
        accountName: 'Visa', memberName: 'Ana', date: DateTime(2026, 12, day, 12));
    final due = DateTime(2026, 12, 15), next = DateTime(2027, 1, 15);
    DateTime? of(double balance, List<TxItem> movements) => cardDueDate(card(balance, due: due), movements, now);
    expect([
      of(-20, [bought(20, 20)]), of(-20, [bought(15, 20)]), of(-30, [bought(20, 20), bought(3, 10)]), of(0, []),
      cardDueDate(card(-5), [], now), cardDueDate(card(-5, due: next), [], now) //
    ], [next, due, due, next, null, next]);
    // Without a payment, a month later it is late.
    expect(cardDueDate(card(-20, due: due), [bought(20, 20)], DateTime(2027, 1, 16)), next);
    expect(cardDueDate(card(0, due: due), [], DateTime(2027, 2, 16)), DateTime(2027, 3, 15));
  });

  group('with an account', () {
    final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
    late ProviderContainer container;
    late String bank;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      globalPrefs = await SharedPreferences.getInstance();
      await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
      final accounts = CashStorageEngine.getAccounts(user.email);
      bank = accounts.first.name;
      await CashStorageEngine.saveAccounts(user.email, [accounts.first.copyWith(balance: 100), ...accounts.skip(1)]);
      container = ProviderContainer(overrides: [clockProvider.overrideWithValue(() => now)]);
      container.read(authSessionProvider.notifier).state = user;
    });

    void add(AccountModel account) =>
        container.read(accountsProvider.notifier).state = [...container.read(accountsProvider), account];
    AccountModel account(String name) => container.read(accountsProvider).firstWhere((a) => a.name == name);

    Future<void> show(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(900, 3000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
          container: container, child: MaterialApp(home: Scaffold(body: child))));
    }

    testWidgets('the money to spend takes off what is owed, and never adds the credit limit', (tester) async {
      add(card(1500, name: 'Diners'));
      await show(tester, const TodayDashboardView());
      expect(find.text(r'$50.00'), findsOneWidget);
      expect(find.text('Debes en Tarjetas'), findsNothing);

      add(card(-40));
      await tester.pumpAndSettle();
      expect(find.text(r'$30.00'), findsOneWidget);
      expect(find.text(r'Ya descuenta $40.00 que debes en tarjetas'), findsOneWidget);
      expect(find.text('Debes en Tarjetas'), findsOneWidget);

      // With a date this month it is in the list of payments, and still counts once.
      container.read(accountsProvider.notifier).state = [
        for (final a in container.read(accountsProvider)) a.name == 'Visa' ? a.withDueDate(DateTime(2026, 12, 31)) : a
      ];
      await tester.pumpAndSettle();
      expect(find.text(r'$30.00'), findsOneWidget);
      expect(find.textContaining('Tarjeta Visa'), findsOneWidget);
    });

    testWidgets('the next 60 days pay a card on its date, or today without one', (tester) async {
      add(card(-40));
      add(card(-25, name: 'Diners', due: DateTime(2027, 1, 15)));
      expect(container.read(forecastProvider).start, 60);
      final step = container.read(forecastProvider).steps.single;
      expect((step.date, step.balance), (DateTime(2027, 1, 15), 35));
      await show(tester, const SingleChildScrollView(child: ForecastCard()));
      expect(find.textContaining(r'Hoy tienes $60.00, sin los $40.00 que debes en tarjetas'), findsOneWidget);
    });

    testWidgets('an account that becomes a card keeps what it owes', (tester) async {
      add(AccountModel(id: 'x', name: 'Mi cuenta', type: 'Banco', balance: -80));
      await show(tester, const WalletsAndCatalogsView());
      final tile = find.ancestor(of: find.text('Mi cuenta'), matching: find.byType(Card));
      await tester.tap(find.descendant(of: tile, matching: find.byIcon(Icons.edit_outlined)));
      await tester.pumpAndSettle();
      Future<void> choose(String type) async {
        await tester.tap(find.byType(DropdownButtonFormField<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text(type).last);
        await tester.pumpAndSettle();
      }

      await choose('Tarjeta de Crédito');
      expect(find.text('80.00'), findsOneWidget);
      await choose('Ahorro');
      expect(find.text('-80.00'), findsOneWidget);
      await choose('Tarjeta de Crédito');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect((account('Mi cuenta').isCard, account('Mi cuenta').balance), (true, -80));
    });

    testWidgets('a transfer to a card is its payment too', (tester) async {
      final today = DateUtils.dateOnly(DateTime.now()); // The date that the form starts with
      add(card(-40, due: today));
      await show(tester, const SingleChildScrollView(child: ManualTxFormModal(initialType: 3)));
      await tester.enterText(find.widgetWithText(TextField, 'Monto (USD)'), '40');
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Visa').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect((account('Visa').balance, account('Visa').dueDate), (0, nextMonthly(today, today)));
    });

    testWidgets('a card is recorded with what is owed, and paying it is not an expense', (tester) async {
      await show(tester, const WalletsAndCatalogsView());
      await tester.tap(find.text('+ Cuenta'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tarjeta de Crédito').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Nombre de la Cuenta'), 'Visa');
      await tester.enterText(find.widgetWithText(TextField, 'Lo que debes hoy (USD)'), '80');
      await tester.tap(find.text('Poner fecha de pago (opcional)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      final first = account('Visa');
      expect((first.balance, first.isCard, first.dueDate != null), (-80, true, true));
      expect(find.textContaining(r'Debes $80.00 • Vence'), findsOneWidget);

      // Saving it again without changes keeps what is owed.
      final tile = find.ancestor(of: find.text('Visa'), matching: find.byType(Card));
      await tester.tap(find.descendant(of: tile, matching: find.byTooltip('Opciones')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar').last);
      await tester.pumpAndSettle();
      expect(find.text('80.00'), findsOneWidget);
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(account('Visa').balance, -80);

      await tester.tap(find.descendant(of: tile, matching: find.text('Pagar')));
      await tester.pumpAndSettle();
      expect(find.text('Pagar Visa'), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextField, 'Monto (USD)'), '50');
      await tester.tap(find.text('Registrar abono'));
      await tester.pumpAndSettle();
      expect((account('Visa').balance, account(bank).balance), (-30, 50));
      expect(container.read(transactionsListProvider).single.type, 3);
      expect(account('Visa').dueDate, nextMonthly(first.dueDate!, now));
    });
  });
}
