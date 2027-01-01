import 'package:cash_app/api_client.dart';
import 'package:cash_app/household_actions.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/pantry.dart';
import 'package:cash_app/pantry_view.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/shopping.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Someone else put the product on the list, and this device only finds out now.
class _SomeoneElse implements PantryActions {
  final Ref _ref;
  _SomeoneElse(this._ref);
  @override
  Future<void> setLevel(PantryItem item, PantryLevel level) async =>
      _ref.read(shoppingProvider.notifier).state = ShoppingList([ShoppingItem('theirs', item.name)]);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
  final today = DateTime(2026, 3, 10);
  late ProviderContainer container;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    container = ProviderContainer(overrides: [todayProvider.overrideWithValue(today)]);
    container.read(authSessionProvider.notifier).state = user;
  });
  tearDown(() => container.dispose());

  List<(String, PantryLevel, DateTime?)> pantry() =>
      [for (final i in container.read(pantryProvider)) (i.name, i.level, i.expiresOn)];

  test('what expires soon goes first, and what ran out does not expire', () {
    PantryItem item(String name, int day, [PantryLevel level = PantryLevel.enough]) =>
        PantryItem(name, name, level: level, expiresOn: DateTime(2026, 3, day));
    final items = [
      const PantryItem('Azúcar', 'Azúcar'), item('Atún', 18), item('Yogur', 17), item('Leche', 9), item('Pan', 1, PantryLevel.out)
    ];
    expect(sortedPantry(items, today).map((i) => i.name), ['Leche', 'Yogur', 'Atún', 'Azúcar', 'Pan']);
    expect(items.map((i) => i.daysLeft(today)), [null, 8, 7, -1, null]);
    expect(items.where((i) => i.expiresSoon(today)).single.name, 'Yogur');
    expect(items.where((i) => i.isExpired(today)).single.name, 'Leche');
  });

  test('a product is once in the pantry', () async {
    final actions = container.read(pantryActionsProvider);
    await actions.add(['Azúcar', 'azucar', 'Arroz']);
    await actions.add(['ARROZ']);
    expect(pantry().map((i) => i.$1), ['Azúcar', 'Arroz']);
    final rice = container.read(pantryProvider).last;
    await expectLater(actions.update(PantryItem(rice.id, 'Azucar')), throwsA(isA<CashActionException>()));
    await actions.setLevel(rice, PantryLevel.low);
    await actions.update(PantryItem(rice.id, 'arroz', expiresOn: DateTime(2026, 5, 2)));
    expect(pantry().last, ('arroz', PantryLevel.low, DateTime(2026, 5, 2)));
    expect(deviceData(user.email)['pantry'].last, {'id': rice.id, 'name': 'arroz', 'level': 1, 'expiresOn': '2026-05-02'});
  });

  testWidgets('what someone else put on the list is not repeated', (tester) async {
    await LocalPantry(user.email).save(const [PantryItem('1', 'Leche')]);
    final device = ProviderContainer(overrides: [
      todayProvider.overrideWithValue(today),
      pantryActionsProvider.overrideWith(_SomeoneElse.new),
    ]);
    addTearDown(device.dispose);
    device.read(authSessionProvider.notifier).state = user;
    await tester.pumpWidget(UncontrolledProviderScope(
        container: device, child: const MaterialApp(home: PantryPage())));
    await tester.tap(find.byTooltip('Cuánto queda de Leche'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Se acabó').last);
    await tester.pumpAndSettle();
    expect(device.read(shoppingProvider).items.map((i) => i.id), ['theirs']);
  });

  testWidgets('what runs out goes to the shopping list, and comes back when it is bought', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MaterialApp(home: PantryPage())));
    Future<void> choose(String name, String level) async {
      await tester.tap(find.byTooltip('Cuánto queda de $name'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(level).last);
      await tester.pumpAndSettle();
    }

    List<String> shopping() => [for (final i in container.read(shoppingProvider).items) i.name];

    await tester.enterText(find.byType(TextField), '2 kg de arroz, Leche, Jabón');
    await tester.tap(find.byTooltip('Agregar'));
    await tester.pumpAndSettle();
    expect(pantry().map((i) => i.$1), ['arroz', 'Leche', 'Jabón']);

    await container.read(shoppingActionsProvider).add(const [ShoppingItem('', 'jabon')]);
    await choose('Leche', 'Se acabó');
    expect(find.text('Leche está en la lista de compras.'), findsOneWidget);
    await choose('Jabón', 'Queda poco');
    expect(shopping(), ['jabon', 'Leche']);

    // By mistake: there was enough soap.
    await choose('Jabón', 'Hay');
    await tester.tap(find.text('Quitar'));
    await tester.pumpAndSettle();
    expect(shopping(), ['Leche']);

    // Someone took it off the list.
    await container.read(shoppingActionsProvider).delete(container.read(shoppingProvider).items.single);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pasar a la lista de compras (1)'));
    await tester.pumpAndSettle();
    expect(shopping(), ['Leche']);

    await container.read(shoppingActionsProvider).checkout('p', container.read(shoppingProvider).items,
        container.read(accountsProvider).first.name, 'Supermercado y Alimentación', 2);
    await tester.pumpAndSettle();
    expect(pantry().every((i) => i.$2 == PantryLevel.enough), isTrue);
    expect(shopping(), isEmpty);
    expect(CashStorageEngine.hasData(user.email), isTrue);
  });
}
