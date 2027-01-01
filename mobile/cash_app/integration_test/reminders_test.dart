import 'package:cash_app/reminders.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// The phone accepts the reminders and keeps only the last ones.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reminders are scheduled and replaced', (tester) async {
    final device = PhoneReminders();
    Reminder inDays(int days) => (
          id: days,
          at: DateTime.now().add(Duration(days: days)),
          title: 'Mañana vence un pago',
          body: 'Luz',
        );

    await device.replaceAll([inDays(1), inDays(2), inDays(3)]);
    expect(await device.scheduled, 3);
    // One of the chores has a negative number.
    await device.replaceAll([
      inDays(1),
      (id: -35000000, at: DateTime.now().add(const Duration(days: 14)), title: 'Tareas de hoy', body: 'Emma: Leer'),
    ]);
    expect(await device.scheduled, 2);
    await device.replaceAll([inDays(1), inDays(2), inDays(3)]);
    // The third one stays, and one whose time has passed is not scheduled.
    await device.replaceAll([inDays(-1), inDays(3), inDays(5)]);
    expect(await device.scheduled, 2);
    await device.replaceAll(const []);
    expect(await device.scheduled, 0);
  });
}
