import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'api_client.dart';
import 'models.dart';
import 'money.dart';
import 'providers.dart';
import 'storage.dart';

final apiClientProvider =
    Provider<ApiClient>((ref) => ApiClient(baseUrl: AppConfig.apiUrl));

final householdActionsProvider = Provider<HouseholdActions>((ref) =>
    AppConfig.isShared
        ? SharedHouseholdActions(ref, ref.watch(apiClientProvider))
        : LocalHouseholdActions(ref));

/// Todo lo que cambia los datos del hogar. Las pantallas no saben si se guardan en el dispositivo o en el servidor.
/// Lanza [CashActionException] cuando no se puede completar.
abstract class HouseholdActions {
  Future<void> refresh();
  Future<void> addMovement(TxItem tx);
  Future<void> deleteMovement(TxItem tx);
  Future<void> addAccount(String name, String type, double balance);

  /// [balance] es null si la persona no lo cambió.
  Future<void> updateAccount(
      AccountModel account, String name, String type, double? balance);
  Future<void> deleteAccount(AccountModel account);
  Future<void> addCategory(CategoryModel category);
  Future<void> deleteCategory(CategoryModel category);
  Future<void> addBill(RecurringBillModel bill);
  Future<void> payBill(RecurringBillModel bill, String account, String category,
      double amount);
  Future<void> deleteBill(RecurringBillModel bill);
  Future<void> addInstallment(CreditInstallmentModel item);
  Future<void> payInstallment(
      CreditInstallmentModel item, String account, String category);
  Future<void> deleteInstallment(CreditInstallmentModel item);
  Future<void> addGoal(SavingsGoalModel goal);
  Future<void> contributeToGoal(SavingsGoalModel goal, double amount);
  Future<void> deleteGoal(SavingsGoalModel goal);

  /// Crea la invitación y devuelve el enlace que se comparte.
  Future<String> invite(String name, String email);
  Future<void> cancelInvitation(EmailInvitation invitation);

  /// Una persona sin cuenta propia, solo para anotar quién gastó. No existe en un hogar compartido.
  Future<void> addLocalMember(String name);
  Future<void> removeLocalMember(HouseholdMember member);
}

String newLocalId() => DateTime.now().microsecondsSinceEpoch.toString();

/// Ejecuta una acción y muestra el error, si lo hay. Devuelve si se completó.
Future<bool> runAction(
    BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } on CashActionException catch (e) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('No se pudo completar'),
          content: Text(e.message),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Entendido')),
          ],
        ),
      );
    }
    return false;
  }
}

/// Botón que no admite un segundo toque mientras guarda, para no duplicar movimientos.
class SaveButton extends StatefulWidget {
  final Future<void> Function() onPressed;
  final String label;
  const SaveButton({super.key, required this.onPressed, required this.label});
  @override
  State<SaveButton> createState() => _SaveButtonState();
}

class _SaveButtonState extends State<SaveButton> {
  bool _busy = false;

  Future<void> _press() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton(
        style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14)),
        onPressed: _busy ? null : _press,
        child: Text(_busy ? 'Guardando...' : widget.label),
      );
}

// ============================================================================
// EN EL DISPOSITIVO
// ============================================================================
class LocalHouseholdActions implements HouseholdActions {
  final Ref _ref;
  LocalHouseholdActions(this._ref);

  RegisteredUser get _user =>
      _ref.read(authSessionProvider) ??
      (throw const CashActionException('Vuelve a entrar para continuar.'));

  Future<void> _set<T>(StateProvider<List<T>> provider, List<T> value,
      Future<void> Function(String email, List<T> list) save) async {
    final email = _user.email;
    _ref.read(provider.notifier).state = value;
    await save(email, value);
  }

  Future<void> _accounts(List<AccountModel> v) =>
      _set(accountsProvider, v, CashStorageEngine.saveAccounts);
  Future<void> _categories(List<CategoryModel> v) =>
      _set(categoriesProvider, v, CashStorageEngine.saveCategories);
  Future<void> _movements(List<TxItem> v) =>
      _set(transactionsListProvider, v, CashStorageEngine.saveTransactions);
  Future<void> _bills(List<RecurringBillModel> v) =>
      _set(recurringBillsProvider, v, CashStorageEngine.saveBills);
  Future<void> _installments(List<CreditInstallmentModel> v) =>
      _set(installmentsProvider, v, CashStorageEngine.saveInstallments);
  Future<void> _goals(List<SavingsGoalModel> v) =>
      _set(savingsGoalsProvider, v, CashStorageEngine.saveGoals);
  Future<void> _members(List<HouseholdMember> v) =>
      _set(householdMembersProvider, v, CashStorageEngine.saveMembers);

