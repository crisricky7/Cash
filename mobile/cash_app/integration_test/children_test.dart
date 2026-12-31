import 'package:cash_app/api_client.dart';
import 'package:cash_app/chores.dart';
import 'package:cash_app/chores_view.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _email = 'children@example.com';

/// Without a server, as in the published app. A release build ignores the text that a test sends, so there
/// tool/test_release.sh types the first name with the keyboard of the phone.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a child is added and stays on the phone', (tester) async {
    globalPrefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(overrides: [
      authSessionProvider.overrideWith((ref) => RegisteredUser(id: '1', fullName: 'Alex', email: _email, role: 'Titular', passwordHash: '')),
    ], child: const MaterialApp(home: Scaffold(body: SafeArea(child: ChoresView())))));
    await tester.pumpAndSettle();

    Future<void> openForm() async {
      await tester.tap(find.text('Agregar hijo/a'));
      await tester.pumpAndSettle();
    }

    Future<void> formCloses() async {
      for (var i = 0; i < 100 && find.byType(AlertDialog).evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(AlertDialog), findsNothing);
    }

    await openForm();
    if (kReleaseMode) {
      debugPrint('Type Mateo and Enter now');
    } else {
      await tester.enterText(find.byType(TextField), 'Mateo');
      await tester.testTextInput.receiveAction(TextInputAction.done);
    }
    await formCloses();
    expect(find.text('Mateo'), findsOneWidget);

    await openForm();
    tester.widget<TextField>(find.byType(TextField)).controller!.text = '👧🏽 Sofía';
    await tester.tap(find.text('Guardar'));
    await formCloses();
    expect(find.text('👧🏽 Sofía'), findsOneWidget);

    await globalPrefs.reload();
    expect(LocalChores(_email).profiles().map((c) => c.name), ['Mateo', '👧🏽 Sofía']);
    await tester.pumpWidget(const SizedBox());
  }, skip: AppConfig.isShared);
}
