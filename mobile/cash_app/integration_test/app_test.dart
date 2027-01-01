import 'package:cash_app/api_client.dart';
import 'package:cash_app/household_actions.dart';
import 'package:cash_app/home_shell.dart';
import 'package:cash_app/main.dart' as app;
import 'package:cash_app/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The whole app on a device against a running API:
/// flutter test integration_test --dart-define=CASH_API_URL=http://10.0.2.2:8080
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('create an account, record an expense and invite someone', (tester) async {
    expect(AppConfig.isShared, isTrue, reason: 'Set CASH_API_URL');

    // The progress bar never settles while the app talks to the server.
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 300 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final texts = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).nonNulls;
      expect(finder, findsWidgets, reason: 'The screen shows: ${texts.join(' | ')}');
    }

    // The keyboard of the phone opens at its own pace, and moves what the test is about to touch.
    Future<void> closeKeyboard() async {
      FocusManager.instance.primaryFocus?.unfocus();
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (i >= 5 && tester.view.viewInsets.bottom == 0) break;
      }
    }

    Future<void> tap(Finder finder) async {
      await waitFor(finder);
      // The keyboard of the phone can still be opening, and it covers what was visible.
      for (var i = 0; i < 20; i++) {
        await Scrollable.ensureVisible(tester.element(finder.first), alignment: 0.5);
        await tester.pump(const Duration(milliseconds: 300));
        if (finder.first.hitTestable().evaluate().isNotEmpty) break;
      }
      await tester.tap(finder.first);
      await tester.pump(const Duration(milliseconds: 500));
    }

    // An emulator is usually in English, and the app starts in the language of the device.
    await (await SharedPreferences.getInstance()).setString('cash_language', 'es');
    await app.main();
    await tap(find.text('Crear Cuenta'));
    final email = 'device${DateTime.now().microsecondsSinceEpoch}@example.com';
    for (final (label, text) in [
      ('Tu Nombre Completo', 'Eva Demo'),
      ('Correo Electrónico', email),
      ('Contraseña', 'demo-password'),
      ('Confirmar Contraseña', 'demo-password'),
    ]) {
      await tester.enterText(find.widgetWithText(TextField, label).first, text);
      await tester.pump();
    }
    await closeKeyboard();
    await tap(find.text('Crear cuenta'));
    await tap(find.text('Ya lo guardé'));

    await waitFor(find.text('Registro Rápido en 1 Línea'));
    await tester.enterText(find.byType(TextField).first, 'Supermercado 12.50');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(CompleteHomeShell)));
    // The list is below the edge of a small screen, so this asks for the data.
    for (var i = 0; i < 300 && container.read(transactionsListProvider).isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(container.read(transactionsListProvider).single.amount, 12.5);
    for (var i = 0; i < 300 && container.read(syncStatusProvider).pending > 0; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final status = container.read(syncStatusProvider);
    expect((status.pending, status.error), (0, null));

    await tap(find.text('Familia'));
    await tester.enterText(find.widgetWithText(TextField, 'Nombre del Familiar'), 'Luis');
    await tester.enterText(
        find.widgetWithText(TextField, 'Correo Electrónico del Familiar'), 'luis.$email');
    await closeKeyboard();
    await tap(find.text('Crear invitación'));
    for (var i = 0; i < 300 && container.read(pendingInvitationsProvider).isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(container.read(pendingInvitationsProvider).single.invitedName, 'Luis');
  });
}
