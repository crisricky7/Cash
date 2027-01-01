import 'dart:async';
import 'dart:io';

import 'package:cash_app/api_client.dart';
import 'package:cash_app/backup.dart';
import 'package:cash_app/chores.dart';
import 'package:cash_app/household_actions.dart';
import 'package:cash_app/language.dart';
import 'package:cash_app/loans.dart';
import 'package:cash_app/models.dart';
import 'package:cash_app/movements.dart';
import 'package:cash_app/offline.dart';
import 'package:cash_app/planning.dart';
import 'package:cash_app/providers.dart';
import 'package:cash_app/pantry.dart';
import 'package:cash_app/shopping.dart';
import 'package:cash_app/upkeep.dart';
import 'package:cash_app/sri_expenses.dart';
import 'package:cash_app/storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Two people against a running API: CASH_TEST_API=http://localhost:5000 flutter test
final _url = Platform.environment['CASH_TEST_API'];

final _refProvider = Provider<Ref>((ref) => ref);

enum _Network { on, off, losesAnswers, onlySends }

/// The real client, with a connection that the test can cut.
class _TestApi extends ApiClient {
  _Network network = _Network.on;
  Completer<void>? hold; // While set, requests wait for it
  final List<String> loaded = [];
  _TestApi({required super.token}) : super(baseUrl: _url!);

  Future<dynamic> _through(Future<dynamic> Function() send) async {
    const lost = CashActionException('No connection', noConnection: true);
    if (network == _Network.off) throw lost;
    await hold?.future;
    final answer = await send();
    if (network == _Network.losesAnswers) throw lost;
    return answer;
  }

  @override
  Future<dynamic> get(String path) {
    loaded.add(path);
    return network == _Network.onlySends
        ? throw const CashActionException('No connection', noConnection: true)
        : _through(() => super.get(path));
  }
  @override
  Future<dynamic> post(String path, Map<String, dynamic> body) =>
      _through(() => super.post(path, body));
  @override
  Future<dynamic> delete(String path) => _through(() => super.delete(path));
}

class _Person {
  final ProviderContainer container;
  final HouseholdActions actions;
  final _TestApi api;
  _Person._(this.container, this.actions, this.api);

  static Future<_Person> enter(ApiSession session) async {
    // Joining or leaving a household saves a new session.
    final api = _TestApi(token: () {
      final saved = ApiSession.load();
      return saved?.user.id == session.user.id ? saved!.token : session.token;
    });
    final shared = Provider((ref) => SharedHouseholdActions(ref, api));
    final container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = session.user;
    final person = _Person._(container, container.read(shared), api);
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

TxItem _expense(double amount, String category, [String account = 'Banco']) => TxItem(
    id: newLocalId(),
    description: 'Compras',
    amount: amount,
    type: 2,
    categoryName: category,
    accountName: account,
    memberName: 'ignored');

void main() {
  late ApiClient anonymous;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    globalPrefs = await SharedPreferences.getInstance();
    anonymous = ApiClient(baseUrl: _url ?? '', token: () => null);
  });

  test('a child earns and uses minutes from a linked device', () async {
    final run = DateTime.now().microsecondsSinceEpoch;
    final parent = await _Person.enter(await anonymous.register(
        'Ana Demo', 'chores$run@example.com', 'demo-password'));
    final chores = SharedChoreActions(parent.container.read(_refProvider), parent.api,
        refresh: parent.actions.refresh);
    ChildProfile child() => parent.read(childrenProvider).single;

    await chores.addChild('Emma');
    await chores.addChore([child().id], 'Leer', 20, ChoreRepeat.daily);
    final code = await chores.linkCode(child());
    final device = await ChildDevice.link(anonymous, code.toLowerCase());
    expect(ChildDevice.load()?.token, device.token);
    final emma = ChildDeviceActions(device,
        api: ApiClient(baseUrl: _url!, token: () => device.token));

    await emma.markDone((await emma.load()).chores.single);
    await parent.refresh();
    expect(child().hasLinkedDevice, isTrue);
    await chores.review(child().requests.single, approve: true);
    expect(child().balanceMinutes, 20);

    await emma.startTimer();
    final using = await emma.load();
    expect(using.available(DateTime.now()).inSeconds, inInclusiveRange(1100, 1200));
    expect(emma.lastSeen()?.timerEndsAt, using.timerEndsAt);
    await parent.refresh();
    await chores.stopTimer(child());
    expect((await emma.load()).balanceMinutes, 19);

    await chores.unlinkDevices(child());
    await expectLater(emma.load(),
        throwsA(isA<CashActionException>().having((e) => e.sessionExpired, 'closed', isTrue)));
  }, skip: _url == null ? 'Set CASH_TEST_API' : false);

