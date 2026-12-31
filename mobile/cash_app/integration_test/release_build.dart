import 'package:cash_app/reminders.dart';
import 'package:flutter_test/flutter_test.dart';

import 'children_test.dart' as children;
import 'receipt_test.dart' as receipt;
import 'reminders_test.dart' as reminders;

/// What tool/test_release.sh runs inside a release build. It is a normal app start, so the results go to the log.
void main() {
  children.main();
  reminders.main();
  receipt.main();

  testWidgets('one reminder stays, for the script to see it arrive', (tester) async {
    final device = PhoneReminders();
    await device.replaceAll([
      (id: 1, at: DateTime.now().add(const Duration(seconds: 30)), title: 'Mañana vence un pago', body: 'Luz'),
    ]);
    expect(await device.scheduled, 1);
  });
}
