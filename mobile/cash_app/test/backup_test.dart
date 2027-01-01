import 'dart:convert';

import 'package:cash_app/api_client.dart';
import 'package:cash_app/auth_screen.dart';
import 'package:cash_app/backup.dart';
import 'package:cash_app/files.dart';
import 'package:cash_app/household_actions.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/pantry.dart';
import 'package:cash_app/shopping.dart';
import 'package:cash_app/storage.dart';
import 'package:cash_app/today_view.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whoever picks a file always picks this one.
class _OneFile extends FileSelectorPlatform {
  final String text;
  _OneFile(this.text);

  @override
  Future<XFile?> openFile(
          {List<XTypeGroup>? acceptedTypeGroups, String? initialDirectory, String? confirmButtonText}) async =>
      XFile.fromData(utf8.encode(text));
}

void main() {
  RegisteredUser person(String id, String name, String email) => RegisteredUser(
      id: id, fullName: name, email: email, passwordHash: 'secret-hash', role: 'Usuario');
  final ana = person('1', 'Ana Demo', 'ana@example.com');
  final other = person('2', 'Ana Nueva', 'ana.nueva@example.com');

  /// Un dispositivo nuevo, con la cuenta de [user] vacía.
  Future<ProviderContainer> device(RegisteredUser user) async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    final container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = user;
    return container;
  }

  Future<String> usedBackup() async {
    final container = await device(ana);
    final account = container.read(accountsProvider).first.name;
    final actions = container.read(householdActionsProvider);
    await actions.addMovement(TxItem(
        id: 't1', description: 'Mercado', amount: 12.5, type: 2,
        categoryName: 'Transporte y Combustible', accountName: account, memberName: 'Ana Demo'));
    await actions.addBill(RecurringBillModel(
        id: 'b1', title: 'Seguro', category: 'Transporte y Combustible', amount: 240, dueDay: 15, everyMonths: 12, dueMonth: 3));
    await container.read(shoppingActionsProvider).add(const [ShoppingItem('', 'Leche')]);
    await container.read(pantryActionsProvider).add(['Arroz']);
    container.dispose();
    return Backup.of(ana.email, DateTime(2026, 12, 24)).text;
  }

  testWidgets('a backup moves everything to an account on another device', (tester) async {
    late String text;
    late ProviderContainer container;
    await tester.runAsync(() async {
      text = await usedBackup();
      container = await device(other);
    });
    expect(text, isNot(contains('secret-hash')));
    expect(container.read(transactionsListProvider), isEmpty);
    late WidgetRef ref;
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            home: Scaffold(body: Consumer(builder: (context, r, _) {
          ref = r;
          return TextButton(
              onPressed: () => restoreBackup(context, ref, Backup.parse(text)),
              child: const Text('Abrir'));
        })))));

    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.text('La copia es del 24/12/2026 y tiene 1 movimiento.'), findsOneWidget);
    await tester.tap(find.text('Restaurar'));
    await tester.pumpAndSettle();

    expect(find.text('Copia restaurada.'), findsOneWidget);
    expect(container.read(transactionsListProvider).single.amount, 12.5);
    expect(container.read(accountsProvider).first.balance, -12.5);
    final bill = container.read(recurringBillsProvider).single;
    expect((bill.title, bill.everyMonths, bill.dueMonth), ('Seguro', 12, 3));
    expect(container.read(shoppingProvider).items.single.name, 'Leche');
    expect(container.read(pantryProvider).single.name, 'Arroz');
    final member = container.read(householdMembersProvider).single;
    expect((member.id, member.name, member.email, member.isOwner), (other.id, 'Ana Nueva', other.email, true));
    expect(container.read(transactionsListProvider).single.memberName, 'Ana Nueva');

    // Ahora hay datos, así que se avisa que se reemplazan.
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reemplaza todo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  test('a file that is not a good backup changes nothing', () async {
    final good = jsonDecode(await usedBackup()) as Map<String, dynamic>;
    for (final text in ['', 'hola', '[]', '{"app":"otra"}', jsonEncode({...good, 'version': 3}), jsonEncode({...good, 'data': 3})]) {
      expect(() => Backup.parse(text), throwsA(isA<CashActionException>()), reason: text);
    }

    final before = Backup.of(ana.email, DateTime(2026)).text;
    final data = good['data'] as Map<String, dynamic>;
    for (final broken in [
      {...data}..remove('accounts'),
      {...data, 'tx': [3]},
      {...data, 'shopping': [{'name': 5}]},
    ]) {
      final backup = Backup.parse(jsonEncode({...good, 'data': broken}));
      await expectLater(backup.restore(ana), throwsA(isA<CashActionException>()));
      expect(Backup.of(ana.email, DateTime(2026)).text, before);
    }
  });

  test('a backup from a device reaches a server as it takes it, and leaves nothing behind', () async {
    final text = await usedBackup();
    await device(other);
    final before = {for (final key in globalPrefs.getKeys()) key: globalPrefs.get(key)};

    final data = await Backup.parse(text).forServer(other);

    final movement = data['movements'].single;
    expect((movement['description'], movement['amount'], movement['memberName']), ('Mercado', 12.5, 'Ana Nueva'));
    expect(data['accounts'].first['balance'], -12.5);
    expect((data['bills'].single['name'], data['bills'].single['everyMonths']), ('Seguro', 12));
    expect(data['shopping'].single['name'], 'Leche');
    expect(data['pantry'].single['name'], 'Arroz');
    expect({for (final key in globalPrefs.getKeys()) key: globalPrefs.get(key)}, before);
  });

  test('a backup of a shared household needs a server', () async {
    final household = {'accounts': [], 'movements': [{}, {}], 'other': 1, 'sri': [{'text': 'farmacia', 'type': 'health'}]};
    final copy = Backup.parse(Backup.shared(household, DateTime(2026, 12, 31)).text);
    expect((copy.isShared, copy.movements, copy.savedAt), (true, 2, DateTime(2026, 12, 31)));
    // What a person chose for the SRI is only for their own device.
    expect(copy.sri, household['sri']);
    expect(await copy.forServer(ana), {'accounts': [], 'movements': [{}, {}]});

    final container = await device(ana);
    final before = Backup.of(ana.email, DateTime(2026)).text;
    await expectLater(container.read(householdActionsProvider).restore(copy), throwsA(isA<CashActionException>()));
    expect(Backup.of(ana.email, DateTime(2026)).text, before);
    container.dispose();
  });

  test('a backup is due a month after the last one, when something changed', () {
    TxItem on(DateTime day) => TxItem(
        id: '$day', description: 'Mercado', amount: 1, type: 2, categoryName: '', accountName: '', memberName: '', date: day);
    final movements = [on(DateTime(2026, 11, 2, 9)), on(DateTime(2026, 12, 1, 18))];
    bool due(DateTime today, {DateTime? saved, DateTime? postponed, String now = 'changed'}) => needsBackup(
        LastBackup(saved: saved, fingerprint: 'copied', postponed: postponed), today, movements, () => now);

    expect(needsBackup(const LastBackup(), DateTime(2026, 12, 31), const [], () => 'changed'), isFalse);
    // Without any, something has to be a month old.
    expect(due(DateTime(2026, 12, 2)), isFalse);
    expect(due(DateTime(2026, 12, 3)), isTrue);
    final saved = DateTime(2026, 12, 1, 12);
    expect(due(DateTime(2026, 12, 31), saved: saved), isFalse);
    expect(due(DateTime(2027, 1, 1), saved: saved), isTrue);
    expect(due(DateTime(2027, 3, 1), saved: saved, now: 'copied'), isFalse);
    // "Not now" is for a month.
    final postponed = DateTime(2026, 12, 5, 12);
    expect(due(DateTime(2027, 1, 4), postponed: postponed), isFalse);
    expect(due(DateTime(2027, 1, 5), postponed: postponed), isTrue);
  });

  testWidgets('the first tab asks for a backup until there is one or the person says no', (tester) async {
    late ProviderContainer container;
    await tester.runAsync(() async => container = await device(ana));
    container.dispose();
    var now = DateTime(2026, 12, 1, 12);
    var closes = true;
    final files = <String, String>{};
    container = ProviderContainer(overrides: [
      clockProvider.overrideWithValue(() => now),
      saveTextFileProvider.overrideWithValue((button, name, text, mimeType) async {
        if (closes) return false;
        files[name] = text;
        return true;
      }),
    ]);
    addTearDown(container.dispose);
    container.read(authSessionProvider.notifier).state = ana;
    final account = container.read(accountsProvider).first.name;
    Future<void> spend(String id, DateTime date) => container.read(householdActionsProvider).addMovement(TxItem(
        id: id, description: 'Mercado', amount: 12.5, type: 2,
        categoryName: 'Transporte y Combustible', accountName: account, memberName: 'Ana Demo', date: date));
    Future<void> pass(int days) async {
      now = DateTime(now.year, now.month, now.day + days, 12);
      container.invalidate(todayProvider);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: ListView(children: const [BackupReminder(), BackupCard()])))));
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    final reminder = find.text('Guarda una copia de tus datos');
    await tester.runAsync(() => spend('t1', now));
    await pass(10);
    expect(reminder, findsNothing);
    await pass(21);
    expect(reminder, findsOneWidget);
    expect(find.textContaining('todavía no has guardado ninguna'), findsOneWidget);

    // Closing the options of the phone saves nothing.
    await tester.tap(find.text('Guardar una copia').first);
    await tester.pumpAndSettle();
    expect(reminder, findsOneWidget);
    expect(find.textContaining('Última copia'), findsNothing);

    await tester.tap(find.text('Ahora no'));
    await tester.pumpAndSettle();
    expect(reminder, findsNothing);
    await pass(31);
    expect(reminder, findsOneWidget);

    closes = false;
    await tester.tap(find.text('Guardar una copia').first);
    await tester.pumpAndSettle();
    expect(Backup.parse(files['casmy-2027-02-01.json']!).movements, 1);
    expect(reminder, findsNothing);
    expect(find.text('Última copia: 01/02/2027'), findsOneWidget);

    await pass(60);
    expect(reminder, findsNothing);
    // An invoice from before the backup is not in it.
    await tester.runAsync(() => spend('t2', DateTime(2026, 12, 20)));
    await tester.pumpAndSettle();
    expect(reminder, findsOneWidget);
    expect(find.textContaining('Tu última copia es del 01/02/2027'), findsOneWidget);
  });

  testWidgets('a browser that forgets is only for trying the app out', (tester) async {
    late ProviderContainer container;
    var now = DateTime(2026, 12, 1);
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      globalPrefs = await SharedPreferences.getInstance();
      container = ProviderContainer(overrides: [
        browserForgetsProvider.overrideWithValue(true),
        clockProvider.overrideWithValue(() => now),
      ]);
    });
    addTearDown(container.dispose);
    Future<void> show(Widget screen) async {
      await tester.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp(home: screen)));
      await tester.pumpAndSettle();
    }

    final first = find.text('Primero, agrega Casmy a tu pantalla de inicio');
    await show(const RealAuthScreen());
    expect(first, findsOneWidget);

    // Whoever already has an account here has to move the data.
    await tester.runAsync(() async {
      await CashStorageEngine.saveRegisteredUsers([ana]);
      await CashStorageEngine.initializeCleanWorkspaceForNewUser(ana);
    });
    await show(const SizedBox());
    await show(const RealAuthScreen());
    expect(first, findsNothing);
    container.read(authSessionProvider.notifier).state = ana;
    final move = find.text('Pasa Casmy a tu pantalla de inicio');
    await show(const Scaffold(body: BackupReminder()));
    expect(move, findsNothing);
    await tester.runAsync(() => container.read(householdActionsProvider).addMovement(TxItem(
        id: 't1', description: 'Mercado', amount: 5, type: 2, categoryName: 'Transporte y Combustible',
        accountName: container.read(accountsProvider).first.name, memberName: ana.fullName, date: now)));
    await tester.pumpAndSettle();
    expect(move, findsOneWidget);
    expect(find.text('Guardar una copia'), findsOneWidget);

    await tester.tap(find.text('Ahora no'));
    await tester.pumpAndSettle();
    expect(move, findsNothing);
    now = now.add(const Duration(days: 7));
    container.invalidate(todayProvider);
    await tester.pumpAndSettle();
    expect(move, findsOneWidget);
  });

  testWidgets('an empty account can bring a backup from the first screen', (tester) async {
    late ProviderContainer container;
    await tester.runAsync(() async {
      FileSelectorPlatform.instance = _OneFile(await usedBackup());
      container = await device(other);
    });
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MaterialApp(home: Scaffold(body: TodayDashboardView()))));
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(RestoreButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restaurar'));
    await tester.pumpAndSettle();
    expect(find.text('Copia restaurada.'), findsOneWidget);
    expect(find.byType(RestoreButton), findsNothing);
    expect(container.read(transactionsListProvider).single.description, 'Mercado');
    expect(container.read(lastBackupProvider).saved, DateTime(2026, 12, 24));
  });

  test('a backup from when the app was called Cash still opens', () {
    final backup = Backup.parse(
        '{"app":"cash","version":1,"savedAt":"2026-12-24T18:00:00.000Z","data":{"tx":[{"id":"t1"}]}}');
    expect(backup.movements, 1);
  });
}