  @override
  Future<void> refresh() async {}

  @override
  Future<void> addMovement(TxItem tx) async {
    await _movements([tx, ..._ref.read(transactionsListProvider)]);
    await _accounts(applyMovement(_ref.read(accountsProvider), tx));
  }

  @override
  Future<void> deleteMovement(TxItem tx) async {
    final current = _ref.read(transactionsListProvider);
    if (!current.any((t) => t.id == tx.id)) return;
    await _movements(current.where((t) => t.id != tx.id).toList());
    await _accounts(
        applyMovement(_ref.read(accountsProvider), tx, revert: true));

    // Si pagaba un pago fijo o una cuota, vuelve a quedar pendiente.
    if (tx.billId != null) {
      final month = RecurringBillModel.monthKey(tx.date);
      await _bills(_ref
          .read(recurringBillsProvider)
          .map((b) => b.id == tx.billId && b.paidMonth == month
              ? b.withPaidMonth(null)
              : b)
          .toList());
    }
    if (tx.installmentId != null) {
      await _installments(_ref
          .read(installmentsProvider)
          .map((i) => i.id == tx.installmentId && i.paidMonths > 0
              ? i.withPayment(tx.amount, undo: true)
              : i)
          .toList());
    }
  }

  void _requireFreeName(Iterable<(String, String)> existing, String name,
      {String? exceptId, required String message}) {
    if (existing.any(
        (e) => e.$1 != exceptId && e.$2.toLowerCase() == name.toLowerCase())) {
      throw CashActionException(message);
    }
  }

  @override
  Future<void> addAccount(String name, String type, double balance) async {
    final current = _ref.read(accountsProvider);
    _requireFreeName(current.map((a) => (a.id, a.name)), name,
        message: 'Ya existe una cuenta con ese nombre.');
    await _accounts([
      ...current,
      AccountModel(id: newLocalId(), name: name, type: type, balance: balance),
    ]);
  }

  @override
  Future<void> updateAccount(
      AccountModel account, String name, String type, double? balance) async {
    final current = _ref.read(accountsProvider);
    _requireFreeName(current.map((a) => (a.id, a.name)), name,
        exceptId: account.id, message: 'Ya existe una cuenta con ese nombre.');
    await _accounts(current
        .map((a) => a.id == account.id
            ? a.copyWith(name: name, type: type, balance: balance)
            : a)
        .toList());
    if (account.name != name) {
      await _movements(renameAccountInTransactions(
          _ref.read(transactionsListProvider), account.name, name));
    }
  }

  @override
  Future<void> deleteAccount(AccountModel account) => _accounts(_ref
      .read(accountsProvider)
      .where((a) => a.id != account.id)
      .toList());

  @override
  Future<void> addCategory(CategoryModel category) async {
    final current = _ref.read(categoriesProvider);
    _requireFreeName(current.map((c) => (c.id, c.name)), category.name,
        message: 'Ya existe una categoría con ese nombre.');
    await _categories([...current, category]);
  }

  @override
  Future<void> deleteCategory(CategoryModel category) => _categories(_ref
      .read(categoriesProvider)
      .where((c) => c.id != category.id)
      .toList());

  @override
  Future<void> addBill(RecurringBillModel bill) =>
      _bills([..._ref.read(recurringBillsProvider), bill]);

  @override
  Future<void> payBill(RecurringBillModel bill, String account, String category,
      double amount) async {
    final now = DateTime.now();
    await addMovement(TxItem(
      id: newLocalId(),
      description: bill.title,
      amount: amount,
      type: 2,
      categoryName: category,
      accountName: account,
      memberName: _user.fullName,
      date: now,
      billId: bill.id,
    ));
    await _bills(_ref
        .read(recurringBillsProvider)
        .map((b) => b.id == bill.id
            ? b.withPaidMonth(RecurringBillModel.monthKey(now))
            : b)
        .toList());
  }

  @override
  Future<void> deleteBill(RecurringBillModel bill) => _bills(_ref
      .read(recurringBillsProvider)
      .where((b) => b.id != bill.id)
      .toList());

  @override
  Future<void> addInstallment(CreditInstallmentModel item) async {
    if (item.totalAmount < item.totalMonths * 0.01) {
      throw const CashActionException(
          'Cada cuota debe ser de al menos un centavo.');
    }
    await _installments([..._ref.read(installmentsProvider), item]);
  }

