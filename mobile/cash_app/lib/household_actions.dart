import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'api_client.dart';
import 'backup.dart';
import 'chores.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'movements.dart';
import 'offline.dart';
import 'planning.dart';
import 'providers.dart';
import 'pantry.dart';
import 'shopping.dart';
import 'sri_expenses.dart';
import 'storage.dart';
import 'upkeep.dart';

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient(
    baseUrl: AppConfig.apiUrl,
    onSlow: (isSlow) => ref.read(slowServerProvider.notifier).state = isSlow));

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

  /// [changed] conserva el id y el tipo de [original].
  Future<void> updateMovement(TxItem original, TxItem changed);

  /// Los movimientos de los meses que van de [from] a [to].
  Future<List<TxItem>> movementsBetween(DateTime from, DateTime to);

  /// Los movimientos que cumplen [filter], del más nuevo al más antiguo. [after] es el `next` de la página anterior.
  Future<MovementPage> searchMovements(MovementFilter filter, {String? after});

  /// Anota varios movimientos de la cuenta [account] y, si se indica, deja su saldo en [balance].
  /// Devuelve lo que la persona debe saber si algo quedó pendiente.
  Future<String?> importMovements(
      String account, List<TxItem> movements, double? balance);
  Future<void> addAccount(String name, String type, double balance,
      {DateTime? dueDate});

  /// [balance] es null si la persona no lo cambió.
  Future<void> updateAccount(
      AccountModel account, String name, String type, double? balance);

  /// Null quita la fecha de pago de [loan].
  Future<void> setDueDate(AccountModel loan, DateTime? date);
  Future<void> deleteAccount(AccountModel account);
  Future<void> addCategory(CategoryModel category);
  Future<void> deleteCategory(CategoryModel category);
  Future<void> updateCategory(CategoryModel category, CategoryModel changed);
  Future<void> addBill(RecurringBillModel bill);
  Future<void> payBill(RecurringBillModel bill, String account, String category,
      double amount);
  Future<void> deleteBill(RecurringBillModel bill);
  Future<void> updateBill(RecurringBillModel changed);

  /// Marca [bill] como pagado con un movimiento que ya estaba anotado.
  Future<void> linkBill(RecurringBillModel bill, TxItem movement);
  Future<void> addInstallment(CreditInstallmentModel item);
  Future<void> payInstallment(
      CreditInstallmentModel item, String account, String category);
  Future<void> deleteInstallment(CreditInstallmentModel item);
  Future<void> addGoal(SavingsGoalModel goal);
  Future<void> contributeToGoal(SavingsGoalModel goal, double amount);
  Future<void> deleteGoal(SavingsGoalModel goal);

  /// [saved] es null si la persona no cambió lo ahorrado.
  Future<void> updateGoal(
      SavingsGoalModel goal, String title, double target, String deadline,
      double? saved);

  /// Crea la invitación y devuelve el enlace que se comparte.
  Future<String> invite(String name, String email);
  Future<void> cancelInvitation(EmailInvitation invitation);

  /// Una persona sin cuenta propia, solo para anotar quién gastó. No existe en un hogar compartido.
  Future<void> addLocalMember(String name);
  /// En un hogar compartido, sus movimientos se quedan y la persona pasa a un hogar propio y vacío.
  Future<void> removeMember(HouseholdMember member);

  /// Reemplaza el código para recuperar la contraseña propia. Devuelve el nuevo.
  Future<String> newRecoveryCode(String password);

  /// Con ella se borra todo lo anotado, salvo que en el hogar haya más personas. Cierra la sesión.
  Future<void> deleteOwnAccount(String password);

  /// Una copia de todo lo anotado, para guardarla en un archivo.
  Future<Backup> backup();

  /// En el dispositivo reemplaza todo. Un hogar compartido debe estar vacío.
  Future<void> restore(Backup copy);

  // Lo que sigue solo existe en un hogar compartido.
  Future<void> leaveHousehold();
  Future<void> joinHousehold(String invitationToken);

  /// Crea un código para que otra persona del hogar recupere su contraseña.
  Future<String> recoveryCodeFor(HouseholdMember member);

  /// [member] pasa a ser titular del hogar. Pide la contraseña de quien lo es ahora.
  Future<void> makeOwner(HouseholdMember member, String password);

  /// Copia al servidor lo que [user] guardó en este dispositivo.
  Future<void> importFromDevice(RegisteredUser user, String password);

  Future<void> signOut();
}

extension AllMovements on HouseholdActions {
  /// Todos los que cumplen [filter], página por página.
  Future<List<TxItem>> everyMovement(MovementFilter filter) async {
    final all = <TxItem>[];
    String? next;
    do {
      final page = await searchMovements(filter, after: next);
      if (page.isOffline) {
        throw CashActionException(
            tr('Hace falta conexión para traer todos los movimientos.'));
      }
      all.addAll(page.items);
      next = page.next;
    } while (next != null);
    return all;
  }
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
          title: Text(tr('No se pudo completar')),
          scrollable: true,
          content: Text(e.message),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(tr('Entendido'))),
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

  /// Lo que dice mientras trabaja, si no es que guarda.
  final String? busyLabel;
  const SaveButton(
      {super.key,
      required this.onPressed,
      required this.label,
      this.busyLabel});
  @override
  State<SaveButton> createState() => SaveButtonState();
}

class SaveButtonState extends State<SaveButton> {
  bool _busy = false;

