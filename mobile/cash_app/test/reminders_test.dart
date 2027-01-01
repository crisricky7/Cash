import 'package:cash_app/chores.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/reminders.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeDevice implements ReminderDevice {
  bool allows = true;
  Duration delay = Duration.zero;
  final calls = <List<Reminder>>[];
  @override
  bool get isSupported => true;
  @override
  Future<bool> askPermission() async => allows;
  @override
  Future<void> replaceAll(List<Reminder> reminders) async {
    calls.add(reminders);
    await Future<void>.delayed(delay);
  }
}

RecurringBillModel _bill(String title, int day, {String? paid, int every = 1, int month = 1, bool isIncome = false}) =>
    RecurringBillModel(
        id: title, title: title, category: 'Casa', amount: 40, dueDay: day, paidMonth: paid, everyMonths: every, dueMonth: month, isIncome: isIncome);

void main() {
  final now = DateTime(2026, 2, 20, 10);
  List<(String, String, String)> plan(List<RecurringBillModel> bills, [List<CreditInstallmentModel> cards = const []]) => [
        for (final r in plannedReminders(bills, cards, const [], now)) ('${r.at}'.substring(0, 16), r.title, r.body)
      ];

  test('each payment is announced the day before and on its day', () {
    expect(plan([_bill('Luz', 21), _bill('Agua', 21, paid: '2026-02'), _bill('Sueldo', 25, isIncome: true)]), [
      // Son las 10, pero el teléfono puede no haber mostrado todavía el aviso de las 9.
      ('2026-02-20 09:00', 'Mañana vence un pago', 'Luz'),
      ('2026-02-21 09:00', 'Hoy vence un pago', 'Luz'),
      ('2026-03-20 09:00', 'Mañana vencen 2 pagos', 'Luz, Agua'),
      ('2026-03-21 09:00', 'Hoy vencen 2 pagos', 'Luz, Agua'),
      ('2026-04-20 09:00', 'Mañana vencen 2 pagos', 'Luz, Agua'),
      ('2026-04-21 09:00', 'Hoy vencen 2 pagos', 'Luz, Agua'),
    ]);
    expect(plan([_bill('Seguro', 1, every: 12, month: 3)]).map((r) => r.$1), ['2026-02-28 09:00', '2026-03-01 09:00']);
  });

  test('installments stop when the purchase is paid', () {
    CreditInstallmentModel card(int paid) => CreditInstallmentModel(
        id: 'c', cardName: 'Visa', description: 'Silla', totalAmount: 120, totalMonths: 12, paidMonths: paid, cutOffDay: 15, paymentDueDay: 25);
    expect(plan(const [], [card(10)]).map((r) => r.$1),
        ['2026-02-24 09:00', '2026-02-25 09:00', '2026-03-24 09:00', '2026-03-25 09:00']);
    expect(plan(const [], [card(12)]), isEmpty);
  });

  test('loans are announced on their date', () {
    final loans = [
      AccountModel(id: 'r', name: 'Rosa', type: AccountModel.loanType, balance: -300, dueDate: DateTime(2026, 4, 2)),
      AccountModel(id: 'j', name: 'Juan', type: AccountModel.loanType, balance: 0, dueDate: DateTime(2026, 4, 2)),
    ];
    expect(plannedReminders(const [], const [], const [], now, loans: loans).map((r) => ('${r.at}'.substring(0, 16), r.body)),
        [('2026-04-01 09:00', 'Deuda con Rosa'), ('2026-04-02 09:00', 'Deuda con Rosa')]);
  });

  test('a phone never gets more reminders than it can keep', () {
    final all = plannedReminders([for (var d = 1; d <= 28; d++) _bill('Pago $d', d)], const [], const [], now);
    expect(all, hasLength(50));
    expect(all.map((r) => r.id).toSet(), hasLength(50));
  });

  test('each day announces the chores that are left', () {
    // Friday.
    List<(String, String)> chores(List<ChildProfile> children, {int at = 16 * 60}) =>
        [for (final r in choreReminders(children, now, at)) ('${r.at}'.substring(5, 16), r.body)];
    expect(chores(const [ChildProfile(id: 'e', name: 'Emma')]), isEmpty);

    final plan = chores(const [
      ChildProfile(id: 'e', name: 'Emma', chores: [
        Chore('1', 'Leer', 10, ChoreRepeat.daily, status: ChoreStatus.approved),
        Chore('2', 'Deberes', 10, ChoreRepeat.daily, days: 31, status: ChoreStatus.rejected),
        Chore('3', 'Barrer', 10, ChoreRepeat.weekly, status: ChoreStatus.approved),
        Chore('4', 'Pintar', 10, ChoreRepeat.once, status: ChoreStatus.approved),
      ]),
      ChildProfile(id: 'l', name: 'Leo', chores: [Chore('5', 'Regar', 10, ChoreRepeat.weekly)]),
    ], at: 7 * 60 + 30);
    expect(plan.take(4), [
      ('02-20 07:30', 'Emma: Deberes • Leo: Regar'),
      ('02-21 07:30', 'Emma: Leer • Leo: Regar'),
      ('02-22 07:30', 'Emma: Leer • Leo: Regar'),
      ('02-23 07:30', 'Emma: Leer, Deberes, Barrer • Leo: Regar'),
    ]);
    expect(plan, hasLength(14));
    expect(chores([ChildProfile(id: 'e', name: 'Emma', requests: [ChoreRequest('r', 'Leer', 10, now)])]).first.$2, 'Por aprobar: 1');
  });

  test('the chores follow the day of the household, and the hour is the one of the phone', () {
    // Saturday at 00:30 on the phone, still Friday at home.
    final night = DateTime(2026, 2, 21, 0, 30);
    final plan = choreReminders([
      ChildProfile(
          id: 'e',
          name: 'Emma',
          limits: UseLimits(utcOffsetMinutes: night.timeZoneOffset.inMinutes - 180),
          chores: const [Chore('1', 'Deberes', 10, ChoreRepeat.daily, days: 31)]),
    ], night, 60);
    expect(plan.take(2).map((r) => r.at), [DateTime(2026, 2, 21, 1), DateTime(2026, 2, 24, 1)]);
  });

  test('a reminder of chores never replaces one of a payment or one at another time', () {
    const emma = [ChildProfile(id: 'e', name: 'Emma', chores: [Chore('1', 'Leer', 10, ChoreRepeat.daily)])];
    final ids = [
      for (final at in [0, 1, 23 * 60 + 59]) ...choreReminders(emma, DateTime(2037, 12, 31), at).map((r) => r.id),
    ];
    expect(ids.toSet(), hasLength(42));
    expect(ids.every((id) => id < 0 && id >= -0x80000000), isTrue);
  });

  testWidgets('the daily reminder of the chores is apart from the one of the payments', (tester) async {
    final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    await CashStorageEngine.saveBills(user.email, [_bill('Luz', 28)]);
    final device = _FakeDevice()..allows = false;
    final container = ProviderContainer(overrides: [
      reminderDeviceProvider.overrideWithValue(device),
      clockProvider.overrideWithValue(() => now),
    ]);
    container.read(authSessionProvider.notifier).state = user;
    final actions = container.read(choreActionsProvider);
    await actions.addChild('Emma');
    await actions.addChore([container.read(childrenProvider).single.id], 'Leer', 10, ChoreRepeat.daily);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            home: Scaffold(body: Consumer(builder: (_, ref, __) {
          ref.watch(reminderSyncProvider);
          return const Column(children: [ChoreReminderSwitch(), RemindersSwitch()]);
        })))));
    Future<List<String>> after(Finder tapped) async {
      await tester.tap(tapped);
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      return device.calls.last.map((r) => r.title).toSet().toList();
    }

    await tester.tap(find.byType(Switch).first);
    await tester.pump();
    expect(find.textContaining('Permite las notificaciones'), findsOneWidget);
    expect(device.calls, isEmpty);

    device.allows = true;
    expect(await after(find.byType(Switch).first), ['Tareas de hoy']);
    expect(device.calls.last, hasLength(14));
    expect(device.calls.last.first.at, DateTime(2026, 2, 20, 16));
    expect(find.textContaining('desde las 16:00'), findsOneWidget);
    expect(globalPrefs.getInt('cash_chore_reminder_v1'), 960);

    // Reading the same chores again leaves the phone alone.
    final before = device.calls.length;
    await actions.refresh();
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(device.calls.length, before);

    await actions.completeChore(container.read(childrenProvider).single.chores.single);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(device.calls.length, before + 1);
    expect(device.calls.last.first.at, DateTime(2026, 2, 21, 16));

    expect(await after(find.byType(Switch).last), containsAll(['Tareas de hoy', 'Hoy vence un pago']));
    device.calls.clear();
    expect(await after(find.byType(Switch).first), isNot(contains('Tareas de hoy')));
    // The phone may not have shown one of the payments yet, so they are never removed.
    expect(device.calls.every((c) => c.any((r) => r.body == 'Luz')), isTrue);
    expect(globalPrefs.containsKey('cash_chore_reminder_v1'), isFalse);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  testWidgets('the switch schedules reminders and signing out removes them', (tester) async {
    final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    await CashStorageEngine.saveBills(user.email, [_bill('Luz', 28)]);
    final device = _FakeDevice()..allows = false;
    final container = ProviderContainer(overrides: [
      reminderDeviceProvider.overrideWithValue(device),
      clockProvider.overrideWithValue(() => now),
    ]);
    container.read(authSessionProvider.notifier).state = user;
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
            home: Scaffold(body: Consumer(builder: (_, ref, __) {
          ref.watch(reminderSyncProvider);
          return const RemindersSwitch();
        })))));

    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(find.textContaining('Permite las notificaciones'), findsOneWidget);
    expect(container.read(remindersOnProvider), isFalse);
    expect(device.calls, isEmpty);

    device.allows = true;
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(device.calls.single.first.body, 'Luz');

    container.read(recurringBillsProvider.notifier).state = [];
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(device.calls.last, isEmpty);

    // Se apagan justo después de un cambio, y el teléfono tarda en quitarlos.
    container.read(recurringBillsProvider.notifier).state = [_bill('Luz', 28)];
    await tester.pump();
    device.delay = const Duration(seconds: 3);
    await tester.tap(find.byType(Switch));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(container.read(remindersOnProvider), isFalse);
    expect(device.calls.last, isEmpty);
    device.delay = Duration.zero;

    // Otro hogar, cuyos datos todavía no llegan.
    await tester.tap(find.byType(Switch));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(device.calls.last, isNotEmpty);
    container.read(authSessionProvider.notifier).state =
        RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'otro@example.com', passwordHash: '', role: 'Usuario');
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(device.calls.last, isEmpty);

    final before = device.calls.length;
    container.read(authSessionProvider.notifier).state = null;
    await tester.pump();
    expect(device.calls.length, before + 1);
    // Abrir la app sin entrar no toca los avisos que ya estaban.
    await tester.pump(const Duration(seconds: 2));
    expect(device.calls.length, before + 1);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });
}