  @override
  Future<void> payInstallment(
      CreditInstallmentModel item, String account, String category) async {
    final amount = item.nextQuota;
    await addMovement(TxItem(
      id: newLocalId(),
      description:
          '${item.description} (cuota ${item.paidMonths + 1}/${item.totalMonths})',
      amount: amount,
      type: 2,
      categoryName: category,
      accountName: account,
      memberName: _user.fullName,
      installmentId: item.id,
    ));
    await _installments(_ref
        .read(installmentsProvider)
        .map((i) => i.id == item.id ? i.withPayment(amount) : i)
        .toList());
  }

  @override
  Future<void> deleteInstallment(CreditInstallmentModel item) => _installments(
      _ref.read(installmentsProvider).where((i) => i.id != item.id).toList());

  @override
  Future<void> addGoal(SavingsGoalModel goal) =>
      _goals([..._ref.read(savingsGoalsProvider), goal]);

  @override
  Future<void> contributeToGoal(SavingsGoalModel goal, double amount) =>
      _goals(_ref
          .read(savingsGoalsProvider)
          .map((g) => g.id == goal.id
              ? g.copyWith(currentAmount: g.currentAmount + amount)
              : g)
          .toList());

  @override
  Future<void> deleteGoal(SavingsGoalModel goal) => _goals(
      _ref.read(savingsGoalsProvider).where((g) => g.id != goal.id).toList());

  @override
  Future<String> invite(String name, String email) => throw const CashActionException(
      'Para invitar a alguien hace falta conectar la app a un servidor.');

  @override
  Future<void> cancelInvitation(EmailInvitation invitation) async {}

  @override
  Future<void> addLocalMember(String name) async {
    final current = _ref.read(householdMembersProvider);
    _requireFreeName(current.map((m) => (m.id, m.name)), name,
        message: 'Ya hay una persona con ese nombre.');
    if (current.length >= maxHouseholdMembers) {
      throw const CashActionException(
          'Un hogar admite hasta $maxHouseholdMembers personas.');
    }
    await _members(
        [...current, HouseholdMember(id: newLocalId(), name: name, email: '')]);
  }

  @override
  Future<void> removeLocalMember(HouseholdMember member) => _members(_ref
      .read(householdMembersProvider)
      .where((m) => m.id != member.id)
      .toList());
}

String invitationLink(String token, String email) => Uri.parse(AppConfig.webUrl)
    .replace(queryParameters: {'invite': token, 'email': email}).toString();

// ============================================================================
// EN EL SERVIDOR, COMPARTIDO CON EL HOGAR
// ============================================================================
class SyncStatus {
  final bool loading;
  final bool loadedOnce;
  final String? error;
  const SyncStatus(
      {this.loading = false, this.loadedOnce = false, this.error});
}

final syncStatusProvider = StateProvider<SyncStatus>((ref) {
  ref.watch(authSessionProvider);
  return const SyncStatus();
});

class SharedHouseholdActions implements HouseholdActions {
  final Ref _ref;
  final ApiClient _api;
  int _refreshNumber = 0;
  SharedHouseholdActions(this._ref, this._api);

  static final _day = DateFormat('dd/MM/yyyy');

  @override
  Future<void> refresh() async {
    final user = _ref.read(authSessionProvider);
    if (user == null) return;
    final number = ++_refreshNumber;
    // Una respuesta vieja, o de otra sesión, no debe pisar a una más nueva.
    bool isCurrent() =>
        number == _refreshNumber &&
        _ref.read(authSessionProvider)?.id == user.id;
    final status = _ref.read(syncStatusProvider.notifier);
    status.state =
        SyncStatus(loading: true, loadedOnce: status.state.loadedOnce);
    try {
      final [catalogs, recent, month, bills, installments, goals, family] =
          await Future.wait([
        _api.get('/api/catalogs'),
        _api.get('/api/transactions/recent'),
        _api.get('/api/transactions'),
        _api.get('/api/bills'),
        _api.get('/api/installments'),
        _api.get('/api/goals'),
        _api.get('/api/family'),
      ]);
      if (!isCurrent()) return;
      _show(catalogs, recent, month, bills, installments, goals, family);
      status.state = const SyncStatus(loadedOnce: true);
    } on CashActionException catch (e) {
      if (!isCurrent()) return;
      if (e.sessionExpired) return _expireSession();
      status.state =
          SyncStatus(loadedOnce: status.state.loadedOnce, error: e.message);
    }
  }

  Future<void> _expireSession() async {
    await ApiSession.clear();
    _ref.read(authSessionProvider.notifier).state = null;
  }