  /// También para la tecla "Listo" del teclado.
  Future<void> press() async {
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
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20)),
        onPressed: _busy ? null : press,
        child: Text(_busy
            ? widget.busyLabel ?? tr('Guardando...')
            : widget.label),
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
      (throw CashActionException(tr('Vuelve a entrar para continuar.')));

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
    await _movements([tx, ..._ref.read(transactionsListProvider)]
      ..sort((a, b) => b.date.compareTo(a.date)));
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

  @override
  Future<void> updateMovement(TxItem original, TxItem changed) async {
    final current = _ref.read(transactionsListProvider);
    if (!current.any((t) => t.id == original.id)) {
      throw CashActionException(tr('El movimiento ya no existe.'));
    }
    if (original.installmentId != null && changed.amount != original.amount) {
      throw CashActionException(
          tr('Este movimiento paga una cuota, así que su monto no se puede cambiar.'));
    }
    if (original.billId != null &&
        RecurringBillModel.monthKey(changed.date) !=
            RecurringBillModel.monthKey(original.date)) {
      throw CashActionException(
          tr('Este movimiento paga un pago fijo, así que su fecha debe quedar en el mismo mes.'));
    }
    await _movements(
        current.map((t) => t.id == original.id ? changed : t).toList()
          ..sort((a, b) => b.date.compareTo(a.date)));
    await _accounts(applyMovement(
        applyMovement(_ref.read(accountsProvider), original, revert: true),
        changed));
  }

  @override
  Future<List<TxItem>> movementsBetween(DateTime from, DateTime to) async =>
      _ref.read(transactionsListProvider);

  @override
  Future<MovementPage> searchMovements(MovementFilter filter,
          {String? after}) async =>
      MovementPage.of(_ref.read(transactionsListProvider), filter);

  @override
  Future<String?> importMovements(
      String account, List<TxItem> movements, double? balance) async {
    await _movements([...movements, ..._ref.read(transactionsListProvider)]
      ..sort((a, b) => b.date.compareTo(a.date)));
    final accounts =
        movements.fold(_ref.read(accountsProvider), applyMovement);
    await _markPaid(movements);
    await _accounts([
      for (final a in accounts)
        a.name == account ? a.copyWith(balance: balance) : a
    ]);
    return null;
  }

  /// Los pagos fijos que cubren [movements] quedan pagados en el mes de cada uno.
  Future<void> _markPaid(List<TxItem> movements) => _bills([
        for (final b in _ref.read(recurringBillsProvider))
          movements
              .where((t) => t.billId == b.id)
              .map((t) => RecurringBillModel.monthKey(t.date))
              .fold(
                  b,
                  (bill, month) => month.compareTo(bill.paidMonth ?? '') > 0
                      ? bill.withPaidMonth(month)
                      : bill)
      ]);

  @override
  Future<void> linkBill(RecurringBillModel bill, TxItem movement) async {
    final current = _ref.read(transactionsListProvider);
    if (!current.any((t) => t.id == movement.id && t.billId == null)) {
      throw CashActionException(tr('Ese movimiento ya no se puede usar.'));
    }
    final linked = movement.copyWith(billId: bill.id);
    await _movements(
        [for (final t in current) t.id == movement.id ? linked : t]);
    await _markPaid([linked]);
  }

  void _requireFreeName(Iterable<(String, String)> existing, String name,
      {String? exceptId, required String message}) {
    if (existing.any(
        (e) => e.$1 != exceptId && e.$2.toLowerCase() == name.toLowerCase())) {
      throw CashActionException(message);
    }
  }

  @override
  Future<void> addAccount(String name, String type, double balance,
      {DateTime? dueDate}) async {
    final current = _ref.read(accountsProvider);
    _requireFreeName(current.map((a) => (a.id, a.name)), name,
        message: tr('Ya existe una cuenta con ese nombre.'));
    await _accounts([
      ...current,
      AccountModel(
          id: newLocalId(),
          name: name,
          type: type,
          balance: balance,
          dueDate: dueDate),
    ]);
  }

  @override
  Future<void> setDueDate(AccountModel loan, DateTime? date) => _accounts([
        for (final a in _ref.read(accountsProvider))
          a.id == loan.id ? a.withDueDate(date) : a
      ]);

  @override
  Future<void> updateAccount(
      AccountModel account, String name, String type, double? balance) async {
    final current = _ref.read(accountsProvider);
    _requireFreeName(current.map((a) => (a.id, a.name)), name,
        exceptId: account.id, message: tr('Ya existe una cuenta con ese nombre.'));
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
        message: tr('Ya existe una categoría con ese nombre.'));
    await _categories([...current, category]);
  }

  @override
  Future<void> deleteCategory(CategoryModel category) async {
    if (_ref
        .read(recurringBillsProvider)
        .any((b) => b.category == category.name)) {
      throw CashActionException(
          tr('La categoría tiene pagos o ingresos fijos, así que no se puede eliminar.'));
    }
    await _categories(_ref
        .read(categoriesProvider)
        .where((c) => c.id != category.id)
        .toList());
  }

  @override
  Future<void> updateCategory(
      CategoryModel category, CategoryModel changed) async {
    final current = _ref.read(categoriesProvider);
    _requireFreeName(current.map((c) => (c.id, c.name)), changed.name,
        exceptId: category.id,
        message: tr('Ya existe una categoría con ese nombre.'));
    await _categories(
        current.map((c) => c.id == category.id ? changed : c).toList());
    if (category.name == changed.name) return;
    await _movements(renameCategoryInTransactions(
        _ref.read(transactionsListProvider), category.name, changed.name));
    await _bills(_ref
        .read(recurringBillsProvider)
        .map((b) => b.category == category.name
            ? b.copyWith(category: changed.name)
            : b)
        .toList());
  }

  @override
  Future<void> updateBill(RecurringBillModel changed) => _bills(_ref
      .read(recurringBillsProvider)
      .map((b) => b.id == changed.id ? changed : b)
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
      type: bill.isIncome ? 1 : 2,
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
      throw CashActionException(
          tr('Cada cuota debe ser de al menos un centavo.'));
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
  Future<void> updateGoal(SavingsGoalModel goal, String title, double target,
          String deadline, double? saved) =>
      _goals(_ref
          .read(savingsGoalsProvider)
          .map((g) => g.id == goal.id
              ? g.copyWith(
                  title: title,
                  targetAmount: target,
                  deadline: deadline,
                  currentAmount: saved)
              : g)
          .toList());

  @override
  Future<String> invite(String name, String email) => throw CashActionException(
      tr('Para invitar a alguien hace falta conectar la app a un servidor.'));

  @override
  Future<void> cancelInvitation(EmailInvitation invitation) async {}

  @override
  Future<void> addLocalMember(String name) async {
    final current = _ref.read(householdMembersProvider);
    _requireFreeName(current.map((m) => (m.id, m.name)), name,
        message: tr('Ya hay una persona con ese nombre.'));
    if (current.length >= maxHouseholdMembers) {
      throw CashActionException(
          tr('Un hogar admite hasta {} personas.', [maxHouseholdMembers]));
    }
    await _members(
        [...current, HouseholdMember(id: newLocalId(), name: name, email: '')]);
  }

  @override
  Future<void> removeMember(HouseholdMember member) => _members(_ref
      .read(householdMembersProvider)
      .where((m) => m.id != member.id)
      .toList());

  /// La cuenta como está guardada, si [password] es la suya.
  Future<RegisteredUser> _confirmed(String password) async {
    final user = CashStorageEngine.getRegisteredUsers()
        .firstWhere((u) => u.id == _user.id);
    if (!await PasswordHasher.verify(password, user.passwordHash)) {
      throw CashActionException(tr('La contraseña no es correcta.'));
    }
    return user;
  }

  @override
  Future<void> deleteOwnAccount(String password) async {
    await CashStorageEngine.deleteUser(await _confirmed(password));
    await signOut();
  }

  @override
  Future<String> newRecoveryCode(String password) async {
    final user = await _confirmed(password);
    final code = RecoveryCode.create();
    await CashStorageEngine.replaceUser(user.copyWith(
        recoveryCodeHash:
            await PasswordHasher.hash(RecoveryCode.normalize(code))));
    return code;
  }

  @override
  Future<Backup> backup() async =>
      Backup.of(_user.email, _ref.read(clockProvider)());

  @override
  Future<void> restore(Backup copy) async {
    await copy.restore(_user);
    for (final provider in <ProviderOrFamily>[
      accountsProvider,
      categoriesProvider,
      transactionsListProvider,
      installmentsProvider,
      savingsGoalsProvider,
      recurringBillsProvider,
      householdMembersProvider,
      childrenProvider,
      shoppingProvider,
      pantryProvider,
      upkeepProvider,
      sriSettingsProvider,
    ]) {
      _ref.invalidate(provider);
    }
  }

  static CashActionException get _onlyShared => CashActionException(
      tr('Para esto hace falta conectar la app a un servidor.'));

  @override
  Future<void> leaveHousehold() => throw _onlyShared;
  @override
  Future<void> joinHousehold(String invitationToken) => throw _onlyShared;
  @override
  Future<String> recoveryCodeFor(HouseholdMember member) => throw _onlyShared;
  @override
  Future<void> makeOwner(HouseholdMember member, String password) =>
      throw _onlyShared;
  @override
  Future<void> importFromDevice(RegisteredUser user, String password) =>
      throw _onlyShared;

  @override
  Future<void> signOut() async =>
      _ref.read(authSessionProvider.notifier).state = null;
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
  final int pending; // Movimientos anotados que faltan por enviar
  const SyncStatus(
      {this.loading = false,
      this.loadedOnce = false,
      this.error,
      this.pending = 0});
}

