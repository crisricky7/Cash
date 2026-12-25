import 'package:cash_app/loans.dart';
import 'package:cash_app/main.dart' show TodayDashboardView;
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
    container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = user;
  });

  Future<void> show(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: MaterialApp(home: Scaffold(body: child))));
  }

  Future<void> add(WidgetTester tester, String person, String amount, {bool isDebt = false, String? account}) async {
    await tester.tap(find.text('+ Préstamo o Deuda'));
    await tester.pumpAndSettle();
    if (isDebt) await tester.tap(find.text('Debo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), person);
    await tester.enterText(find.byType(TextField).at(1), amount);
    if (account != null) {
      await tester.tap(find.text('Ya existía, no cambiar mis cuentas'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(account).last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
  }

  double balance(String name) =>
      container.read(accountsProvider).firstWhere((a) => a.name == name).balance;

  testWidgets('money lent and paid back is not an expense or an income', (tester) async {
    await show(tester, const SingleChildScrollView(child: LoansSection()));
    await add(tester, 'Juan', '40', account: bank);
    expect((balance(bank), balance('Juan')), (60, 40));
    await add(tester, 'juan', '10');
    expect((balance(bank), balance('Juan')), (60, 50));
    expect(find.text(r'Te debe $50.00'), findsOneWidget);

    await tester.tap(find.text('Me pagó'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '50.01');
    await tester.tap(find.text('Registrar abono'));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'hasta $50.00'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '20');
    await tester.tap(find.text('Registrar abono'));
    await tester.pumpAndSettle();
    expect((balance(bank), balance('Juan')), (80, 30));
    expect(container.read(transactionsListProvider).map((t) => t.type).toSet(), {3});

    await tester.tap(find.byTooltip('Opciones de Juan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dar por saldado'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Dar por saldado'));
    await tester.pumpAndSettle();
    expect((balance(bank), balance('Juan')), (80, 0));
    expect(find.text('Saldados: Juan'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  testWidgets('borrowed money can be spent but is not wealth', (tester) async {
    await show(tester, const SingleChildScrollView(child: LoansSection()));
    await add(tester, 'Rosa', '300', isDebt: true, account: bank);
    expect((balance(bank), balance('Rosa')), (400, -300));
    expect(find.text(r'Le debes $300.00'), findsOneWidget);
    expect(container.read(moneyAccountsProvider).any((a) => a.name == 'Rosa'), isFalse);

    await show(tester, const TodayDashboardView());
    await tester.pump();
    expect(find.text(r'$100.00'), findsWidgets);
    expect(find.text(r'Debes $300.00'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });
}
