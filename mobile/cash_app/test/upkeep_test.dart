import 'package:cash_app/backup.dart';
import 'package:cash_app/household_actions.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/reminders.dart';
import 'package:cash_app/storage.dart';
import 'package:cash_app/upkeep.dart';
import 'package:cash_app/upkeep_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

UpkeepItem _item(String title, DateTime? due, {UpkeepKind kind = UpkeepKind.maintenance, int every = 0, int notice = 0}) =>
    UpkeepItem(title, title, kind, dueDate: due, everyMonths: every, noticeDays: notice);

void main() {
  test('the next date follows the day it was done, or the expiry date', () {
    final tank = _item('Cisterna', DateTime(2026, 3, 1), every: 6);
    expect(tank.nextAfter(DateTime(2026, 3, 20)), DateTime(2026, 9, 20));
    expect(tank.nextAfter(DateTime(2026, 8, 31)), DateTime(2027, 2, 28));
    expect(_item('Pintar', DateTime(2026, 3, 1)).nextAfter(DateTime(2026, 3, 1)), isNull);

    final insurance = _item('Seguro', DateTime(2026, 3, 15), kind: UpkeepKind.expiry, every: 12);
    expect(insurance.nextAfter(DateTime(2026, 3, 1)), DateTime(2027, 3, 15));
    // Renewed two years late.
    expect(insurance.nextAfter(DateTime(2028, 3, 20)), DateTime(2029, 3, 15));
  });

  test('something needs attention from its notice days on', () {
    final now = DateTime(2026, 5, 10, 18);
    bool needs(DateTime? due, int notice) => _item('x', due, notice: notice).needsAttention(now);
    expect([needs(DateTime(2026, 5, 17), 7), needs(DateTime(2026, 5, 18), 7), needs(DateTime(2026, 5, 9), 0), needs(null, 90)],
        [true, false, true, false]);
  });

  test('each day has one reminder with everything of the home', () {
    final now = DateTime(2026, 2, 20, 10);
    final plan = upkeepReminders([
      _item('Filtro', DateTime(2026, 2, 27)),
      _item('Extintor', DateTime(2026, 2, 27), notice: 7),
      _item('Pasaporte', DateTime(2026, 3, 29), kind: UpkeepKind.expiry, notice: 30),
      _item('Cisterna', DateTime(2026, 2, 1), notice: 7),
      _item('Pintar', null, notice: 7),
    ], now);
    expect(plan.map((r) => ('${r.at}'.substring(0, 16), r.body)), [
      ('2026-02-20 09:00', 'Pronto: Extintor (27/02)'),
      ('2026-02-27 09:00', 'Hoy: Filtro, Extintor • Pronto: Pasaporte (29/03)'),
      ('2026-03-29 09:00', 'Hoy: Pasaporte'),
    ]);
  });

  test('with the payments, the phone keeps the nearest ones and no number repeats', () {
    final now = DateTime(2026, 2, 1);
    final payments = plannedReminders([
      for (var d = 1; d <= 28; d++)
        RecurringBillModel(id: '$d', title: 'Pago $d', category: 'Casa', amount: 40, dueDay: d)
    ], const [], const [], now);
    final upkeep = upkeepReminders([
      for (var d = 1; d <= 20; d++) _item('Cosa $d', DateTime(2026, 2, d)),
      _item('Lejos', DateTime(2065, 12, 31)),
    ], now);
    final all = nearestReminders(payments, upkeep);
    expect(all, hasLength(50));
    expect(all.map((r) => r.id).toSet(), hasLength(50));
    expect(all.where((r) => r.body.startsWith('Hoy: Cosa')), hasLength(greaterThan(15)));
    expect(all.last.at, DateTime(2026, 2, 17, 9));
    expect(all.any((r) => r.body.contains('Lejos')), isFalse);
    expect(upkeep.last.id, lessThan(0x80000000));
  });

  testWidgets('a maintenance is added from an idea, done with its cost, and stays in the backup', (tester) async {
    final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    final container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = user;
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const MaterialApp(home: UpkeepPage())));
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Ideas de mantenimiento'));
    await tap(find.text('Recargar el extintor'));
    // No date is made up.
    await tap(find.text('Guardar'));
    expect(find.text('Escribe un nombre y elige la fecha.'), findsOneWidget);
    await tap(find.textContaining('elegir fecha'));
    await tap(find.text('OK'));
    await tap(find.text('Guardar'));
    final today = DateUtils.dateOnly(DateTime.now());
    final added = container.read(upkeepProvider).single;
    expect((added.title, added.dueDate, added.everyMonths, added.noticeDays), ('Recargar el extintor', today, 12, 7));
    expect(find.text('Por atender'), findsOneWidget);
    expect(find.text('Toca hoy'), findsOneWidget);

    await tap(find.text('Ya se hizo'));
    await tester.enterText(find.widgetWithText(TextField, 'Costo en USD (opcional)'), '0');
    await tester.pumpAndSettle();
    await tap(find.text('Guardar'));
    expect(find.text('Escribe un costo válido, o déjalo vacío.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Costo en USD (opcional)'), '18,50');
    await tap(find.text('Guardar'));
    final done = container.read(upkeepProvider).single;
    expect((done.lastDoneOn, done.dueDate), (today, added.nextAfter(today)));
    expect(find.text('Más adelante'), findsOneWidget);
    final movement = container.read(transactionsListProvider).single;
    expect((movement.description, movement.amount, movement.type, DateUtils.dateOnly(movement.date)),
        ('Recargar el extintor', 18.5, 2, today));

    final copy = Backup.of(user.email, DateTime.now());
    await container.read(upkeepActionsProvider).delete(done);
    expect(container.read(upkeepProvider), isEmpty);
    await container.read(householdActionsProvider).restore(Backup.parse(copy.text));
    expect(container.read(upkeepProvider).single.title, 'Recargar el extintor');
    expect(deviceData(user.email)['upkeep'].single['dueDate'], AccountModel.dateText(done.dueDate));
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });
}