final syncStatusProvider = StateProvider<SyncStatus>((ref) {
  ref.watch(authSessionProvider);
  return const SyncStatus();
});

class SharedHouseholdActions implements HouseholdActions {
  final Ref _ref;
  final ApiClient _api;
  int _refreshNumber = 0;
  String? _snapshotUser;
  HouseholdSnapshot? _snapshot;
  // La versión de los datos que muestra [_snapshot]. No se guarda: al abrir la app siempre se carga todo.
  String? _version;
  DateTime? _checkedAt;
  Future<void>? _sending;
  String? _sendingUser;
  String? _sendingId; // El movimiento cuya respuesta se espera
  SharedHouseholdActions(this._ref, this._api);

  /// Cuánto se espera al servidor antes de dejar que la persona siga. El envío continúa.
  static const _patience = Duration(seconds: 4);

  static final _day = DateFormat('dd/MM/yyyy');

  String get _userId =>
      _ref.read(authSessionProvider)?.id ??
      (throw CashActionException(tr('Vuelve a entrar para continuar.')));

  /// Envía lo pendiente y trae lo que cambiaron las demás personas.
  @override
  Future<void> refresh() async {
    final user = _ref.read(authSessionProvider);
    if (user == null) return;
    final number = ++_refreshNumber;
    // Una respuesta vieja, o de otra sesión, no debe pisar a una más nueva.
    bool isCurrent() =>
        number == _refreshNumber &&
        _ref.read(authSessionProvider)?.id == user.id;
    if (_snapshotUser != user.id) {
      _snapshotUser = user.id;
      _snapshot = HouseholdSnapshot.load(user.id);
      _version = null;
      _checkedAt = _snapshot?.savedAt;
    }
    _render(user.id, loading: true);
    try {
      await _send(user.id);
      await PendingChecks.send(
          _api, user.id, () => _ref.read(authSessionProvider)?.id == user.id);
      // Se pregunta antes de cargar, así un cambio que llegue mientras tanto se nota la próxima vez.
      final version = (await _api.get('/api/version'))['version'];
      if (!isCurrent()) return;
      if (version == _version && !_isTimerRunning) {
        _checkedAt = DateTime.now();
        return _render(user.id);
      }
      final sent = PendingQueue.load(user.id).where((p) => p.isSent).toList();
      final sentChecks = PendingChecks.sent(user.id);
      final names = [
        'catalogs',
        'transactions/recent',
        'transactions',
        'bills',
        'installments',
        'goals',
        'family',
        'children',
        'shopping',
        'pantry',
        'upkeep',
        'reports/months'
      ];
      final answers =
          await Future.wait(names.map((name) => _api.get('/api/$name')));
      if (!isCurrent()) return;
      final snapshot =
          HouseholdSnapshot(DateTime.now(), Map.fromIterables(names, answers));
      _snapshot = snapshot;
      _version = version;
      _checkedAt = snapshot.savedAt;
      await PendingChecks.confirm(user.id, sentChecks);
      for (final id in [
        ...sent.map((p) => p.id),
        // El servidor recibió estos aunque su respuesta se haya perdido.
        for (final t in snapshot.data['transactions/recent']) t['id'] as String
      ]) {
        if (PendingQueue.find(user.id, id)?.isDeleted == false) {
          await PendingQueue.remove(user.id, id);
        }
      }
      _render(user.id);
      await snapshot.save(user.id);
    } on CashActionException catch (e) {
      if (!isCurrent()) return;
      if (e.sessionExpired) return _expireSession();
      _render(user.id, error: e.noConnection ? _offlineMessage() : e.message);
    }
  }