  static double _number(dynamic value) => (value as num).toDouble();

  void _show(dynamic catalogs, dynamic recent, dynamic month, dynamic bills,
      dynamic installments, dynamic goals, dynamic family) {
    final categories = [
      for (final c in catalogs['categories'])
        CategoryModel(
          id: c['id'],
          name: c['name'],
          type: c['type'],
          monthlyBudget: _number(c['monthlyBudget']),
          bucket503020: c['bucket503020'],
        )
    ];
    final categoryNames = {for (final c in categories) c.id: c.name};

    _ref.read(accountsProvider.notifier).state = [
      for (final a in catalogs['accounts'])
        AccountModel(
            id: a['id'],
            name: a['name'],
            type: a['accountType'],
            balance: _number(a['balance']))
    ];
    _ref.read(categoriesProvider.notifier).state = categories;
    // El mes completo hace falta para los totales aunque pase de los más recientes.
    final movements = {
      for (final t in [...recent, ...month])
        t['id'] as String: TxItem(
          id: t['id'],
          description: t['description'],
          amount: _number(t['amount']),
          type: t['type'],
          categoryName: t['categoryName'],
          accountName: t['accountName'],
          destinationAccountName: t['destinationAccountName'],
          memberName: t['memberName'],
          date: DateTime.parse(t['date']).toLocal(),
        )
    }.values.toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    _ref.read(transactionsListProvider.notifier).state = movements;
    final thisMonth = RecurringBillModel.monthKey(DateTime.now());
    _ref.read(recurringBillsProvider.notifier).state = [
      for (final b in bills)
        RecurringBillModel(
          id: b['id'],
          title: b['name'],
          category: categoryNames[b['categoryId']] ?? '',
          amount: _number(b['amount']),
          dueDay: b['dueDayOfMonth'],
          paidMonth: b['isPaidThisMonth'] ? thisMonth : null,
        )
    ];
    _ref.read(installmentsProvider.notifier).state = [
      for (final i in installments)
        CreditInstallmentModel(
          id: i['id'],
          cardName: i['cardName'],
          description: i['description'],
          totalAmount: _number(i['totalAmount']),
          totalMonths: i['totalInstallments'],
          paidMonths: i['paidInstallments'],
          paidAmount: _number(i['paidAmount']),
          cutOffDay: i['cutOffDay'],
          paymentDueDay: i['dueDay'],
        )
    ];
    _ref.read(savingsGoalsProvider.notifier).state = [
      for (final g in goals)
        SavingsGoalModel(
          id: g['id'],
          title: g['title'],
          targetAmount: _number(g['targetAmount']),
          currentAmount: _number(g['currentAmount']),
          deadline: _day.format(DateTime.parse(g['targetDate'])),
        )
    ];
    _ref.read(householdMembersProvider.notifier).state = [
      for (final m in family['members'])
        HouseholdMember(
            id: m['id'],
            name: m['fullName'],
            email: m['email'],
            isOwner: m['isOwner'])
    ];
    _ref.read(pendingInvitationsProvider.notifier).state = [
      for (final i in family['pendingInvitations']) _invitation(i)
    ];
    _ref.read(canInviteProvider.notifier).state = family['isOwner'];
  }

  static EmailInvitation _invitation(dynamic i) => EmailInvitation(
        id: i['id'],
        invitedName: i['invitedName'],
        invitedEmail: i['invitedEmail'],
        token: i['invitationToken'],
      );

  Future<T> _change<T>(Future<T> Function() request) async {
    try {
      final result = await request();
      await refresh();
      return result;
    } on CashActionException catch (e) {
      if (e.sessionExpired) {
        await _expireSession();
      } else {
        // Puede que otra persona lo haya cambiado, o que sí se haya guardado.
        await refresh();
      }
      rethrow;
    }
  }

  String _accountId(String? name) =>
      _ref
          .read(accountsProvider)
          .where((a) => a.name == name)
          .firstOrNull
          ?.id ??
      (throw const CashActionException('Esa cuenta ya no existe.'));

  String _categoryId(String name) =>
      _ref
          .read(categoriesProvider)
          .where((c) => c.name == name)
          .firstOrNull
          ?.id ??
      (throw const CashActionException('Esa categoría ya no existe.'));

