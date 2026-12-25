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
