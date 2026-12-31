import 'package:cash_app/chores.dart';
import 'package:cash_app/chores_view.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _email = 'children@example.com';

/// Without a server, as in the published app.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a child is added and stays on the phone', (tester) async {
    globalPrefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(overrides: [
      authSessionProvider.overrideWith((ref) => RegisteredUser(id: '1', fullName: 'Alex', email: _email, role: 'Titular', passwordHash: '')),
    ], child: const MaterialApp(home: Scaffold(body: SafeArea(child: ChoresView())))));
    await tester.pumpAndSettle();
    for (final name in ['Mateo', '👧🏽 Sofía']) {
      await tester.tap(find.text('Agregar hijo/a'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), name);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
    }
    await globalPrefs.reload();
    expect(LocalChores(_email).profiles().map((c) => c.name), ['Mateo', '👧🏽 Sofía']);
    await tester.pumpWidget(const SizedBox());
  });
}