  @override
  Future<void> addMovement(TxItem tx) => _change(() => tx.type == 3
      ? _api.post('/api/catalogs/accounts/transfer', {
          'sourceAccountId': _accountId(tx.accountName),
          'destinationAccountId': _accountId(tx.destinationAccountName),
          'amount': tx.amount,
          'description': tx.description,
        })
      : _api.post('/api/transactions', {
          'accountId': _accountId(tx.accountName),
          'categoryId': _categoryId(tx.categoryName),
          'amount': tx.amount,
          'type': tx.type,
          'description': tx.description,
          'date': tx.date.toUtc().toIso8601String(),
        }));

  @override
  Future<void> deleteMovement(TxItem tx) =>
      _change(() => _api.delete('/api/transactions/${tx.id}'));

  @override
  Future<void> addAccount(String name, String type, double balance) =>
      _change(() => _api.post('/api/catalogs/accounts',
          {'name': name, 'accountType': type, 'initialBalance': balance}));

  @override
  Future<void> updateAccount(
          AccountModel account, String name, String type, double? balance) =>
      _change(() => _api.put('/api/catalogs/accounts/${account.id}',
          {'name': name, 'accountType': type, 'balance': balance}));

  @override
  Future<void> deleteAccount(AccountModel account) =>
      _change(() => _api.delete('/api/catalogs/accounts/${account.id}'));

  @override
  Future<void> addCategory(CategoryModel category) =>
      _change(() => _api.post('/api/catalogs/categories', {
            'name': category.name,
            'type': category.type,
            'monthlyBudget': category.monthlyBudget,
            'bucket503020': category.bucket503020,
          }));

  @override
  Future<void> deleteCategory(CategoryModel category) =>
      _change(() => _api.delete('/api/catalogs/categories/${category.id}'));

  @override
  Future<void> addBill(RecurringBillModel bill) =>
      _change(() => _api.post('/api/bills', {
            'name': bill.title,
            'categoryId': _categoryId(bill.category),
            'amount': bill.amount,
            'dueDayOfMonth': bill.dueDay,
          }));

  @override
  Future<void> payBill(RecurringBillModel bill, String account, String category,
          double amount) =>
      _change(() => _api.post('/api/bills/${bill.id}/pay', {
            'accountId': _accountId(account),
            'categoryId': _categoryId(category),
            'amount': amount,
          }));

  @override
  Future<void> deleteBill(RecurringBillModel bill) =>
      _change(() => _api.delete('/api/bills/${bill.id}'));

  @override
  Future<void> addInstallment(CreditInstallmentModel item) =>
      _change(() => _api.post('/api/installments', {
            'cardName': item.cardName,
            'description': item.description,
            'totalAmount': item.totalAmount,
            'totalInstallments': item.totalMonths,
            'paidInstallments': item.paidMonths,
            'cutOffDay': item.cutOffDay,
            'dueDay': item.paymentDueDay,
          }));

  @override
  Future<void> payInstallment(
          CreditInstallmentModel item, String account, String category) =>
      _change(() => _api.post('/api/installments/${item.id}/pay', {
            'accountId': _accountId(account),
            'categoryId': _categoryId(category),
          }));

  @override
  Future<void> deleteInstallment(CreditInstallmentModel item) =>
      _change(() => _api.delete('/api/installments/${item.id}'));

  @override
  Future<void> addGoal(SavingsGoalModel goal) {
    final day = _day.parse(goal.deadline);
    return _change(() => _api.post('/api/goals', {
          'title': goal.title,
          'targetAmount': goal.targetAmount,
          'currentAmount': goal.currentAmount,
          'targetDate': DateTime.utc(day.year, day.month, day.day, 12)
              .toIso8601String(),
        }));
  }

  @override
  Future<void> contributeToGoal(SavingsGoalModel goal, double amount) =>
      _change(() => _api
          .post('/api/goals/${goal.id}/contributions', {'amount': amount}));

  @override
  Future<void> deleteGoal(SavingsGoalModel goal) =>
      _change(() => _api.delete('/api/goals/${goal.id}'));

  @override
  Future<String> invite(String name, String email) => _change(() async {
        final invitation = _invitation(await _api.post(
            '/api/family/invitations',
            {'invitedName': name, 'invitedEmail': email}));
        return invitationLink(invitation.token, invitation.invitedEmail);
      });

  @override
  Future<void> cancelInvitation(EmailInvitation invitation) => _change(
      () => _api.delete('/api/family/invitations/${invitation.id}'));

  @override
  Future<void> addLocalMember(String name) =>
      throw const CashActionException('Invita a la persona a tu hogar.');

  @override
  Future<void> removeLocalMember(HouseholdMember member) =>
      throw const CashActionException('No se puede quitar a esta persona.');
}
