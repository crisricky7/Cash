import 'dart:io';

import 'package:cash_app/api_client.dart';
import 'package:cash_app/household_actions.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Two people against a running API: CASH_TEST_API=http://localhost:5000 flutter test
final _url = Platform.environment['CASH_TEST_API'];

class _Person {
  final ProviderContainer container;
  final HouseholdActions actions;
  _Person._(this.container, this.actions);

  static Future<_Person> enter(ApiSession session) async {
    final api = ApiClient(baseUrl: _url!, token: () => session.token);
    final shared = Provider((ref) => SharedHouseholdActions(ref, api));
    final container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = session.user;
    final person = _Person._(container, container.read(shared));
    await person.refresh();
    return person;
  }

  T read<T>(ProviderListenable<T> provider) => container.read(provider);
  Future<void> refresh() async {
    await actions.refresh();
    expect(read(syncStatusProvider).error, isNull);
  }

  double balance(String account) =>
      read(accountsProvider).firstWhere((a) => a.name == account).balance;
}

void main() {
  test('two people share accounts, payments and plans', () async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    final run = DateTime.now().microsecondsSinceEpoch;
    final anonymous = ApiClient(baseUrl: _url!, token: () => null);
    final owner = await _Person.enter(await anonymous.register(
        'Ana Demo', 'ana$run@example.com', 'demo-password'));
    final memberEmail = 'luis$run@example.com';
    final link = await owner.actions.invite('Luis', memberEmail);
    expect(owner.read(pendingInvitationsProvider), hasLength(1));
    final member = await _Person.enter(await anonymous.register(
        'Luis Demo', memberEmail, 'demo-password',
        invitationToken: invitationTokenFrom(link)));
    expect(member.read(householdMembersProvider), hasLength(2));
    expect(member.read(canInviteProvider), isFalse);

    // Accounts: created by one, renamed by the other, without losing a movement in between.
    await owner.actions.addAccount('Banco', 'Banco', 500);
    await owner.actions.addAccount('Bolsillo', 'Efectivo', 0);
    await member.refresh();
    final food = member
        .read(categoriesProvider)
        .firstWhere((c) => c.name.startsWith('Supermercado'));
    TxItem expense(double amount) => TxItem(
        id: newLocalId(),
        description: 'Compras',
        amount: amount,
        type: 2,
        categoryName: food.name,
        accountName: 'Banco',
        memberName: 'ignored');
    await member.actions.addMovement(expense(20.25));
    final stale = owner.read(accountsProvider).firstWhere((a) => a.name == 'Banco');
    await owner.actions.updateAccount(stale, 'Banco Familiar', 'Banco', null);
    expect(owner.balance('Banco Familiar'), 479.75);
    final movement = owner.read(transactionsListProvider).single;
    expect((movement.memberName, movement.accountName, movement.description),
        ('Luis Demo', 'Banco Familiar', 'Compras'));

    // Transfer, and undo it from the other device.
    await owner.actions.addMovement(TxItem(
        id: newLocalId(),
        description: 'Cajero',
        amount: 100,
        type: 3,
        categoryName: 'Transferencia',
        accountName: 'Banco Familiar',
        destinationAccountName: 'Bolsillo',
        memberName: 'ignored'));
    await member.refresh();
    expect(member.balance('Bolsillo'), 100);
    final transfer =
        member.read(transactionsListProvider).firstWhere((t) => t.type == 3);
    expect((transfer.description, transfer.destinationAccountName),
        ('Cajero', 'Bolsillo'));
    await member.actions.deleteMovement(transfer);
    expect(member.balance('Bolsillo'), 0);

    // A bill can only be paid once, even from a device with old data.
    await owner.actions.addBill(RecurringBillModel(
        id: '', title: 'Internet', category: food.name, amount: 30, dueDay: 5));
    await member.refresh();
    final bill = member.read(recurringBillsProvider).single;
    await owner.actions.payBill(bill, 'Banco Familiar', food.name, 31.5);
    await expectLater(
        member.actions.payBill(bill, 'Banco Familiar', food.name, 30),
        throwsA(isA<CashActionException>()));
    expect(member.read(recurringBillsProvider).single.isPaidIn(DateTime.now()), isTrue);
    expect(member.balance('Banco Familiar'), 448.25);

    // Installments and goals.
    await member.actions.addInstallment(CreditInstallmentModel(
        id: '', cardName: 'Visa', description: 'TV', totalAmount: 100, totalMonths: 3, paidMonths: 0));
    await member.actions.payInstallment(
        member.read(installmentsProvider).single, 'Banco Familiar', food.name);
    final plan = member.read(installmentsProvider).single;
    expect((plan.paidMonths, plan.remainingBalance), (1, 66.67));
    await owner.actions.addGoal(SavingsGoalModel(
        id: '', title: 'Viaje', targetAmount: 300, currentAmount: 10, deadline: '15/08/2030'));
    await owner.actions.contributeToGoal(owner.read(savingsGoalsProvider).single, 25);
    await member.refresh();
    final goal = member.read(savingsGoalsProvider).single;
    expect((goal.currentAmount, goal.deadline), (35.0, '15/08/2030'));

    // Errors arrive as text for the person.
    final used = owner.read(accountsProvider).firstWhere((a) => a.name == 'Banco Familiar');
    await expectLater(
        owner.actions.deleteAccount(used),
        throwsA(isA<CashActionException>()
            .having((e) => e.message, 'message', contains('tiene movimientos'))));
    await expectLater(anonymous.login(memberEmail, 'wrong'),
        throwsA(isA<CashActionException>()
            .having((e) => e.message, 'message', 'Credenciales inválidas.')));
  }, skip: _url == null ? 'Set CASH_TEST_API' : false);

  test('an invitation can be pasted as a link or as a code', () {
    expect(invitationTokenFrom(invitationLink('ABC', 'a+b@example.com')), 'ABC');
    expect(invitationTokenFrom(' ABC '), 'ABC');
    expect(invitationTokenFrom(''), isNull);
  });
}
