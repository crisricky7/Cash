import 'dart:io';

import 'package:cash_app/home_shell.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every tab opens on a small phone, with data in every list. A line that does not fit fails the test.
void main() {
  final user = RegisteredUser(id: '1', fullName: 'Ana Demo', email: 'ana@example.com', passwordHash: '', role: 'Usuario');

  setUpAll(() async {
    // The default test font has square letters, much wider than the real ones.
    final fonts = Directory('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts');
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      roboto.addFont(File('${fonts.path}/Roboto-$weight.ttf').readAsBytes().then(ByteData.sublistView));
    }
    await roboto.load();
  });

  testWidgets('every tab fits on a small phone', (tester) async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    final email = user.email;
    final bank = CashStorageEngine.getAccounts(email).first.name;
    final category = CashStorageEngine.getCategories(email).firstWhere((c) => c.type == 2).name;
    await CashStorageEngine.saveTransactions(email, [
      for (final (id, who) in [('1', 'Ana Demo'), ('2', 'Luis Demo')])
        TxItem(id: 't$id', description: 'Compra de la semana en el supermercado', amount: 1234.56, type: 2,
            categoryName: category, accountName: bank, memberName: who, memberId: id, date: DateTime.now()),
    ]);
    await CashStorageEngine.saveMembers(email, [
      ...CashStorageEngine.getMembers(email),
      HouseholdMember(id: '2', name: 'Luis Demo', email: ''),
    ]);
    await CashStorageEngine.saveInstallments(email, [
      CreditInstallmentModel(id: 'i', cardName: 'Visa', description: 'Refrigeradora', totalAmount: 1200, totalMonths: 12, paidMonths: 3)
    ]);
    await CashStorageEngine.saveGoals(email,
        [SavingsGoalModel(id: 'g', title: 'Viaje', targetAmount: 5000, currentAmount: 1500, deadline: '15/07/2030')]);
    await CashStorageEngine.saveBills(email,
        [RecurringBillModel(id: 'b', title: 'Seguro', category: category, amount: 90, dueDay: 5, everyMonths: 12, dueMonth: 6)]);

    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = user;
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const MaterialApp(home: CompleteHomeShell())));

    for (final (tab, part, text) in [
      (0, 0, 'Movimientos'),
      (1, 0, '4. Tipos de Gastos'),
      (2, 0, 'Refrigeradora'),
      (2, 1, 'Viaje'),
      (2, 2, 'Regla 50% Necesidades'),
      (3, 0, 'Para quedar a mano'),
      (4, 0, 'Tareas que dan tiempo de uso'),
    ]) {
      container.read(navIndexProvider.notifier).state = tab;
      container.read(copilotSubTabProvider.notifier).state = part;
      await tester.pumpAndSettle();
      final list = find.byType(ListView);
      var isThere = false;
      for (var i = 0; i < 20; i++) {
        isThere |= find.textContaining(text).evaluate().isNotEmpty;
        if (list.evaluate().isNotEmpty) await tester.drag(list.first, const Offset(0, -300));
        await tester.pump();
      }
      expect(isThere, isTrue, reason: 'Tab $tab shows "$text"');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Tab $tab');
    }
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });
}