  /// Los minutos de un hijo o hija se gastan sin que nadie cambie nada.
  bool get _isTimerRunning => (_snapshot?.data['children'] as List? ?? [])
      .any((c) => c['secondsLeft'] != null);

  String _offlineMessage() {
    final checkedAt = _checkedAt;
    return checkedAt == null
        ? tr('No hay conexión con el servidor.')
        : tr('Sin conexión. Ves los datos del {}.', [DateFormat('dd/MM, HH:mm').format(checkedAt)]);
  }

  /// Muestra lo último que se sabe del servidor más lo que falta por enviar.
  void _render(String userId, {bool loading = false, String? error}) {
    final queue = PendingQueue.load(userId);
    final pending = queue.where((p) => !p.isDeleted).toList();
    final snapshot = _snapshot;
    if (snapshot != null) {
      _show(snapshot);
      if (pending.isNotEmpty) {
        _ref.read(accountsProvider.notifier).state = pending.fold(
            _ref.read(accountsProvider),
            (accounts, p) => applyMovement(accounts, p.movement));
        final now = DateTime.now();
        final paid = {
          for (final p in pending)
            if (RecurringBillModel.monthKey(p.movement.date) ==
                RecurringBillModel.monthKey(now))
              p.movement.billId
        };
        _ref.read(recurringBillsProvider.notifier).state = [
          for (final b in _ref.read(recurringBillsProvider))
            paid.contains(b.id)
                ? b.withPaidMonth(RecurringBillModel.monthKey(now))
                : b
        ];
        _ref.read(transactionsListProvider.notifier).state = [
          ...pending.map((p) => p.shown),
          ..._ref.read(transactionsListProvider)
        ]..sort((a, b) => b.date.compareTo(a.date));
      }
    }
    _ref.read(syncStatusProvider.notifier).state = SyncStatus(
      loading: loading,
      loadedOnce: snapshot != null,
      error: error,
      pending: queue.where((p) => !p.isSent).length,
    );
  }

  /// Un solo envío a la vez. El de otra persona se espera, sin heredar su resultado.
  Future<void> _send(String userId) async {
    while (_sending != null && _sendingUser != userId) {
      try {
        await _sending;
      } on CashActionException {
        // Le corresponde a la otra sesión.
      }
    }
    _sendingUser = userId;
    await (_sending ??=
        _sendPending(userId).whenComplete(() => _sending = null));
  }

  Future<void> _sendPending(String userId) async {
    final tried = <(String, bool)>{};
    while (true) {
      // La API usa la sesión abierta: lo de una persona no debe salir a nombre de otra.
      if (_ref.read(authSessionProvider)?.id != userId) return;
      final next = PendingQueue.load(userId)
          .where((p) => !p.isSent && !tried.contains((p.id, p.isDeleted)))
          .firstOrNull;
      if (next == null) return;
      tried.add((next.id, next.isDeleted));
      if (next.isDeleted) {
        await _sendDeletion(userId, next);
        continue;
      }
      _sendingId = next.id;
      try {
        await PendingQueue.save(userId, next.asTried());
        await _api.post(next.path, next.body);
        if (PendingQueue.find(userId, next.id)?.isDeleted == false) {
          await PendingQueue.save(userId, next.asSent());
        }
      } on CashActionException catch (e) {
        if (e.noConnection || e.sessionExpired) rethrow;
        // Los demás no deben esperar por uno que el servidor no acepta.
        if (PendingQueue.find(userId, next.id)?.isDeleted == false) {
          await PendingQueue.save(userId, next.withError(e.message));
        }
      } finally {
        _sendingId = null;
      }
    }
  }

