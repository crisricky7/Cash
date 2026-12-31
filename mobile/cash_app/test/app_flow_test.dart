import 'dart:convert';

import 'package:cash_app/family_view.dart';
import 'package:cash_app/household_actions.dart';
import 'package:cash_app/home_shell.dart';
import 'package:cash_app/main.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _users = 'cash_prod_users_v2';
const _email = 'alex@example.com';

void main() {
  Future<void> usePrefs(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    globalPrefs = await SharedPreferences.getInstance();
  }

  test('plain-text passwords from older versions are replaced by a hash', () async {
    await usePrefs({
      _users: jsonEncode([
        {'id': '1', 'fullName': 'Alex', 'email': _email, 'password': 'old-pass', 'role': 'Usuario'}
      ])
    });

    await CashStorageEngine.migratePlainTextPasswords();

    expect(globalPrefs.getString(_users), isNot(contains('old-pass')));
    final user = CashStorageEngine.getRegisteredUsers().single;
    expect(await PasswordHasher.verify('old-pass', user.passwordHash), isTrue);
    expect(await PasswordHasher.verify('other', user.passwordHash), isFalse);
  });

  testWidgets('the key of the keyboard adds a person, and the household becomes a family', (tester) async {
    await usePrefs({});
    final user = RegisteredUser(id: '1', fullName: 'Alex', email: _email, passwordHash: '', role: 'Usuario');
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    await tester.pumpWidget(ProviderScope(
        overrides: [authSessionProvider.overrideWith((ref) => user)],
        child: const MaterialApp(home: Scaffold(body: FamilyView()))));
    expect(find.textContaining('Modo Personal'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Luis');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(CashStorageEngine.getMembers(_email).map((m) => m.name), ['Alex', 'Luis']);
    expect(find.textContaining('Modo Familiar'), findsOneWidget);
  });

  testWidgets('register, record an expense, pay a bill and undo it', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await usePrefs({});
    await tester.pumpWidget(const ProviderScope(child: CashApp()));

    // Hashing is real work, so it needs real time.
    Future<void> submit() async {
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithIcon(FilledButton, Icons.check_circle_outline));
        for (var i = 0; i < 100 && globalPrefs.getString('cash_u_${_email}_members') == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      });
      await tester.pumpAndSettle();
    }

    Future<void> codeSaved() async {
      await tester.tap(find.text('Ya lo guardé'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();
    }

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Alex Demo');
    await tester.enterText(fields.at(1), _email);
    await tester.enterText(fields.at(2), 'demo-pass');
    await tester.enterText(fields.at(3), 'demo-pass');
    expect(find.byType(CheckboxListTile), findsNothing);
    await submit();
    final code = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
    await codeSaved();
    expect(globalPrefs.getString(_users), isNot(contains(code)));
    expect(globalPrefs.getString(_users), isNot(contains('demo-pass')));

    double total() => CashStorageEngine.getAccounts(_email).fold(0.0, (s, a) => s + a.balance);

    await tester.enterText(find.byType(TextField).first, 'Sueldo 1,000.00');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(total(), 1000);

    final container = ProviderScope.containerOf(tester.element(find.byType(CompleteHomeShell)));
    container.read(recurringBillsProvider.notifier).state = [
      RecurringBillModel(id: 'b1', title: 'Internet', category: 'Servicios Básicos', amount: 30, dueDay: 5)
    ];
    container.read(navIndexProvider.notifier).state = 1;
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Pagar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrar pago'));
    await tester.pumpAndSettle();

    expect(total(), 970);
    expect(find.text('Pagado'), findsOneWidget);
    expect(CashStorageEngine.getTransactions(_email).first.categoryName, startsWith('Servicios Básicos'));

    // Editing the payment moves the balance, and its bill stays paid.
    container.read(navIndexProvider.notifier).state = 0;
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Internet'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Monto (USD)'), '35');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(total(), 965);
    expect(CashStorageEngine.getBills(_email).single.paidMonth, isNotNull);

    // Renaming a category reaches its movements and bills.
    final services = container.read(categoriesProvider).firstWhere((c) => c.name.startsWith('Servicios'));
    await container.read(householdActionsProvider).updateCategory(services,
        CategoryModel(id: services.id, name: 'Casa', type: 2, monthlyBudget: 36));
    await tester.pumpAndSettle();
    expect(CashStorageEngine.getTransactions(_email).first.categoryName, 'Casa');
    expect(CashStorageEngine.getBills(_email).single.category, 'Servicios Básicos');
    expect(find.text('Te quedan \$1.00 de \$36.00'), findsOneWidget);

    // Deleting asks first.
    Future<void> delete(String answer) async {
      await tester.tap(find.byTooltip('Eliminar Internet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(answer));
      await tester.pumpAndSettle();
    }
    await delete('Cancelar');
    expect(total(), 965);
    await delete('Eliminar');
    expect(total(), 1000);
    expect(CashStorageEngine.getBills(_email).single.paidMonth, isNull);

    // The recovery code changes a forgotten password.
    await tester.tap(find.byTooltip('Cerrar sesión'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('¿Olvidaste tu contraseña?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(1), code.toLowerCase());
    await tester.enterText(find.byType(TextField).at(2), 'new-demo-pass');
    await tester.enterText(find.byType(TextField).at(3), 'new-demo-pass');
    final before = globalPrefs.getString(_users);
    await tester.runAsync(() async {
      await tester.tap(find.text('Cambiar contraseña'));
      for (var i = 0; i < 100 && globalPrefs.getString(_users) == before; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    await tester.pumpAndSettle();
    await codeSaved();
    expect(find.byType(CompleteHomeShell), findsOneWidget);
    expect(total(), 1000);
  });
}
