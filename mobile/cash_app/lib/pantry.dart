import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_client.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'money.dart';
import 'offline.dart';
import 'providers.dart';
import 'storage.dart';

// ============================================================================
// DESPENSA
// ============================================================================
/// Cuánto queda. El servidor guarda su posición, así que el orden no cambia.
enum PantryLevel { enough, low, out }

class PantryItem {
  final String id;
  final String name;
  final PantryLevel level;
  final DateTime? expiresOn;
  const PantryItem(this.id, this.name,
      {this.level = PantryLevel.enough, this.expiresOn});

  factory PantryItem.fromJson(Map<String, dynamic> j) =>
      PantryItem(j['id'] ?? '', j['name'],
          level: PantryLevel.values[j['level'] ?? 0],
          expiresOn: DateTime.tryParse(j['expiresOn'] ?? ''));

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'level': level.index,
        'expiresOn': AccountModel.dateText(expiresOn),
      };

  /// Lo que se acababa y vuelve a alcanzar es otro, así que la fecha del anterior ya no vale. El servidor hace lo mismo.
  PantryItem withLevel(PantryLevel value) => PantryItem(id, name,
      level: value,
      expiresOn: value == PantryLevel.enough && level != PantryLevel.enough
          ? null
          : expiresOn);

  bool get needsRestock => level != PantryLevel.enough;

  /// Cuántos días faltan para que caduque. Null si no se sabe, o si ya no queda.
  int? daysLeft(DateTime today) {
    final date = expiresOn;
    if (date == null || level == PantryLevel.out) return null;
    // En UTC, porque un día con cambio de hora no dura 24 horas.
    return DateTime.utc(date.year, date.month, date.day)
        .difference(DateTime.utc(today.year, today.month, today.day))
        .inDays;
  }

  bool isExpired(DateTime today) => (daysLeft(today) ?? 0) < 0;
  bool expiresSoon(DateTime today) =>
      !isExpired(today) && (daysLeft(today) ?? 8) <= 7;
}

/// Si dos productos se llaman igual, sin mirar mayúsculas ni tildes.
bool isSameProduct(String a, String b) => productKey(a) == productKey(b);
String productKey(String name) => normalizeText(name.trim());

/// Por nombre, pero primero lo que caduca antes, si es pronto.
List<PantryItem> sortedPantry(Iterable<PantryItem> items, DateTime today) {
  int urgency(PantryItem i) =>
      i.isExpired(today) || i.expiresSoon(today) ? i.daysLeft(today)! : 8;
  return items.toList()
    ..sort((a, b) {
      final order = urgency(a).compareTo(urgency(b));
      return order != 0 ? order : productKey(a.name).compareTo(productKey(b.name));
    });
}

final pantryProvider = StateProvider<List<PantryItem>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return const [];
  return LocalPantry(user.email).list();
});

/// Lanza [CashActionException] cuando no se puede completar.
abstract class PantryActions {
  /// Lo que ya está en la despensa no se repite.
  Future<void> add(List<String> names);

  /// Cambia el nombre y la fecha.
  Future<void> update(PantryItem changed);
  Future<void> setLevel(PantryItem item, PantryLevel level);
  Future<void> delete(PantryItem item);
}

final pantryActionsProvider = Provider<PantryActions>((ref) =>
    AppConfig.isShared
        ? SharedPantryActions(ref.watch(apiClientProvider),
            () => ref.read(householdActionsProvider).refresh())
        : LocalPantryActions(ref));

// ============================================================================
// EN EL SERVIDOR
// ============================================================================
class SharedPantryActions implements PantryActions {
  final ApiClient _api;
  final Future<void> Function() _refresh;
  SharedPantryActions(this._api, this._refresh);

  Future<void> _change(Future<void> Function() request) async {
    try {
      await request();
    } finally {
      await _refresh();
    }
  }

  @override
  Future<void> add(List<String> names) => _change(() async {
        for (final name in names) {
          await _api.post('/api/pantry', {'name': name});
        }
      });

  @override
  Future<void> update(PantryItem changed) =>
      _change(() => _api.put('/api/pantry/${changed.id}', {
            'name': changed.name,
            'expiresOn': AccountModel.dateText(changed.expiresOn)
          }));

  @override
  Future<void> setLevel(PantryItem item, PantryLevel level) => _change(() =>
      _api.put('/api/pantry/${item.id}/level', {'level': level.index}));

  @override
  Future<void> delete(PantryItem item) =>
      _change(() => _api.delete('/api/pantry/${item.id}'));
}

// ============================================================================
// EN EL DISPOSITIVO
// ============================================================================
class LocalPantry {
  final String email;
  LocalPantry(this.email);

  String get _key => 'cash_u_${email.toLowerCase().trim()}_pantry';

  List<PantryItem> list() {
    final raw = globalPrefs.getString(_key);
    return [
      if (raw != null)
        for (final i in jsonDecode(raw) as List) PantryItem.fromJson(i)
    ];
  }

  Future<void> save(List<PantryItem> items) =>
      globalPrefs.setString(_key, jsonEncode(forServer(items)));

  /// Como lo recibe el servidor al copiar los datos de este dispositivo.
  static List<Map<String, dynamic>> forServer(List<PantryItem> items) =>
      [for (final i in items) i.toJson()];
}

class LocalPantryActions implements PantryActions {
  final Ref _ref;
  LocalPantryActions(this._ref);

  Future<void> _change(List<PantryItem> Function(List<PantryItem> all) change) async {
    final user = _ref.read(authSessionProvider) ??
        (throw CashActionException(tr('Vuelve a entrar para continuar.')));
    final store = LocalPantry(user.email);
    final items = change(store.list());
    await store.save(items);
    _ref.read(pantryProvider.notifier).state = items;
  }

  @override
  Future<void> add(List<String> names) => _change((all) {
        for (final name in names) {
          if (!all.any((i) => isSameProduct(i.name, name))) {
            all.add(PantryItem(newMovementId(), name));
          }
        }
        return all;
      });

  @override
  Future<void> update(PantryItem changed) => _change((all) {
        if (all.any((i) =>
            i.id != changed.id && isSameProduct(i.name, changed.name))) {
          throw CashActionException(
              tr('Ya hay un producto con ese nombre en la despensa.'));
        }
        return [
          for (final i in all)
            i.id == changed.id
                ? PantryItem(i.id, changed.name,
                    level: i.level, expiresOn: changed.expiresOn)
                : i
        ];
      });

  @override
  Future<void> setLevel(PantryItem item, PantryLevel level) => _change((all) =>
      [for (final i in all) i.id == item.id ? i.withLevel(level) : i]);

  @override
  Future<void> delete(PantryItem item) =>
      _change((all) => all..removeWhere((i) => i.id == item.id));

  /// Vuelve a haber de lo que se compró. En un hogar compartido lo hace el servidor.
  Future<void> restock(Iterable<String> names) => _change((all) => [
        for (final i in all)
          names.any((name) => isSameProduct(name, i.name))
              ? i.withLevel(PantryLevel.enough)
              : i
      ]);
}