  Future<void> _sendDeletion(String userId, PendingMovement item) async {
    try {
      await _api.delete('/api/transactions/${item.id}');
    } on CashActionException catch (e) {
      // No encontrarlo es lo esperado cuando nunca llegó.
      if (!e.notFound) rethrow;
    }
    await PendingQueue.remove(userId, item.id);
  }

  Future<void> _expireSession() async {
    await _forgetSnapshot();
    await ApiSession.clear();
    _ref.read(authSessionProvider.notifier).state = null;
  }

  Future<void> _forgetSnapshot() async {
    final userId = _snapshotUser;
    _snapshotUser = null;
    _snapshot = null;
    _version = null;
    _checkedAt = null;
    _refreshNumber++;
    if (userId != null) await HouseholdSnapshot.clear(userId);
  }

  /// Entrar o salir de un hogar cierra la sesión anterior y entrega otra.
  Future<void> _useSession(dynamic json) async {
    final session = ApiClient.sessionFrom(json);
    await session.save();
    await _forgetSnapshot();
    _ref.read(authSessionProvider.notifier).state = session.user;
    await refresh();
  }

  static double _number(dynamic value) => (value as num).toDouble();

  static TxItem _movement(dynamic t) => TxItem(
        id: t['id'],
        description: t['description'],
        amount: _number(t['amount']),
        type: t['type'],
        categoryName: t['categoryName'],
        accountName: t['accountName'],
        destinationAccountName: t['destinationAccountName'],
        memberName: t['memberName'],
        memberId: t['userId'],
        date: DateTime.parse(t['date']).toLocal(),
        installmentId: t['installmentId'],
      );