  test('everything is downloaded again only when it may have changed', () async {
    final run = DateTime.now().microsecondsSinceEpoch;
    final person = await _Person.enter(await anonymous.register(
        'Ana Demo', 'version$run@example.com', 'demo-password'));
    final chores = SharedChoreActions(person.container.read(_refProvider), person.api,
        refresh: person.actions.refresh);
    Future<bool> downloads() async {
      person.api.loaded.clear();
      await person.refresh();
      return person.api.loaded.contains('/api/children');
    }

    expect(await downloads(), isFalse);
    await person.api.post('/api/catalogs/accounts', {'name': 'Banco', 'accountType': 'Banco', 'initialBalance': 5});
    expect(await downloads(), isTrue);
    expect(person.balance('Banco'), 5);
    expect(await downloads(), isFalse);
    expect(person.balance('Banco'), 5);

    // A child's minutes go down by themselves.
    await chores.addChild('Emma');
    final child = person.read(childrenProvider).single;
    await chores.adjustMinutes(child, 10, '');
    await chores.startTimer(child);
    expect(await downloads(), isTrue);
    await chores.stopTimer(child);
    expect(await downloads(), isFalse);
  }, skip: _url == null ? 'Set CASH_TEST_API' : false);

  test('two people share accounts, payments and plans', () async {
    final run = DateTime.now().microsecondsSinceEpoch;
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
    await member.actions.addMovement(_expense(20.25, food.name));
    final stale = owner.read(accountsProvider).firstWhere((a) => a.name == 'Banco');
    await owner.actions.updateAccount(stale, 'Banco Familiar', 'Banco', null);
    expect(owner.balance('Banco Familiar'), 479.75);
    final movement = owner.read(transactionsListProvider).single;
    expect((movement.memberName, movement.accountName, movement.description),
        ('Luis Demo', 'Banco Familiar', 'Compras'));

    // A debt with a date, changed by the other person.
    await owner.actions.addAccount('Rosa', AccountModel.loanType, -30, dueDate: DateTime(2027, 1, 15));
    await member.refresh();
    AccountModel debt(_Person person) => person.read(loansProvider).single;
    expect(debt(member).dueDate, DateTime(2027, 1, 15));
    await member.actions.setDueDate(debt(member), DateTime(2027, 2, 28));
    await owner.actions.updateAccount(debt(owner), 'Rosa', AccountModel.loanType, 0);
    expect((debt(owner).balance, debt(owner).dueDate), (0, DateTime(2027, 2, 28)));
    await owner.actions.deleteAccount(debt(owner));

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

    // Corrections made by one person reach the other.
    final bought = member
        .read(transactionsListProvider)
        .firstWhere((t) => t.description == 'Compras');
    await owner.actions.updateMovement(
        bought,
        TxItem(
            id: bought.id,
            description: 'Mercado',
            amount: 30.25,
            type: 2,
            categoryName: food.name,
            accountName: 'Bolsillo',
            memberName: bought.memberName,
            // Two months before, on any day of the year.
            date: DateTime(bought.date.year, bought.date.month - 2, 15)));
    await owner.actions.updateCategory(food,
        CategoryModel(id: food.id, name: 'Mercado', type: 2, monthlyBudget: 90));
    await owner.actions.updateBill(
        owner.read(recurringBillsProvider).single.copyWith(amount: 33, dueDay: 9));
    await member.actions.updateGoal(goal, 'Playa', 400, '16/08/2030', null);
    await member.refresh();
    expect((member.balance('Bolsillo'), member.balance('Banco Familiar')), (-30.25, 435.17));
    expect(member.read(categoriesProvider).firstWhere((c) => c.id == food.id).monthlyBudget, 90);
    final edited = member.read(recurringBillsProvider).single;
    expect((edited.amount, edited.dueDay, edited.category, edited.isPaidIn(DateTime.now())),
        (33.0, 9, 'Mercado', true));
    final trip = member.read(savingsGoalsProvider).single;
    expect((trip.title, trip.targetAmount, trip.currentAmount, trip.deadline),
        ('Playa', 400.0, 35.0, '16/08/2030'));

    // An installment paid this month is no longer due, and months come from the server.
    expect(
        duePayments(member.read(recurringBillsProvider), member.read(installmentsProvider),
            member.read(transactionsListProvider), DateTime.now()),
        isEmpty);
    final months = member.read(monthsProvider);
    expect(months.first.expenseByCategory, {'Mercado': 30.25});
    expect(months.last.expense, 64.83);
    expect(months.length, 3);

    // A recurring income is received once and is not a payment due.
    final salaryName = owner.read(categoriesProvider).firstWhere((c) => c.type == 1).name;
    await owner.actions.addBill(RecurringBillModel(
        id: '', title: 'Sueldo', category: salaryName, amount: 900, dueDay: 30, isIncome: true));
    await member.refresh();
    final salary = member.read(recurringBillsProvider).firstWhere((b) => b.isIncome);
    expect(duePayments([salary], [], [], DateTime.now()).single.isIncome, isTrue);
    final beforeSalary = member.balance('Bolsillo');
    await member.actions.payBill(salary, 'Bolsillo', salaryName, 900);
    expect(member.balance('Bolsillo'), beforeSalary + 900);

    // A bank statement arrives in one go, with the balance that the bank says.
    TxItem fromBank(double amount) => TxItem(
        id: '', description: 'Banco $amount', amount: amount, type: 2, categoryName: 'Mercado',
        accountName: 'Banco Familiar', memberName: '', date: DateTime.now().subtract(const Duration(days: 40)));
    final pocket = member.balance('Bolsillo');
    final withdrawal = TxItem(
        id: '', description: 'Cajero', amount: 20, type: 3, categoryName: 'Transferencia', accountName: 'Banco Familiar',
        destinationAccountName: 'Bolsillo', memberName: '', date: DateTime.now().subtract(const Duration(days: 40)));
    expect(await member.actions.importMovements('Banco Familiar', [fromBank(7), fromBank(8), withdrawal], 321.5), isNull);
    await owner.refresh();
    expect((owner.balance('Banco Familiar'), owner.balance('Bolsillo')), (321.5, pocket + 20));
    final since = DateTime.now().subtract(const Duration(days: 43));
    expect((await owner.actions.movementsBetween(since, since.add(const Duration(days: 6))))
        .where((t) => t.description.startsWith('Banco')).map((t) => t.amount).toSet(), {7, 8});

    // A movement from the bank, or one already recorded, pays a bill.
    for (final title in ['Luz', 'Agua']) {
      await owner.actions.addBill(RecurringBillModel(
          id: '', title: title, category: 'Mercado', amount: 12, dueDay: 28));
    }
    bool isPaid(String title) => member
        .read(recurringBillsProvider)
        .firstWhere((b) => b.title == title)
        .isPaidIn(DateTime.now());
    await member.refresh();
    RecurringBillModel named(String title) =>
        member.read(recurringBillsProvider).firstWhere((b) => b.title == title);
    await member.actions.importMovements('Bolsillo', [
      _expense(12, 'Mercado', 'Bolsillo').copyWith(billId: named('Luz').id),
      _expense(13, 'Mercado', 'Bolsillo'),
    ], null);
    expect((isPaid('Luz'), isPaid('Agua')), (true, false));
    final water = member.read(transactionsListProvider).firstWhere((t) => t.amount == 13);
    await member.actions.linkBill(named('Agua'), water);
    expect(isPaid('Agua'), isTrue);

    // How often a bill repeats is shared too.
    await owner.actions.updateBill(named('Luz').copyWith(everyMonths: 12, dueMonth: 3));
    await member.refresh();
    expect((named('Luz').everyMonths, named('Luz').dueMonth), (12, 3));
    expect((named('Agua').everyMonths, named('Agua').dueMonth), (1, 1));

    // A loan is an account of the household, so everyone sees what is left after each payment.
    TxItem move(String from, String to, String description, double amount) => TxItem(
        id: '', description: description, amount: amount, type: 3, categoryName: 'Transferencia',
        accountName: from, destinationAccountName: to, memberName: '');
    await member.refresh();
    final beforeLoan = member.balance('Bolsillo');
    Future<void> lend(String person, double amount) => recordLoan(member.actions, member.read(loansProvider), move,
        person: person, isDebt: false, amount: amount, account: 'Bolsillo');
    await lend('Vecino', 30);
    await lend('vecino', 5);
    await member.actions.addMovement(move('Vecino', 'Bolsillo', 'Abono de Vecino', 10));
    await owner.refresh();
    expect(owner.read(loansProvider).map((l) => (l.name, l.balance)), [('Vecino', 25.0)]);
    expect(owner.read(moneyAccountsProvider).any((a) => a.isLoan), isFalse);
    expect(owner.balance('Bolsillo'), closeTo(beforeLoan - 25, 0.001));

    // The shopping list is shared, and becomes one expense.
    SharedShoppingActions shopping(_Person p) => SharedShoppingActions(
        p.container.read(_refProvider), p.api, refresh: p.actions.refresh);
    ShoppingList listOf(_Person p) => p.read(shoppingProvider);
    await shopping(owner).add(listOf(owner).parse('Arroz, 2 kg de papas, Leche'));
    await member.refresh();
    expect(listOf(member).items.map((i) => (i.name, i.quantity, i.addedBy)),
        [('Arroz', '', 'Ana Demo'), ('papas', '2 kg', 'Ana Demo'), ('Leche', '', 'Ana Demo')]);
    await shopping(member).update(ShoppingItem(listOf(member).items.first.id, 'Arroz', price: 4.5));

    // Marks made without a connection are kept and sent later. The last one wins.
    member.api.network = _Network.off;
    final [rice, potatoes, milk] = listOf(member).items;
    for (final (item, value) in [(rice, true), (milk, true), (potatoes, true), (milk, false)]) {
      await shopping(member).setChecked(item, value);
    }
    expect(listOf(member).checked.map((i) => i.name), ['Arroz', 'papas']);
    await shopping(owner).delete(potatoes);
    member.api.network = _Network.on;
    await member.refresh();
    expect(PendingChecks.load(member.read(authSessionProvider)!.id), isEmpty);
    await owner.refresh();
    expect(listOf(owner).checked.map((i) => (i.name, i.price)), [('Arroz', 4.5)]);

    // A mark that was already sent does not undo what someone else does later.
    await shopping(member).setChecked(listOf(member).items.last, true);
    await owner.refresh();
    await shopping(owner).setChecked(listOf(owner).items.last, false);
    await member.refresh();
    await owner.refresh();
    expect(listOf(member).checked.map((i) => i.name), ['Arroz']);
    expect(listOf(owner).checked.map((i) => i.name), ['Arroz']);

    // Adding again after losing the answer does not repeat the items.
    final eggs = listOf(member).parse('12 huevos');
    member.api.network = _Network.losesAnswers;
    await expectLater(shopping(member).add(eggs), throwsA(isA<CashActionException>()));
    member.api.network = _Network.on;
    await shopping(member).add(eggs);
    expect(listOf(member).items.where((i) => i.name == 'huevos'), hasLength(1));
    await shopping(member).delete(listOf(member).items.last);

    // The pantry is shared too, and what is bought is there again.
    SharedPantryActions pantry(_Person p) => SharedPantryActions(p.api, p.actions.refresh);
    List<(String, PantryLevel, DateTime?)> pantryOf(_Person p) =>
        [for (final i in p.read(pantryProvider)) (i.name, i.level, i.expiresOn)];
    await pantry(owner).add(['arroz', 'Café']);
    await pantry(owner).update(PantryItem(owner.read(pantryProvider).last.id, 'Café', expiresOn: DateTime(2027, 5, 2)));
    await member.refresh();
    await pantry(member).setLevel(member.read(pantryProvider).first, PantryLevel.out);
    await owner.refresh();
    expect(pantryOf(owner).toSet(), {('arroz', PantryLevel.out, null), ('Café', PantryLevel.enough, DateTime(2027, 5, 2))});

    // Paid once, even if the answer is lost and the person tries again.
    final beforeShopping = member.balance('Bolsillo');
    final purchase = newMovementId();
    final cart = listOf(member).checked;
    member.api.network = _Network.losesAnswers;
    await expectLater(shopping(member).checkout(purchase, cart, 'Bolsillo', 'Mercado', 4.75),
        throwsA(isA<CashActionException>()));
    member.api.network = _Network.on;
    await shopping(member).checkout(purchase, cart, 'Bolsillo', 'Mercado', 4.75);
    expect(member.balance('Bolsillo'), closeTo(beforeShopping - 4.75, 0.001));
    expect(listOf(member).items.map((i) => i.name), ['Leche']);
    expect(listOf(member).suggestions.map((i) => (i.name, i.price)), [('Arroz', 4.5)]);
    expect(pantryOf(member).map((i) => i.$2).toSet(), {PantryLevel.enough});
    await pantry(member).delete(member.read(pantryProvider).last);
    expect(pantryOf(member), hasLength(1));

    // A maintenance that one person adds is done by the other one, and its cost counts once.
    SharedUpkeepActions upkeep(_Person p) => SharedUpkeepActions(
        p.container.read(_refProvider), p.api, refresh: p.actions.refresh);
    await upkeep(owner).add(UpkeepItem(newMovementId(), 'Cisterna', UpkeepKind.maintenance,
        dueDate: DateTime(2026, 1, 15), everyMonths: 6, noticeDays: 7, note: 'Techo'));
    await member.refresh();
    final tank = member.read(upkeepProvider).single;
    expect((tank.title, tank.dueDate, tank.everyMonths, tank.noticeDays, tank.note), ('Cisterna', DateTime(2026, 1, 15), 6, 7, 'Techo'));
    final beforeUpkeep = member.balance('Bolsillo');
    final (cleaning, day) = (newMovementId(), DateTime(2026, 1, 20));
    const cost = (amount: 12.5, account: 'Bolsillo', category: 'Mercado');
    member.api.network = _Network.losesAnswers;
    await expectLater(upkeep(member).complete(cleaning, tank, day, tank.nextAfter(day), cost: cost),
        throwsA(isA<CashActionException>()));
    member.api.network = _Network.on;
    await upkeep(member).complete(cleaning, tank, day, tank.nextAfter(day), cost: cost);
    expect(member.balance('Bolsillo'), closeTo(beforeUpkeep - 12.5, 0.001));
    // The owner still sees the old date, so theirs is not recorded.
    await expectLater(upkeep(owner).complete(newMovementId(), tank, day, tank.nextAfter(day), cost: cost),
        throwsA(isA<CashActionException>().having((e) => e.message, 'message', contains('Otra persona'))));
    expect(owner.read(upkeepProvider).map((i) => (i.dueDate, i.lastDoneOn)), [(DateTime(2026, 7, 20), day)]);
    await upkeep(owner).delete(owner.read(upkeepProvider).single);
    expect(owner.read(upkeepProvider), isEmpty);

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

  test('movements recorded without a connection arrive once', () async {
    final email = 'eva${DateTime.now().microsecondsSinceEpoch}@example.com';
    final session = await anonymous.register('Eva Demo', email, 'demo-password');
    final person = await _Person.enter(session);
    await person.actions.addAccount('Banco', 'Banco', 100);
    final category = person
        .read(categoriesProvider)
        .firstWhere((c) => c.type == 2)
        .name;

    person.api.network = _Network.off;
    await person.actions.addMovement(_expense(10, category));
    await person.actions.addMovement(_expense(5, category));
    expect(person.balance('Banco'), 85);
    expect(person.read(syncStatusProvider).pending, 2);
    expect(person.read(syncStatusProvider).error, contains('Sin conexión'));

    // Correcting one before it is sent changes what is sent.
    TxItem corrected(double amount) {
      final tx = person
          .read(transactionsListProvider)
          .firstWhere((t) => t.amount == 10);
      return TxItem(
          id: tx.id,
          description: tx.description,
          amount: amount,
          type: 2,
          categoryName: category,
          accountName: 'Banco',
          memberName: tx.memberName);
    }

    // The network is off, but a request was already tried for the first one.
    await expectLater(person.actions.updateMovement(corrected(10), corrected(12)),
        throwsA(isA<CashActionException>()));
    final second = person.read(transactionsListProvider).firstWhere((t) => t.amount == 5);
    await person.actions.updateMovement(
        second,
        TxItem(
            id: second.id,
            description: 'Corregido',
            amount: 6,
            type: 2,
            categoryName: category,
            accountName: 'Banco',
            memberName: second.memberName));
    expect(person.balance('Banco'), 84);

    // One is discarded before it is sent.
    await person.actions.deleteMovement(person
        .read(transactionsListProvider)
        .firstWhere((t) => t.amount == 6));
    expect(person.balance('Banco'), 90);

    // The app opens again, still offline, with everything in place.
    final reopened = ProviderContainer();
    reopened.read(authSessionProvider.notifier).state = session.user;
    final offline = _TestApi(token: () => session.token)..network = _Network.off;
    final provider = Provider((ref) => SharedHouseholdActions(ref, offline));
    await reopened.read(provider).refresh();
    expect(reopened.read(syncStatusProvider).loadedOnce, isTrue);
    expect(
        reopened.read(accountsProvider).firstWhere((a) => a.name == 'Banco').balance,
        90);
    expect(reopened.read(transactionsListProvider).single.isPending, isTrue);

    // The server gets it, but the answer is lost. Sending it again changes nothing.
    person.api.network = _Network.losesAnswers;
    await person.actions.refresh();
    expect(person.read(syncStatusProvider).pending, 1);
    person.api.network = _Network.on;
    await person.refresh();
    expect(person.read(syncStatusProvider).pending, 0);
    expect(person.read(transactionsListProvider).single.isPending, isFalse);
    expect(person.balance('Banco'), 90);

    // Deleting one that the server got without answering also undoes it there.
    person.api.network = _Network.losesAnswers;
    await person.actions.addMovement(_expense(7, category));
    final unconfirmed = person
        .read(transactionsListProvider)
        .firstWhere((t) => t.amount == 7);
    expect(unconfirmed.isPending, isTrue);
    await person.actions.deleteMovement(unconfirmed);
    expect(person.balance('Banco'), 90);
    person.api.network = _Network.on;
    await person.refresh();
    expect(person.read(syncStatusProvider).pending, 0);
    expect(person.read(transactionsListProvider), hasLength(1));
    expect(person.balance('Banco'), 90);

    // What one person left to send never goes out under someone else's session.
    person.api.network = _Network.off;
    await person.actions.addMovement(_expense(3, category));
    final other = await anonymous.register('Otra Demo', 'otra$email', 'demo-password');
    person.api.network = _Network.on;
    final container = ProviderContainer();
    container.read(authSessionProvider.notifier).state = other.user;
    final otherApi = _TestApi(token: () => other.token);
    await container
        .read(Provider((ref) => SharedHouseholdActions(ref, otherApi)))
        .refresh();
    expect(container.read(transactionsListProvider), isEmpty);
    await person.refresh();
    expect(person.balance('Banco'), 87);
    await person.actions.deleteMovement(person
        .read(transactionsListProvider)
        .firstWhere((t) => t.amount == 3));

    // What the server refuses is reported and does not stay in the list.
    await expectLater(person.actions.addMovement(_expense(0.001, category)),
        throwsA(isA<CashActionException>()));
    expect(person.read(transactionsListProvider), hasLength(1));
    expect(person.read(syncStatusProvider).pending, 0);

    // The server has it, but the new totals did not arrive: it still counts, once.
    final before = person.read(monthsProvider).last.expense;
    person.api.network = _Network.onlySends;
    await person.actions.addMovement(_expense(4, category));
    expect(person.read(syncStatusProvider).pending, 0);
    expect(person.read(monthsProvider).last.expense, before + 4);
    person.api.network = _Network.on;
    await person.refresh();
    expect(person.read(monthsProvider).last.expense, before + 4);

    // A statement that cannot be sent yet is kept, and says so.
    person.api.network = _Network.off;
    final notice = await person.actions
        .importMovements('Banco', [_expense(1, category), _expense(1.5, category)], 500);
    expect(notice, allOf(contains('Faltan 2'), contains('saldo no se cambió')));
    final waiting = person.balance('Banco');
    // The server may already have one that still waits here. It counts once.
    person.api.network = _Network.losesAnswers;
    await person.actions.refresh();
    person.api.network = _Network.on;
    final known = await person.actions.movementsBetween(DateTime.now(), DateTime.now());
    expect(known.map((t) => t.id).toSet().length, known.length);
    await person.refresh();
    expect(person.read(syncStatusProvider).pending, 0);
    expect(person.balance('Banco'), waiting);

    // One refused later stays to be corrected, but not while it is being sent again.
    person.api.network = _Network.off;
    await person.actions.addMovement(_expense(0.001, category));
    person.api.network = _Network.on;
    await person.actions.refresh();
    final refused = person
        .read(transactionsListProvider)
        .firstWhere((t) => t.sendError != null);
    final beforeImport = person.balance('Banco');
    expect(await person.actions.importMovements('Banco', [], 500),
        contains('saldo no se cambió'));
    expect(person.balance('Banco'), beforeImport);
    final fixed = TxItem(
        id: refused.id,
        description: 'Corregido',
        amount: 2,
        type: 2,
        categoryName: category,
        accountName: 'Banco',
        memberName: refused.memberName);
    person.api.hold = Completer();
    final retry = person.actions.refresh();
    await expectLater(person.actions.updateMovement(refused, fixed),
        throwsA(isA<CashActionException>()));
    person.api.hold!.complete();
    person.api.hold = null;
    await retry;
    await person.actions.updateMovement(refused, fixed);
    expect(person.read(syncStatusProvider).pending, 0);
    final arrived = person
        .read(transactionsListProvider)
        .firstWhere((t) => t.description == 'Corregido');
    expect((arrived.amount, arrived.memberId, arrived.isPending),
        (2.0, session.user.id, false));

    await person.actions.signOut();
    expect(globalPrefs.getKeys().where((k) => k.contains(session.user.id)), isEmpty);
  }, skip: _url == null ? 'Set CASH_TEST_API to run it' : false);

  test('every movement can be found, also the ones that this device does not have', () async {
    final run = DateTime.now().microsecondsSinceEpoch;
    final ana = await _Person.enter(await anonymous.register(
        'Ana Demo', 'search$run@example.com', 'demo-password'));
    final category = ana.read(categoriesProvider).firstWhere((c) => c.type == 2).name;
    await ana.actions.addAccount('Banco', 'Banco', 100000);
    // More than one page, and all of them recorded at the same moment.
    final date = DateTime(2024, 5, 20, 12);
    await ana.actions.importMovements('Banco', [
      for (var i = 1; i <= 230; i++)
        TxItem(id: '$i', description: 'Café $i', amount: i.toDouble(), type: 2, categoryName: category,
            accountName: 'Banco', memberName: 'ignored', date: date),
    ], null);
    // A new device that only keeps this month.
    ana.container.read(transactionsListProvider.notifier).state = [];

    final all = await ana.actions.everyMovement(const MovementFilter(text: 'cafe'));
    expect({for (final t in all) t.description}, hasLength(230));
    final first = await ana.actions.searchMovements(MovementFilter.month(DateTime(2024, 5), category: category, account: 'Banco'));
    expect((first.items.length, first.totals!.count, first.totals!.expense), (100, 230, 230 * 231 / 2));
    expect(first.next, isNotNull);
    expect((await ana.actions.searchMovements(const MovementFilter(text: '57,00'))).items.single.description, 'Café 57');
    expect((await ana.actions.searchMovements(const MovementFilter(type: 1))).items, isEmpty);

    // An old one can be corrected, although it is not in the list of recent ones.
    final old = all.firstWhere((t) => t.description == 'Café 57');
    await ana.actions.deleteMovement(old);
    expect((await ana.actions.searchMovements(const MovementFilter(text: 'cafe 57'))).items, isEmpty);

    // Without a connection it says that it only looked on the device, with what waits to be sent.
    ana.api.network = _Network.off;
    await ana.actions.addMovement(_expense(3, category));
    final offline = await ana.actions.searchMovements(const MovementFilter(text: 'compras'));
    expect((offline.isOffline, offline.items.single.isPending, offline.totals!.expense), (true, true, 3));
    await expectLater(ana.actions.everyMovement(const MovementFilter()), throwsA(isA<CashActionException>()));

    // With a connection, what still waits goes before what the server has.
    ana.api.network = _Network.on;
    final mixed = await ana.actions.searchMovements(MovementFilter(category: category));
    expect(mixed.items.first.isPending, isTrue);
    expect(mixed.totals!.count, 230);
    await ana.refresh();
    expect((await ana.actions.searchMovements(const MovementFilter(text: 'compras'))).items.single.isPending, isFalse);

    // The server keeps "Compras", which someone who uses the app in English sees as "Shopping".
    final language = ana.container.read(languageProvider.notifier)..choose(Language.english);
    addTearDown(() => language.choose(Language.spanish));
    expect((await ana.actions.searchMovements(const MovementFilter(text: 'shopp'))).items.single.description, 'Compras');
  }, skip: _url == null ? 'Set CASH_TEST_API' : false);

  test('a person leaves, comes back and is removed', () async {
    final run = DateTime.now().microsecondsSinceEpoch;
    final owner = await _Person.enter(await anonymous.register(
        'Ana Demo', 'ana$run@example.com', 'demo-password'));
    final email = 'luis$run@example.com';
    final link = await owner.actions.invite('Luis', email);
    final member = await _Person.enter(await anonymous.register(
        'Luis Demo', email, 'demo-password',
        invitationToken: invitationTokenFrom(link)));

    await member.actions.leaveHousehold();
    expect(member.read(householdMembersProvider).single.name, 'Luis Demo');
    expect(member.read(canInviteProvider), isTrue);
    await owner.refresh();
    final again = await owner.actions.invite('Luis', email);
    await member.actions.joinHousehold(invitationTokenFrom(again)!);
    expect(member.read(householdMembersProvider), hasLength(2));

    await owner.refresh();
    final listed = owner
        .read(householdMembersProvider)
        .firstWhere((m) => m.name == 'Luis Demo');
    final code = await owner.actions.recoveryCodeFor(listed);
    final reset = await anonymous.resetPassword(email, code, 'new-password');
    expect(reset.recoveryCode, isNot(code));
    // Pass the household to the other person and get it back.
    await expectLater(owner.actions.makeOwner(listed, 'wrong'),
        throwsA(isA<CashActionException>()));
    await owner.actions.makeOwner(listed, 'demo-password');
    expect(owner.read(canInviteProvider), isFalse);
    final session = await anonymous.login(email, 'new-password');
    await session.save();
    final now = await _Person.enter(session);
    expect(now.read(canInviteProvider), isTrue);
    await now.actions.makeOwner(
        now.read(householdMembersProvider).firstWhere((m) => m.name == 'Ana Demo'),
        'new-password');
    await owner.refresh();
    await owner.actions.removeMember(listed);
    expect(owner.read(householdMembersProvider), hasLength(1));
    await member.actions.refresh();
    expect(member.read(authSessionProvider), isNull);
  }, skip: _url == null ? 'Set CASH_TEST_API to run it' : false);

  test('data kept on the device moves to an empty household', () async {
    final local = RegisteredUser(
        id: '1',
        fullName: 'Eva Local',
        email: 'eva@example.com',
        passwordHash: await PasswordHasher.hash('device-pass'),
        role: 'Usuario');
    await CashStorageEngine.initializeCleanWorkspaceForNewUser(local);
    final onDevice = ProviderContainer();
    onDevice.read(authSessionProvider.notifier).state = local;
    final actions = LocalHouseholdActions(onDevice.read(Provider((ref) => ref)));
    await actions.addAccount('Banco', 'Banco', 200);
    final category =
        onDevice.read(categoriesProvider).firstWhere((c) => c.type == 2).name;
    await actions.addInstallment(CreditInstallmentModel(
        id: 'i1', cardName: 'Visa', description: 'Silla', totalAmount: 100, totalMonths: 3, paidMonths: 0));
    await actions.payInstallment(
        onDevice.read(installmentsProvider).single, 'Banco', category);
    await actions.addBill(RecurringBillModel(
        id: 'b1', title: 'Luz', category: category, amount: 20, dueDay: 5));
    await actions.payBill(
        onDevice.read(recurringBillsProvider).single, 'Banco', category, 20);
    await actions.addGoal(SavingsGoalModel(
        id: 'g1', title: 'Viaje', targetAmount: 500, currentAmount: 50, deadline: '15/07/2027'));

    onDevice.read(sriSettingsProvider.notifier).change(const SriSettings().copyWith(dependents: 2));

    final person = await _Person.enter(await anonymous.register('Eva Demo',
        'eva${DateTime.now().microsecondsSinceEpoch}@example.com', 'demo-password'));
    await expectLater(person.actions.importFromDevice(local, 'wrong'),
        throwsA(isA<CashActionException>()));
    await person.actions.importFromDevice(local, 'device-pass');

    expect(person.read(sriSettingsProvider).dependents, 2);
    expect(person.balance('Banco'), 146.67);
    expect(person.read(transactionsListProvider).map((t) => t.memberName).toSet(),
        {'Eva Local'});
    expect(person.read(recurringBillsProvider).single.isPaidIn(DateTime.now()), isTrue);
    expect(person.read(installmentsProvider).single.remainingBalance, 66.67);
    expect(person.read(savingsGoalsProvider).single.deadline, '15/07/2027');
    expect(CashStorageEngine.hasData(local.email), isTrue);
    await expectLater(person.actions.importFromDevice(local, 'device-pass'),
        throwsA(isA<CashActionException>()));

    // The same data, from a file saved on another device.
    final other = await _Person.enter(await anonymous.register('Eva Demo',
        'file${DateTime.now().microsecondsSinceEpoch}@example.com', 'demo-password'));
    await other.actions.restore(Backup.parse(Backup.of(local.email, DateTime.now()).text));
    expect(other.read(sriSettingsProvider).dependents, 2);
    expect(other.balance('Banco'), 146.67);
    expect(other.read(transactionsListProvider).map((t) => t.memberName).toSet(),
        {'Eva Demo'});
    expect(other.read(recurringBillsProvider).single.isPaidIn(DateTime.now()), isTrue);
  }, skip: _url == null ? 'Set CASH_TEST_API to run it' : false);

  test('a person deletes their account, and only the others keep what they recorded', () async {
    final run = DateTime.now().microsecondsSinceEpoch;
    final ana = await _Person.enter(await anonymous.register(
        'Ana Demo', 'gone$run@example.com', 'demo-password'));
    await ana.actions.addAccount('Banco', 'Banco', 200);
    final token = await ana.actions.invite('Luis Demo', 'stays$run@example.com');
    final luis = await _Person.enter(await anonymous.register(
        'Luis Demo', 'stays$run@example.com', 'demo-password',
        invitationToken: Uri.parse(token).queryParameters['invite']));
    await ana.actions.addMovement(_expense(
        10, ana.read(categoriesProvider).firstWhere((c) => c.type == 2).name));
    await ana.refresh();

    final refused = throwsA(isA<CashActionException>());
    await expectLater(ana.actions.deleteOwnAccount('demo-password'), refused);
    await ana.actions.makeOwner(
        ana.read(householdMembersProvider).firstWhere((m) => !m.isOwner), 'demo-password');
    await expectLater(ana.actions.deleteOwnAccount('wrong'), refused);
    final id = ana.read(authSessionProvider)!.id;
    ana.read(sriSettingsProvider.notifier).change(const SriSettings().copyWith(dependents: 2));
    await ana.actions.deleteOwnAccount('demo-password');

    expect(ana.read(authSessionProvider), isNull);
    expect(globalPrefs.getKeys().where((key) => key.contains(id) || key.contains('gone$run')), isEmpty);
    await expectLater(anonymous.login('gone$run@example.com', 'demo-password'), refused);
    await luis.refresh();
    expect(luis.balance('Banco'), 190);
    expect(luis.read(transactionsListProvider).single.memberName, 'Ana Demo');
    expect(luis.read(householdMembersProvider).single.name, 'Luis Demo');
  }, skip: _url == null ? 'Set CASH_TEST_API to run it' : false);

  test('a copy of a household is restored in an empty one', () async {
    final run = DateTime.now().microsecondsSinceEpoch;
    final session = await anonymous.register(
        'Ana Demo', 'copy$run@example.com', 'demo-password');
    final ana = await _Person.enter(session);
    await ana.actions.addAccount('Banco', 'Banco', 200);
    await ana.actions.addAccount('Otra', 'Banco', 0);
    final category =
        ana.read(categoriesProvider).firstWhere((c) => c.type == 2).name;
    await ana.actions.addBill(RecurringBillModel(
        id: '', title: 'Luz', category: category, amount: 20, dueDay: 5));
    await ana.actions.payBill(
        ana.read(recurringBillsProvider).single, 'Banco', category, 20);
    // What is still waiting for a connection goes into the copy too.
    ana.api.network = _Network.off;
    await ana.actions.addMovement(_expense(12.5, category));
    await ana.actions.addMovement(_expense(5, category, 'Otra'));
    final other = ana.read(accountsProvider).firstWhere((a) => a.name == 'Otra');
    await ApiClient(baseUrl: _url!, token: () => session.token)
        .delete('/api/catalogs/accounts/${other.id}');
    ana.api.network = _Network.on;
    // The server rejects the one without its account, so the copy would not have it.
    await expectLater(ana.actions.backup(), throwsA(isA<CashActionException>()));
    await ana.actions.deleteMovement(
        ana.read(transactionsListProvider).firstWhere((t) => t.isPending));
    ana.read(sriSettingsProvider.notifier).change(const SriSettings().copyWith(dependents: 2, texts: {'luz': SriType.none}));
    final text = (await ana.actions.backup()).text;

    final luis = await _Person.enter(await anonymous.register(
        'Luis Demo', 'restore$run@example.com', 'demo-password'));
    expect(luis.read(isHouseholdEmptyProvider), isTrue);
    await luis.actions.restore(Backup.parse(text));

    expect(luis.read(sriSettingsProvider).toJson(), ana.read(sriSettingsProvider).toJson());
    expect(luis.read(isHouseholdEmptyProvider), isFalse);
    expect(luis.balance('Banco'), 167.5);
    expect(luis.read(transactionsListProvider).map((t) => (t.amount, t.memberName)),
        unorderedEquals([(20, 'Ana Demo'), (12.5, 'Ana Demo')]));
    expect(luis.read(recurringBillsProvider).single.isPaidIn(DateTime.now()), isTrue);
    await expectLater(luis.actions.restore(Backup.parse(text)),
        throwsA(isA<CashActionException>()));
  }, skip: _url == null ? 'Set CASH_TEST_API to run it' : false);
}
