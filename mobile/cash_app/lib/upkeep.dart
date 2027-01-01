import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_client.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'planning.dart';
import 'providers.dart';
import 'storage.dart';

// ============================================================================
// MANTENIMIENTOS Y VENCIMIENTOS DEL HOGAR
// ============================================================================
enum UpkeepKind {
  /// Algo que hay que hacer, como lavar la cisterna.
  maintenance,

  /// Algo que deja de valer, como un pasaporte o una garantía.
  expiry;

  /// Como lo guarda el servidor.
  int get number => index + 1;
  static UpkeepKind of(int? number) => number == 2 ? expiry : maintenance;
}

class UpkeepItem {
  final String id;
  final String title;
  final UpkeepKind kind;
  final DateTime? dueDate; // Null si ya se hizo y no se repite
  final int everyMonths; // 0 si no se repite
  final int noticeDays; // Con cuántos días de anticipación avisa
  final String note;
  final DateTime? lastDoneOn;
  const UpkeepItem(this.id, this.title, this.kind,
      {this.dueDate,
      this.everyMonths = 0,
      this.noticeDays = 0,
      this.note = '',
      this.lastDoneOn});

  factory UpkeepItem.fromJson(Map<String, dynamic> j) => UpkeepItem(
      j['id'] ?? '', j['title'], UpkeepKind.of(j['kind']),
      dueDate: DateTime.tryParse(j['dueDate'] ?? ''),
      everyMonths: j['everyMonths'] ?? 0,
      noticeDays: j['noticeDays'] ?? 0,
      note: j['note'] ?? '',
      lastDoneOn: DateTime.tryParse(j['lastDoneOn'] ?? ''));

  /// Las fechas van sin hora, para que sean el mismo día en cualquier zona.
  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'kind': kind.number,
        'dueDate': AccountModel.dateText(dueDate),
        'everyMonths': everyMonths,
        'noticeDays': noticeDays,
        'note': note,
        'lastDoneOn': AccountModel.dateText(lastDoneOn),
      };

  bool get isExpiry => kind == UpkeepKind.expiry;
  bool get isFinished => dueDate == null;

  /// Negativo si la fecha ya pasó.
  int? daysFrom(DateTime now) => dueDate == null
      ? null
      : DateTime.utc(dueDate!.year, dueDate!.month, dueDate!.day)
          .difference(DateTime.utc(now.year, now.month, now.day))
          .inDays;

  /// Si ya pasó la fecha o entró en los días de aviso.
  bool needsAttention(DateTime now) =>
      dueDate != null && daysFrom(now)! <= noticeDays;

  UpkeepItem completed(DateTime doneOn, DateTime? next) =>
      UpkeepItem(id, title, kind,
          dueDate: next,
          everyMonths: everyMonths,
          noticeDays: noticeDays,
          note: note,
          lastDoneOn: doneOn);

  /// La fecha que sigue si se hace el día [doneOn], o null si no se repite. Un seguro renovado antes de tiempo sigue
  /// desde su vencimiento, y un mantenimiento desde el día en que se hizo.
  DateTime? nextAfter(DateTime doneOn) {
    if (everyMonths == 0) return null;
    final from = isExpiry && dueDate != null ? dueDate! : doneOn;
    for (var i = 1;; i++) {
      final next =
          dueDateIn(DateTime(from.year, from.month + everyMonths * i), from.day);
      if (next.isAfter(doneOn)) return next;
    }
  }
}

/// Lo que cuesta un mantenimiento o una renovación, si se anota como gasto.
typedef UpkeepCost = ({double amount, String account, String category});

/// Una idea para empezar. La fecha la pone la persona, y puede cambiar lo demás.
typedef UpkeepIdea = ({
  String title,
  UpkeepKind kind,
  int everyMonths,
  int noticeDays
});

List<UpkeepIdea> get upkeepIdeas => [
      for (final (title, months) in [
        (tr('Lavar la cisterna o el tanque de agua'), 6),
        (tr('Cambiar el filtro de agua'), 6),
        (tr('Revisar el calefón y la instalación de gas'), 12),
        (tr('Recargar el extintor'), 12),
        (tr('Fumigar la casa'), 6),
        (tr('Limpiar los canales del techo'), 6),
        (tr('Dar mantenimiento al auto'), 6),
        (tr('Vacunar a la mascota'), 12),
      ])
        (
          title: title,
          kind: UpkeepKind.maintenance,
          everyMonths: months,
          noticeDays: 7
        ),
      for (final (title, months) in [
        (tr('Cédula'), 0),
        (tr('Pasaporte'), 0),
        (tr('Licencia de conducir'), 0),
        (tr('Matrícula del vehículo'), 12),
        (tr('Seguro del vehículo'), 12),
        (tr('Seguro médico'), 12),
        (tr('Contrato de arriendo'), 0),
        (tr('Garantía de un electrodoméstico'), 0),
      ])
        (
          title: title,
          kind: UpkeepKind.expiry,
          everyMonths: months,
          noticeDays: 30
        ),
    ];

/// Lo que tiene fecha va primero, de la más próxima a la más lejana.
List<UpkeepItem> _sorted(Iterable<UpkeepItem> items) => items.toList()
  ..sort((a, b) {
    final (x, y) = (a.dueDate, b.dueDate);
    if (x == null || y == null) {
      return x == y ? a.title.compareTo(b.title) : (x == null ? 1 : -1);
    }
    final byDate = x.compareTo(y);
    return byDate != 0 ? byDate : a.title.compareTo(b.title);
  });

