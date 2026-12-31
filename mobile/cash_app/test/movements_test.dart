import 'package:cash_app/household_actions.dart';
import 'package:cash_app/language.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/movements.dart';
import 'package:cash_app/movements_view.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:cash_app/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

TxItem _tx(String id, double amount,
        {int type = 2, String description = 'Pan', String category = 'Comida', String account = 'Banco', String? to, String member = 'Ana', DateTime? date}) =>
    TxItem(id: id, description: description, amount: amount, type: type, categoryName: category, accountName: account,
        destinationAccountName: to, memberName: member, date: date ?? DateTime(2026, 3, 10, 12));

void main() {
  test('each filter leaves out what it does not match', () {
    final items = [
      _tx('coffee', 3.5, description: 'CAFÉ de la mañana'),
      _tx('salary', 900, type: 1, description: 'Sueldo', category: 'Sueldo', member: 'Luis'),
      _tx('transfer', 40, type: 3, description: 'Recarga', category: 'Transferencia', to: 'De Una'),
      _tx('late', 12, description: 'Cena', date: DateTime(2026, 3, 31, 23, 59)),
      _tx('next', 5, date: DateTime(2026, 4)),
    ];
    List<String> found(MovementFilter filter) => [for (final t in MovementPage.of(items, filter).items) t.id];

    expect(found(const MovementFilter()), hasLength(5));
    expect(found(const MovementFilter(text: ' cafe ')), ['coffee']);
    expect(found(const MovementFilter(text: 'de una')), ['transfer']);
    expect(found(const MovementFilter(text: '3,50')), ['coffee']);
    expect(found(const MovementFilter(type: 1)), ['salary']);
    expect(found(const MovementFilter(account: 'De Una')), ['transfer']);
    expect(found(const MovementFilter(member: 'Luis')), ['salary']);
    // The last day counts until midnight.
    expect(found(MovementFilter.month(DateTime(2026, 3), category: 'Comida')), ['coffee', 'late']);
    expect(found(MovementFilter.month(DateTime(2026, 4))), ['next']);

    final totals = MovementPage.of(items, MovementFilter.month(DateTime(2026, 3))).totals!;
    expect((totals.count, totals.income, totals.expense), (4, 900, 15.5));
  });

  testWidgets('the list can be searched, filtered and corrected', (tester) async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    final user = RegisteredUser(id: '1', fullName: 'Ana', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    final account = CashStorageEngine.getAccounts(user.email).first.name;
    await CashStorageEngine.saveTransactions(user.email, [
      for (var i = 1; i <= 60; i++) _tx('t$i', i.toDouble(), description: 'Compra $i', account: account),
      _tx('salary', 900, type: 1, description: 'Sueldo', category: 'Sueldo', account: account),
    ]);
    final container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = user;
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: adultTheme(Brightness.light), home: const MovementsView())));
    await tester.pumpAndSettle();
    expect(find.text('61 movimientos'), findsOneWidget);
    expect(find.text('Gastos: \$1,830.00'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'compra 5');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('11 movimientos'), findsOneWidget);

    await tester.tap(find.widgetWithText(InputChip, 'Tipo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ingresos'));
    await tester.pumpAndSettle();
    expect(find.text('Ningún movimiento cumple lo que buscas.'), findsOneWidget);
    await tester.tap(find.byTooltip('Quitar Tipo'));
    await tester.pumpAndSettle();
    expect(find.text('11 movimientos'), findsOneWidget);

    // What changes in the household shows here too.
    await tester.tap(find.byTooltip('Eliminar Compra 5'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();
    expect(find.text('10 movimientos'), findsOneWidget);
    await container.read(householdActionsProvider).addMovement(_tx('new', 1, description: 'Compra 555', account: account));
    await tester.pumpAndSettle();
    expect(find.text('11 movimientos'), findsOneWidget);
    expect(find.text('Compra 555'), findsOneWidget);
  });

  testWidgets('two accounts with the same name in English are both in the filter', (tester) async {
    SharedPreferences.setMockInitialValues({'cash_language': 'en'});
    globalPrefs = await SharedPreferences.getInstance();
    final user = RegisteredUser(id: '1', fullName: 'Ana', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    await CashStorageEngine.saveAccounts(user.email, [
      for (final name in ['Ahorro', 'Savings']) AccountModel(id: name, name: name, type: 'Ahorro', balance: 0),
    ]);
    await CashStorageEngine.saveTransactions(user.email, [
      _tx('1', 10, description: 'Rent', account: 'Ahorro'),
      _tx('2', 20, description: 'Bus', account: 'Savings'),
    ]);
    final container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = user;
    addTearDown(container.dispose);
    container.read(languageProvider);
    addTearDown(() => container.read(languageProvider.notifier).choose(Language.spanish));
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: adultTheme(Brightness.light), home: const MovementsView())));
    await tester.pumpAndSettle();

    final options = find.widgetWithText(ListTile, 'Savings');
    for (final (index, visible, hidden) in [(0, 'Rent', 'Bus'), (1, 'Bus', 'Rent')]) {
      await tester.tap(find.byWidgetPredicate((w) => w is InputChip && (w.tooltip ?? '').toLowerCase().contains('account')));
      await tester.pumpAndSettle();
      expect(options, findsNWidgets(2));
      expect(find.byIcon(Icons.check), findsNWidgets(index));
      await tester.tap(options.at(index));
      await tester.pumpAndSettle();
      expect(find.text(visible), findsOneWidget);
      expect(find.text(hidden), findsNothing);
    }
  });
}
