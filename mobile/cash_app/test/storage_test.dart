import 'dart:convert';

import 'package:cash_app/home_shell.dart';
import 'package:cash_app/main.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _email = 'ana@example.com';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
  });

  group('what is saved comes back the same', () {
    void roundTrip<T>(String name, T item, Future<void> Function(String, List<T>) save, List<T> Function(String) load,
        Map<String, dynamic> Function(T) json) {
      test(name, () async {
        expect(load(_email), isEmpty);
        await save(_email, [item]);
        final loaded = load(_email).single;
        expect(json(loaded), json(item));
        // A forgotten field would be missing from both sides, so every value must be set.
        expect(json(loaded).values, everyElement(isNotNull));
        expect(load('other@example.com'), isEmpty);
      });
    }

    roundTrip('accounts', AccountModel(id: 'a', name: 'Rosa', type: AccountModel.loanType, balance: -12.34, dueDate: DateTime(2027, 1, 5)),
        CashStorageEngine.saveAccounts, CashStorageEngine.getAccounts, (a) => a.toJson());
    roundTrip('categories', CategoryModel(id: 'c', name: 'Salud', type: 2, monthlyBudget: 80.5, bucket503020: 'Gustos (30%)'),
        CashStorageEngine.saveCategories, CashStorageEngine.getCategories, (c) => c.toJson());
    roundTrip('movements', TxItem(
            id: 't', description: 'Retiro "caja"', amount: 20.05, type: 3, categoryName: 'Transferencia', accountName: 'Banco',
            destinationAccountName: 'Efectivo', memberName: 'Ana', memberId: '1', date: DateTime(2026, 12, 31, 23, 59), billId: 'b', installmentId: 'i'),
        CashStorageEngine.saveTransactions, CashStorageEngine.getTransactions, (t) => t.toJson());
    roundTrip('installments', CreditInstallmentModel(
            id: 'i', cardName: 'Visa', description: 'Silla', totalAmount: 100, totalMonths: 3, paidMonths: 1, cutOffDay: 14, paymentDueDay: 29),
        CashStorageEngine.saveInstallments, CashStorageEngine.getInstallments, (i) => i.toJson());
    roundTrip('goals', SavingsGoalModel(id: 'g', title: 'Viaje', targetAmount: 500, currentAmount: 50.5, deadline: '15/07/2027'),
        CashStorageEngine.saveGoals, CashStorageEngine.getGoals, (g) => g.toJson());
    roundTrip('bills', RecurringBillModel(
            id: 'b', title: 'Seguro', category: 'Salud', amount: 90, dueDay: 31, paidMonth: '2026-12', everyMonths: 12, dueMonth: 6),
        CashStorageEngine.saveBills, CashStorageEngine.getBills, (b) => b.toJson());
    roundTrip('members', HouseholdMember(id: 'm', name: 'Luis', email: 'luis@example.com', isOwner: true),
        CashStorageEngine.saveMembers, CashStorageEngine.getMembers, (m) => m.toJson());
  });

  testWidgets('only the right password logs in', (tester) async {
    final user = RegisteredUser(
        id: '1', fullName: 'Ana Demo', email: _email, passwordHash: (await tester.runAsync(() => PasswordHasher.hash('demo-pass')))!, role: 'Usuario');
    await CashStorageEngine.saveRegisteredUsers([user]);
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(user);
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: CashApp()));
    await tester.pumpAndSettle();

    Future<void> logIn(String password, Finder result) async {
      await tester.enterText(find.widgetWithText(TextField, 'Correo Electrónico'), _email);
      await tester.enterText(find.widgetWithText(TextField, 'Contraseña'), password);
      // Hashing is real work, so it needs real time.
      await tester.runAsync(() async {
        await tester.tap(find.byWidgetPredicate((w) => w is FilledButton).first);
        for (var i = 0; i < 100 && result.evaluate().isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(result, findsOneWidget);
    }

    await logIn('wrong-pass', find.textContaining('incorrect'));
    expect(find.byType(CompleteHomeShell), findsNothing);
    await logIn('demo-pass', find.byType(CompleteHomeShell));
    expect(jsonDecode(globalPrefs.getString('cash_prod_users_v2')!), hasLength(1));
  });
}