/// Lo guardado por una versión anterior no tiene la lista.
List<UpkeepItem> upkeepFromServer(dynamic json) => _sorted([
      for (final i in json ?? const []) UpkeepItem.fromJson(i),
    ]);

final upkeepProvider = StateProvider<List<UpkeepItem>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return const [];
  return LocalUpkeep(user.email).list();
});

/// Lanza [CashActionException] cuando no se puede completar.
abstract class UpkeepActions {
  Future<void> add(UpkeepItem item);
  Future<void> update(UpkeepItem changed);
  Future<void> delete(UpkeepItem item);

  /// Con el mismo [movementId] no se anota dos veces el gasto.
  Future<void> complete(
      String movementId, UpkeepItem item, DateTime doneOn, DateTime? next,
      {UpkeepCost? cost});
}

final upkeepActionsProvider = Provider<UpkeepActions>((ref) =>
    AppConfig.isShared
        ? SharedUpkeepActions(ref, ref.watch(apiClientProvider))
        : LocalUpkeepActions(ref));

// ============================================================================
// EN EL SERVIDOR
// ============================================================================
class SharedUpkeepActions implements UpkeepActions {
  final Ref _ref;
  final ApiClient _api;
  final Future<void> Function()? _refresh;
  SharedUpkeepActions(this._ref, this._api, {Future<void> Function()? refresh})
      : _refresh = refresh;

  Future<void> _change(Future<void> Function() request) async {
    try {
      await request();
    } finally {
      await (_refresh?.call() ??
          _ref.read(householdActionsProvider).refresh());
    }
  }

  @override
  Future<void> add(UpkeepItem item) =>
      _change(() => _api.post('/api/upkeep', item.toJson()));

  @override
  Future<void> update(UpkeepItem changed) =>
      _change(() => _api.put('/api/upkeep/${changed.id}', changed.toJson()));

  @override
  Future<void> delete(UpkeepItem item) =>
      _change(() => _api.delete('/api/upkeep/${item.id}'));

  @override
  Future<void> complete(
          String movementId, UpkeepItem item, DateTime doneOn, DateTime? next,
          {UpkeepCost? cost}) =>
      _change(() => _api.post('/api/upkeep/${item.id}/complete', {
            'movementId': movementId,
            // Lo que la persona vio, por si alguien más lo marcó antes.
            'dueDate': AccountModel.dateText(item.dueDate),
            'lastDoneOn': AccountModel.dateText(item.lastDoneOn),
            'doneOn': AccountModel.dateText(doneOn),
            'nextDueDate': AccountModel.dateText(next),
            if (cost != null) ...{
              'amount': cost.amount,
              'accountId': _idOf(_ref
                  .read(accountsProvider)
                  .where((a) => a.name == cost.account)
                  .map((a) => a.id)),
              'categoryId': _idOf(_ref
                  .read(categoriesProvider)
                  .where((c) => c.name == cost.category)
                  .map((c) => c.id)),
            },
          }));

  static String _idOf(Iterable<String> ids) =>
      ids.firstOrNull ??
      (throw CashActionException(tr('Esa cuenta o categoría ya no existe.')));
}

// ============================================================================
// EN EL DISPOSITIVO
// ============================================================================
class LocalUpkeep {
  final String email;
  LocalUpkeep(this.email);

  String get _key => 'cash_u_${email.toLowerCase().trim()}_upkeep';

  List<UpkeepItem> list() {
    final raw = globalPrefs.getString(_key);
    return raw == null ? [] : upkeepFromServer(jsonDecode(raw));
  }

  Future<void> save(Iterable<UpkeepItem> items) => globalPrefs.setString(
      _key, jsonEncode([for (final i in items) i.toJson()]));

  /// Como lo recibe el servidor al copiar los datos de este dispositivo.
  List<Map<String, dynamic>> forServer() =>
      [for (final i in list()) i.toJson()..remove('id')];
}

class LocalUpkeepActions implements UpkeepActions {
  final Ref _ref;
  LocalUpkeepActions(this._ref);

  RegisteredUser get _user =>
      _ref.read(authSessionProvider) ??
      (throw CashActionException(tr('Vuelve a entrar para continuar.')));

  Future<void> _change(
      Iterable<UpkeepItem> Function(List<UpkeepItem> items) change) async {
    final store = LocalUpkeep(_user.email);
    await store.save(change(store.list()).toList());
    _ref.read(upkeepProvider.notifier).state = store.list();
  }

  @override
  Future<void> add(UpkeepItem item) => _change((all) => [...all, item]);

  @override
  Future<void> update(UpkeepItem changed) =>
      _change((all) => all.map((i) => i.id == changed.id ? changed : i));

  @override
  Future<void> delete(UpkeepItem item) =>
      _change((all) => all.where((i) => i.id != item.id));

  @override
  Future<void> complete(
      String movementId, UpkeepItem item, DateTime doneOn, DateTime? next,
      {UpkeepCost? cost}) async {
    if (cost != null) {
      final now = _ref.read(clockProvider)();
      await _ref.read(householdActionsProvider).addMovement(TxItem(
          id: movementId,
          description: item.title,
          amount: cost.amount,
          type: 2,
          categoryName: cost.category,
          accountName: cost.account,
          memberName: _user.fullName,
          date: DateTime(
              doneOn.year, doneOn.month, doneOn.day, now.hour, now.minute)));
    }
    await update(item.completed(doneOn, next));
  }
}
