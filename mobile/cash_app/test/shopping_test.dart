import 'package:cash_app/household_actions.dart';
import 'package:cash_app/common_widgets.dart' show showAdaptiveSheetOrDialog;
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/household_cards.dart';
import 'package:cash_app/shopping.dart';
import 'package:cash_app/shopping_view.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
  late ProviderContainer container;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = user;
  });
  tearDown(() => container.dispose());

  test('typed text becomes items with the last known price', () {
    const list = ShoppingList([], [
      ShoppingItem('1', 'Arroz', quantity: '2 kg', price: 3.5),
      ShoppingItem('2', 'Pan', price: 1),
    ]);
    expect(
        list
            .parse('arroz, 1,5 l de leche,, 1 kg de arroz\n3 limones, Papel higiénico')
            .map((i) => (i.name, i.quantity, i.price)),
        [
          ('arroz', '2 kg', 3.5),
          ('leche', '1,5 l', null),
          ('arroz', '1 kg', null),
          ('limones', '3', null),
          ('Papel higiénico', '', null),
        ]);
  });

  test('the last purchase counts, with or without accents', () async {
    await LocalShopping(user.email).save([
      for (final (i, name, price) in [(1, 'Azucar', 1.0), (2, 'Azucar', 1.1), (3, 'Azúcar', 1.5)])
        {'id': '$i', 'name': name, 'price': price, 'boughtAt': '2026-0$i-01T00:00:00Z'}
    ]);
    final list = LocalShopping(user.email).list();
    expect((list.frequent.single.name, list.again('azucar').price), ('Azúcar', 1.5));
  });

  testWidgets('a list is bought and suggested again', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MaterialApp(home: ShoppingPage())));

    await tester.enterText(find.byType(TextField), 'Leche, 2 kg de arroz, Pan');
    await tester.tap(find.byTooltip('Agregar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar arroz'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Precio total aproximado (opcional)'), '3,50');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('arroz'));
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrar compra (2)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, '3.50'), '5.25');
    await tester.tap(find.text('Registrar pago'));
    await tester.pumpAndSettle();

    expect(container.read(shoppingProvider).items.map((i) => i.name), ['Pan']);
    final tx = container.read(transactionsListProvider).single;
    expect((tx.amount, tx.type, tx.categoryName, tx.description), (5.25, 2, 'Supermercado y Alimentación', 'Compras'));
    expect(container.read(accountsProvider).first.balance, -5.25);
    await tester.tap(find.widgetWithText(ActionChip, 'arroz'));
    await tester.pumpAndSettle();
    final again = container.read(shoppingProvider).items.last;
    expect((again.name, again.quantity, again.price, again.isChecked), ('arroz', '2 kg', 3.5, false));
    expect(CashStorageEngine.hasData(user.email), isTrue);
    expect(deviceData(user.email)['shopping'], hasLength(4));
  });

  testWidgets('a recorded movement pays a bill without a second expense', (tester) async {
    final actions = container.read(householdActionsProvider);
    await actions.addBill(RecurringBillModel(id: 'b', title: 'Luz', category: 'Servicios', amount: 40, dueDay: 5));
    for (final (text, amount) in [('Planilla de luz', 41.2), ('Cine', 9.0)]) {
      await actions.addMovement(TxItem(
          id: text, description: text, amount: amount, type: 2, categoryName: 'x', accountName: 'Efectivo Disponible', memberName: 'Ana'));
    }
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () => showAdaptiveSheetOrDialog(
                            context: context,
                            child: RecordedPayments(container.read(recurringBillsProvider).single)),
                        child: const Text('open')))))));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Cine'), findsNothing);
    await tester.tap(find.text('Es este'));
    await tester.pumpAndSettle();
    expect(find.text('Es este'), findsNothing);
    bool isPaid() => container.read(recurringBillsProvider).single.isPaidIn(DateTime.now());
    expect((isPaid(), container.read(transactionsListProvider).length), (true, 2));

    await actions.deleteMovement(container.read(transactionsListProvider).firstWhere((t) => t.billId == 'b'));
    expect(isPaid(), isFalse);
    await tester.pumpWidget(const SizedBox());
    container.dispose(); // Stops the timer that waits for midnight
  });
}