  void _show(HouseholdSnapshot snapshot) {
    final data = snapshot.data;
    final catalogs = data['catalogs'];
    final family = data['family'];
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
    final incomeIds = {for (final c in categories) if (c.type == 1) c.id};

    _ref.read(accountsProvider.notifier).state = [
      for (final a in catalogs['accounts'])
        AccountModel(
            id: a['id'],
            name: a['name'],
            type: a['accountType'],
            balance: _number(a['balance']),
            dueDate: DateTime.tryParse(a['dueDate'] ?? ''))
    ];
    _ref.read(categoriesProvider.notifier).state = categories;
    // El mes completo hace falta para los totales aunque pase de los más recientes.
    final movements = {
      for (final t in [
        ...data['transactions/recent'],
        ...data['transactions']
      ])
        t['id'] as String: _movement(t)
    }.values.toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    _ref.read(transactionsListProvider.notifier).state = movements;
    _ref.read(serverMonthsProvider.notifier).state = [
      // Falta en lo que guardó una versión anterior.
      for (final m in data['reports/months'] ?? const [])
        MonthSummary(
          DateTime(m['year'], m['month']),
          income: _number(m['income']),
          expense: _number(m['expense']),
          expenseByCategory: {
            for (final c in m['categories'])
              if (categoryNames[c['categoryId']] case final name?)
                name: _number(c['total'])
          },
          smallCount: m['small']['count'],
          smallTotal: _number(m['small']['total']),
        )
    ];
    // El servidor dice si se pagó en el mes en que respondió, no en el mes actual.
    final paidMonth = RecurringBillModel.monthKey(snapshot.savedAt);
    _ref.read(recurringBillsProvider.notifier).state = [
      for (final b in data['bills'])
        RecurringBillModel(
          id: b['id'],
          title: b['name'],
          category: categoryNames[b['categoryId']] ?? '',
          amount: _number(b['amount']),
          dueDay: b['dueDayOfMonth'],
          isIncome: incomeIds.contains(b['categoryId']),
          paidMonth: b['isPaidThisMonth'] ? paidMonth : null,
          // Lo guardado por una versión anterior no los tiene.
          everyMonths: b['everyMonths'] ?? 1,
          dueMonth: b['dueMonth'] ?? 1,
        )
    ];
    _ref.read(installmentsProvider.notifier).state = [
      for (final i in data['installments'])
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
      for (final g in data['goals'])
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
    _ref.read(childrenProvider.notifier).state = [
      // Lo guardado por una versión anterior no los tiene.
      for (final c in data['children'] ?? [])
        ChildProfile.fromServer(c, snapshot.savedAt)
    ];
    _ref.read(shoppingProvider.notifier).state = ShoppingList.fromServer(
        data['shopping'],
        _snapshotUser == null ? const {} : PendingChecks.load(_snapshotUser!));
    _ref.read(pantryProvider.notifier).state = [
      // Lo guardado por una versión anterior no la tiene.
      for (final i in data['pantry'] ?? []) PantryItem.fromJson(i)
    ];
    _ref.read(upkeepProvider.notifier).state = upkeepFromServer(data['upkeep']);
  }

  static EmailInvitation _invitation(dynamic i) => EmailInvitation(
        id: i['id'],
        invitedName: i['invitedName'],
        invitedEmail: i['invitedEmail'],
        token: i['invitationToken'],
      );

  /// Para lo que no cambia lo que se ve. Una sesión vencida se cierra.
  Future<T> _ask<T>(Future<T> Function() request) async {
    try {
      return await request();
    } on CashActionException catch (e) {
      if (e.sessionExpired) await _expireSession();
      rethrow;
    }
  }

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
      (throw CashActionException(tr('Esa cuenta ya no existe.')));

  String _categoryId(String name) =>
      _ref
          .read(categoriesProvider)
          .where((c) => c.name == name)
          .firstOrNull
          ?.id ??
      (throw CashActionException(tr('Esa categoría ya no existe.')));

  @override
  Future<List<TxItem>> movementsBetween(DateTime from, DateTime to) async {
    final months = [
      for (var m = DateTime(from.year, from.month);
          !m.isAfter(to);
          m = DateTime(m.year, m.month + 1))
        m
    ];
    final answers = await Future.wait(months.map((m) =>
        _api.get('/api/transactions?year=${m.year}&month=${m.month}')));
    // Uno sin enviar puede estar ya en el servidor, si solo se perdió la respuesta.
    return {
      for (final t in _ref.read(transactionsListProvider))
        if (t.isPending) t.id: t,
      for (final answer in answers)
        for (final t in answer) t['id'] as String: _movement(t),
    }.values.toList();
  }

  @override
  Future<MovementPage> searchMovements(MovementFilter filter,
      {String? after}) async {
    final amount = parseAmount(filter.text);
    final text = filter.text.trim();
    final query = Uri(queryParameters: {
      'count': '100',
      if (after != null) 'after': after,
      if (text.isNotEmpty)
        'text': {
          text,
          ...storedTexts(text, [
            for (final a in _ref.read(accountsProvider)) a.name,
            for (final c in _ref.read(categoriesProvider)) c.name
          ])
        },
      if (amount != null) 'amount': '$amount',
      if (filter.type != null) 'type': '${filter.type}',
      if (filter.category != null) 'categoryId': _categoryId(filter.category!),
      if (filter.account != null) 'accountId': _accountId(filter.account),
      if (filter.member != null) 'member': filter.member,
      if (filter.from != null) 'from': AccountModel.dateText(filter.from),
      if (filter.to != null) 'to': AccountModel.dateText(filter.to),
    }).query;
    final dynamic answer;
    try {
      answer = await _api.get('/api/transactions/search?$query');
    } on CashActionException catch (e) {
      if (e.sessionExpired) await _expireSession();
      if (!e.noConnection || after != null) rethrow;
      return MovementPage.of(_ref.read(transactionsListProvider), filter,
          isOffline: true);
    }
    final items = [for (final t in answer['items']) _movement(t)];
    final totals = answer['totals'];
    if (totals == null) return MovementPage(items, next: answer['next']);
    // Uno sin enviar puede estar ya en el servidor, si solo se perdió la respuesta.
    final known = {for (final t in items) t.id};
    final waiting = _ref
        .read(transactionsListProvider)
        .where((t) => t.isPending && filter.matches(t) && !known.contains(t.id))
        .toList();
    return MovementPage([...waiting, ...items],
        next: answer['next'],
        totals: MovementTotals(totals['count'], _number(totals['income']),
                _number(totals['expense'])) +
            MovementTotals.of(waiting));
  }

  @override
  Future<String?> importMovements(
      String account, List<TxItem> movements, double? balance) async {
    final userId = _userId;
    final items = [
      for (final tx in movements)
        tx.copyWith(id: newMovementId(), memberId: userId)
    ];
    for (final tx in items) {
      await PendingQueue.save(userId, _pending(tx));
    }
    await refresh();
    final ids = items.map((t) => t.id).toSet();
    final waiting = PendingQueue.load(userId)
        .where((p) => !p.isSent && ids.contains(p.id))
        .length;
    if (waiting > 0) {
      return tr('Faltan {} movimientos por enviar. Los verás marcados en Hoy.{}', [waiting, balance == null ? '' : tr(' El saldo no se cambió. Cuando se envíen, corrígelo en Billeteras.')]);
    }
    if (balance == null) return null;
    // El saldo del banco ya puede incluir un movimiento anterior que sigue sin enviar.
    if (PendingQueue.load(userId).any((p) =>
        !p.isSent &&
        (p.movement.accountName == account ||
            p.movement.destinationAccountName == account))) {
      return tr('El saldo no se cambió, porque esta cuenta tiene movimientos sin enviar. Cuando se envíen, corrígelo en Billeteras.');
    }
    final target =
        _ref.read(accountsProvider).firstWhere((a) => a.name == account);
    try {
      await updateAccount(target, target.name, target.type, balance);
      return null;
    } on CashActionException {
      return tr('Los movimientos se guardaron, pero el saldo no se cambió. Corrígelo en Billeteras.');
    }
  }

  PendingMovement _pending(TxItem tx) => PendingMovement(
      tx,
      tx.type == 3 ? '/api/catalogs/accounts/transfer' : '/api/transactions',
      _movementBody(tx));

  Map<String, dynamic> _movementBody(TxItem tx) => {
        'id': tx.id,
        'amount': tx.amount,
        'description': tx.description,
        'date': tx.date.toUtc().toIso8601String(),
        if (tx.type == 3) ...{
          'sourceAccountId': _accountId(tx.accountName),
          'destinationAccountId': _accountId(tx.destinationAccountName),
        } else ...{
          'accountId': _accountId(tx.accountName),
          'categoryId': _categoryId(tx.categoryName),
          'type': tx.type,
          if (tx.billId != null) 'billId': tx.billId,
        }
      };

  @override
  Future<void> addMovement(TxItem tx) => 
      _enqueue(tx.copyWith(id: newMovementId(), memberId: _userId));

  /// [previous] es lo que vuelve a quedar por enviar si el servidor no acepta el cambio.
  Future<void> _enqueue(TxItem tx, {PendingMovement? previous}) async {
    final userId = _userId;
    final item = _pending(tx);
    // Se guarda antes de enviarlo: si se corta la conexión o se cierra la app, no se pierde.
    await PendingQueue.save(userId, item);
    await Future.any([refresh(), Future<void>.delayed(_patience)]);

    final rejected = PendingQueue.load(userId)
        .where((p) => p.id == tx.id && p.error != null)
        .firstOrNull;
    if (rejected != null) {
      await PendingQueue.remove(userId, tx.id);
      if (previous != null) await PendingQueue.save(userId, previous);
      _render(userId);
      throw CashActionException(rejected.error!);
    }
  }

  @override
  Future<void> updateMovement(TxItem original, TxItem changed) async {
    final item = PendingQueue.find(_userId, original.id);
    if (item != null && !item.isSent) {
      // Si el servidor lo rechazó, no lo tiene. Si no respondió, puede que sí.
      if (item.id == _sendingId || (item.wasTried && item.error == null)) {
        throw CashActionException(
            tr('Podrás cambiarlo cuando llegue al servidor. Si no quieres esperar, elimínalo y anótalo otra vez.'));
      }
      return _enqueue(changed, previous: item);
    }
    final isTransfer = changed.type == 3;
    await _change(() => _api.put('/api/transactions/${original.id}', {
          'accountId': _accountId(changed.accountName),
          'categoryId': isTransfer ? null : _categoryId(changed.categoryName),
          'destinationAccountId':
              isTransfer ? _accountId(changed.destinationAccountName) : null,
          'amount': changed.amount,
          'description': changed.description,
          'date': changed.date.toUtc().toIso8601String(),
        }));
  }

  @override
  Future<void> deleteMovement(TxItem tx) async {
    if (!tx.isPending) {
      return _change(() => _api.delete('/api/transactions/${tx.id}'));
    }
    final userId = _userId;
    final item = PendingQueue.find(userId, tx.id);
    if (item != null && item.wasTried) {
      await PendingQueue.save(userId, item.asDeleted());
      await Future.any([refresh(), Future<void>.delayed(_patience)]);
      return;
    }
    await PendingQueue.remove(userId, tx.id);
    _render(userId, error: _ref.read(syncStatusProvider).error);
  }

  @override
  Future<void> addAccount(String name, String type, double balance,
          {DateTime? dueDate}) =>
      _change(() => _api.post('/api/catalogs/accounts', {
            'name': name,
            'accountType': type,
            'initialBalance': balance,
            'dueDate': AccountModel.dateText(dueDate),
          }));

  @override
  Future<void> setDueDate(AccountModel loan, DateTime? date) =>
      _change(() => _api.put('/api/catalogs/accounts/${loan.id}/due-date',
          {'dueDate': AccountModel.dateText(date)}));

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
  Future<void> updateCategory(CategoryModel category, CategoryModel changed) =>
      _change(() => _api.put('/api/catalogs/categories/${category.id}', {
            'name': changed.name,
            'monthlyBudget': changed.monthlyBudget,
            'bucket503020': changed.bucket503020,
          }));

  Map<String, dynamic> _billBody(RecurringBillModel bill) => {
        'name': bill.title,
        'categoryId': _categoryId(bill.category),
        'amount': bill.amount,
        'dueDayOfMonth': bill.dueDay,
        'everyMonths': bill.everyMonths,
        'dueMonth': bill.dueMonth,
      };

  @override
  Future<void> addBill(RecurringBillModel bill) =>
      _change(() => _api.post('/api/bills', _billBody(bill)));

  @override
  Future<void> updateBill(RecurringBillModel changed) => _change(
      () => _api.put('/api/bills/${changed.id}', _billBody(changed)));

  @override
  Future<void> payBill(RecurringBillModel bill, String account, String category,
          double amount) =>
      _change(() => _api.post('/api/bills/${bill.id}/pay', {
            'accountId': _accountId(account),
            'categoryId': _categoryId(category),
            'amount': amount,
          }));

  @override
  Future<void> linkBill(RecurringBillModel bill, TxItem movement) {
    if (movement.isPending) {
      throw CashActionException(
          tr('Ese movimiento todavía no llega al servidor. Vuelve a intentarlo cuando se envíe.'));
    }
    return _change(() => _api.post(
        '/api/bills/${bill.id}/payments', {'transactionId': movement.id}));
  }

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
  Future<void> updateGoal(SavingsGoalModel goal, String title, double target,
      String deadline, double? saved) {
    final day = _day.parse(deadline);
    return _change(() => _api.put('/api/goals/${goal.id}', {
          'title': title,
          'targetAmount': target,
          'currentAmount': saved,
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
      throw CashActionException(tr('Invita a la persona a tu hogar.'));

  @override
  Future<void> removeMember(HouseholdMember member) =>
      _change(() => _api.delete('/api/family/members/${member.id}'));

  @override
  Future<String> newRecoveryCode(String password) async =>
      (await _api.post('/api/account/recovery-code',
          {'password': password}))['recoveryCode'];

  @override
  Future<void> deleteOwnAccount(String password) async {
    _requireNothingPending();
    final userId = _userId;
    await _ask(
        () => _api.post('/api/account/delete', {'password': password}));
    await PendingQueue.clear(userId);
    await PendingChecks.clear(userId);
    // Una cuenta de este dispositivo con el mismo correo conserva lo que eligió.
    final email = _ref.read(authSessionProvider)?.email;
    if (email != null &&
        !CashStorageEngine.getRegisteredUsers().any((u) => u.email == email)) {
      await SriSettings.forget(email);
    }
    await _expireSession();
  }

  @override
  Future<String> recoveryCodeFor(HouseholdMember member) async =>
      (await _api.post('/api/family/members/${member.id}/recovery-code',
          {}))['recoveryCode'];

  @override
  Future<void> makeOwner(HouseholdMember member, String password) =>
      _change(() => _api.put('/api/family/owner',
          {'userId': member.id, 'password': password}));

  void _requireNothingPending() {
    if (PendingQueue.load(_userId).any((p) => !p.isSent)) {
      throw CashActionException(
          tr('Tienes movimientos por enviar a este hogar. Espera a que se envíen o elimínalos.'));
    }
  }

  @override
  Future<void> leaveHousehold() async {
    _requireNothingPending();
    await _useSession(await _api.delete('/api/family/members/$_userId'));
  }

  @override
  Future<void> joinHousehold(String invitationToken) async {
    _requireNothingPending();
    await _useSession(await _api
        .post('/api/family/join', {'invitationToken': invitationToken}));
  }

  @override
  Future<void> importFromDevice(RegisteredUser user, String password) async {
    if (!await PasswordHasher.verify(password, user.passwordHash)) {
      throw CashActionException(tr('La contraseña no es correcta.'));
    }
    await _change(() => _api.post('/api/import', deviceData(user.email)));
    _ref.read(sriSettingsProvider.notifier).add(SriSettings.saved(user.email));
  }

  @override
  Future<Backup> backup() async {
    // Antes se envía lo pendiente. Si algo no se pudo enviar, la copia estaría incompleta.
    await refresh();
    _requireNothingPending();
    final household =
        await _ask(() => _api.get('/api/export')) as Map<String, dynamic>;
    return Backup.shared(
        {...household, 'sri': _ref.read(sriSettingsProvider).toJson()},
        _ref.read(clockProvider)());
  }

  @override
  Future<void> restore(Backup copy) async {
    final user = _ref.read(authSessionProvider);
    if (user == null) return;
    final data = await copy.forServer(user);
    await _change(() => _api.post('/api/import', data));
    _ref.read(sriSettingsProvider.notifier).add(copy.sri);
  }

  @override
  Future<void> signOut() => _expireSession();
}

/// Si el hogar no tiene nada anotado. El servidor solo recibe una copia así.
final isHouseholdEmptyProvider = Provider<bool>((ref) {
  final shopping = ref.watch(shoppingProvider);
  return ref.watch(transactionsListProvider).isEmpty &&
      ref.watch(recurringBillsProvider).isEmpty &&
      ref.watch(installmentsProvider).isEmpty &&
      ref.watch(savingsGoalsProvider).isEmpty &&
      ref.watch(childrenProvider).isEmpty &&
      shopping.items.isEmpty &&
      shopping.frequent.isEmpty &&
      ref.watch(pantryProvider).isEmpty &&
      ref.watch(upkeepProvider).isEmpty &&
      ref.watch(accountsProvider).every((a) => a.balance == 0);
});

/// Lo que una persona guardó en este dispositivo, como lo recibe el servidor.
Map<String, dynamic> deviceData(String email) {
  String utc(DateTime date) => date.toUtc().toIso8601String();
  DateTime deadline(String text) {
    final day = DateFormat('dd/MM/yyyy').tryParse(text);
    // Versiones anteriores aceptaban cualquier texto como fecha.
    if (day == null) return DateTime.now().add(const Duration(days: 365));
    return DateTime.utc(day.year, day.month, day.day, 12);
  }

  return {
    'accounts': [
      for (final a in CashStorageEngine.getAccounts(email))
        {
          'name': a.name,
          'type': a.type,
          'balance': a.balance,
          'dueDate': AccountModel.dateText(a.dueDate),
        }
    ],
    'categories': [
      for (final c in CashStorageEngine.getCategories(email))
        {
          'name': c.name,
          'type': c.type,
          'monthlyBudget': c.monthlyBudget,
          'bucket503020': c.bucket503020,
        }
    ],
    'movements': [
      for (final t in CashStorageEngine.getTransactions(email))
        {
          'description': t.description,
          'amount': t.amount,
          'type': t.type,
          'category': t.categoryName,
          'account': t.accountName,
          'destinationAccount': t.destinationAccountName,
          'memberName': t.memberName,
          'date': utc(t.date),
          'billId': t.billId,
          'installmentId': t.installmentId,
        }
    ],
    'bills': [
      for (final b in CashStorageEngine.getBills(email))
        {
          'id': b.id,
          'name': b.title,
          'category': b.category,
          'amount': b.amount,
          'dueDay': b.dueDay,
          'everyMonths': b.everyMonths,
          'dueMonth': b.dueMonth,
        }
    ],
    'installments': [
      for (final i in CashStorageEngine.getInstallments(email))
        {
          'id': i.id,
          'cardName': i.cardName,
          'description': i.description,
          'totalAmount': i.totalAmount,
          'totalInstallments': i.totalMonths,
          'paidInstallments': i.paidMonths,
          'paidAmount': i.paidAmount,
          'cutOffDay': i.cutOffDay,
          'dueDay': i.paymentDueDay,
        }
    ],
    'goals': [
      for (final g in CashStorageEngine.getGoals(email))
        {
          'title': g.title,
          'targetAmount': g.targetAmount,
          'currentAmount': g.currentAmount,
          'targetDate': utc(deadline(g.deadline)),
        }
    ],
    'children': LocalChores(email).forServer(),
    'shopping': LocalShopping(email).forServer(),
    'pantry': LocalPantry.forServer(LocalPantry(email).list()),
    'upkeep': LocalUpkeep(email).forServer(),
  };
}
