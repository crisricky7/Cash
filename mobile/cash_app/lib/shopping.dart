import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_client.dart';
import 'household_actions.dart';
import 'language.dart';
import 'models.dart';
import 'offline.dart';
import 'pantry.dart';
import 'providers.dart';
import 'storage.dart';

// ============================================================================
// LISTA DE COMPRAS
// ============================================================================
class ShoppingItem {
  final String id;
  final String name;
  final String quantity; // Texto libre, como "2 kg"
  final double? price; // Por todo lo que dice la cantidad. Null si no se sabe
  final String addedBy;
  final bool isChecked; // Ya está en el carrito
  const ShoppingItem(this.id, this.name,
      {this.quantity = '',
      this.price,
      this.addedBy = '',
      this.isChecked = false});

  factory ShoppingItem.fromJson(Map<String, dynamic> j) =>
      ShoppingItem(j['id'] ?? '', j['name'],
          quantity: j['quantity'] ?? '',
          price: (j['price'] as num?)?.toDouble(),
          addedBy: j['addedBy'] ?? '',
          isChecked: j['isChecked'] ?? false);

  ShoppingItem withChecked(bool value) => ShoppingItem(id, name,
      quantity: quantity, price: price, addedBy: addedBy, isChecked: value);

  static double total(Iterable<ShoppingItem> items) =>
      items.fold(0.0, (s, i) => s + (i.price ?? 0));
}

class ShoppingList {
  final List<ShoppingItem> items;

  /// Lo que se compró antes, con su última cantidad y precio. Primero lo más repetido.
  final List<ShoppingItem> frequent;
  const ShoppingList([this.items = const [], this.frequent = const []]);

  /// [checks] son las marcas que el servidor todavía no confirma.
  factory ShoppingList.fromServer(
      dynamic json, Map<String, PendingCheck> checks) {
    List<ShoppingItem> read(String key) => [
          // Lo guardado por una versión anterior no tiene la lista.
          for (final i in json?[key] ?? const []) ShoppingItem.fromJson(i)
        ];
    return ShoppingList([
      for (final i in read('items')) i.withChecked(checks[i.id]?.value ?? i.isChecked)
    ], read('frequent'));
  }

  List<ShoppingItem> get checked => items.where((i) => i.isChecked).toList();

  /// Lo frecuente que falta en la lista.
  List<ShoppingItem> get suggestions {
    final onList = items.map((i) => i.name.toLowerCase()).toSet();
    return frequent
        .where((i) => !onList.contains(i.name.toLowerCase()))
        .toList();
  }

  /// El producto de la lista que se llama así, si está.
  ShoppingItem? find(String name) =>
      items.where((i) => isSameProduct(i.name, name)).firstOrNull;

  /// Uno nuevo con la cantidad y el precio de la última vez.
  ShoppingItem again(String name) {
    final before =
        frequent.where((i) => isSameProduct(i.name, name)).firstOrNull;
    return ShoppingItem(newMovementId(), name,
        quantity: before?.quantity ?? '', price: before?.price);
  }

  /// Lee "arroz, 2 kg de papas, leche" como tres productos, con el precio de la última vez.
  List<ShoppingItem> parse(String text) => [
        for (final part in text.split(RegExp(r',(?!\d)|\n')))
          if (part.trim().isNotEmpty) _parseOne(part.trim())
      ];

  ShoppingItem _parseOne(String text) {
    final amount = RegExp(
            r'^(\d+(?:[.,]\d+)?\s*(?:kg|kilos?|g|gr|gramos|lb|libras?|l|lt|litros?|ml|unidades|paquetes?|latas?|botellas?|fundas?|cajas?|docenas?)?)\s+(?:de\s+)?(\S.*)$',
            caseSensitive: false)
        .firstMatch(text);
    final name = amount?.group(2) ?? text;
    final quantity = amount?.group(1) ?? '';
    final before = frequent
        .where((i) => i.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    final sameQuantity = quantity.isEmpty || quantity == before?.quantity;
    return ShoppingItem(newMovementId(), name,
        quantity: quantity.isEmpty ? before?.quantity ?? '' : quantity,
        price: sameQuantity ? before?.price : null);
  }
}

final shoppingProvider = StateProvider<ShoppingList>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return const ShoppingList();
  return LocalShopping(user.email).list();
});

/// Lanza [CashActionException] cuando no se puede completar.
abstract class ShoppingActions {
  Future<void> add(List<ShoppingItem> items);
  Future<void> update(ShoppingItem changed);
  Future<void> setChecked(ShoppingItem item, bool isChecked);
  Future<void> delete(ShoppingItem item);

  /// Anota un solo gasto y saca [items] de la lista. Con el mismo [purchaseId] no se anota dos veces.
  Future<void> checkout(String purchaseId, List<ShoppingItem> items,
      String account, String category, double amount);
}

final shoppingActionsProvider = Provider<ShoppingActions>((ref) =>
    AppConfig.isShared
        ? SharedShoppingActions(ref, ref.watch(apiClientProvider))
        : LocalShoppingActions(ref));

// ============================================================================
// EN EL SERVIDOR
// ============================================================================
/// Una marca enviada ([isSent]) se muestra hasta que una respuesta del servidor la incluya, pero no se envía
/// otra vez, porque después alguien más pudo cambiarla.
typedef PendingCheck = ({bool value, bool isSent});

/// Las marcas funcionan sin conexión, porque en muchos supermercados no hay señal.
class PendingChecks {
  static String _key(String userId) => 'cash_checks_v1_$userId';
  static Future<void> _last = Future.value();

  static Map<String, PendingCheck> load(String userId) {
    final raw = globalPrefs.getString(_key(userId));
    return {
      if (raw != null)
        for (final MapEntry(:key, :value)
            in (jsonDecode(raw) as Map<String, dynamic>).entries)
          key: (value: value['value'], isSent: value['isSent'])
    };
  }

  static Future<void> _save(String userId, Map<String, PendingCheck> checks) =>
      checks.isEmpty
          ? globalPrefs.remove(_key(userId))
          : globalPrefs.setString(
              _key(userId),
              jsonEncode({
                for (final MapEntry(:key, :value) in checks.entries)
                  key: {'value': value.value, 'isSent': value.isSent}
              }));

  static Future<void> clear(String userId) => _save(userId, const {});

  static Future<void> set(String userId, String itemId, bool isChecked) =>
      _save(userId, load(userId)..[itemId] = (value: isChecked, isSent: false));

  /// Uno a la vez, para que la última marca sea la que queda.
  static Future<void> send(
      ApiClient api, String userId, bool Function() isCurrent) {
    Future<void> sendAll() async {
      for (final id in load(userId).keys) {
        final check = load(userId)[id];
        if (check == null || check.isSent || !isCurrent()) continue;
        try {
          await api.put('/api/shopping/$id/checked', {'isChecked': check.value});
        } on CashActionException catch (e) {
          // Otra persona ya lo compró o lo quitó.
          if (!e.notFound) rethrow;
        }
        // Si la persona la cambió mientras se enviaba, falta enviar la nueva.
        final checks = load(userId);
        if (checks[id] == check) {
          await _save(
              userId, checks..[id] = (value: check.value, isSent: true));
        }
      }
    }

    final turn = _last.then((_) => sendAll());
    _last = turn.catchError((_) {});
    return turn;
  }

  static Map<String, PendingCheck> sent(String userId) =>
      load(userId)..removeWhere((_, check) => !check.isSent);

  /// Olvida las marcas [sent], que se enviaron antes de pedirle la lista al servidor.
  static Future<void> confirm(String userId, Map<String, PendingCheck> sent) =>
      _save(userId,
          load(userId)..removeWhere((id, check) => sent[id] == check));
}

class SharedShoppingActions implements ShoppingActions {
  final Ref _ref;
  final ApiClient _api;
  final Future<void> Function()? _refresh;
  SharedShoppingActions(this._ref, this._api,
      {Future<void> Function()? refresh})
      : _refresh = refresh;

  Future<void> refresh() =>
      _refresh?.call() ?? _ref.read(householdActionsProvider).refresh();

  Future<void> _change(Future<void> Function() request) async {
    try {
      await request();
    } finally {
      await refresh();
    }
  }

  Map<String, dynamic> _body(ShoppingItem item) =>
      {'name': item.name, 'quantity': item.quantity, 'price': item.price};

  @override
  Future<void> add(List<ShoppingItem> items) => _change(() async {
        // En orden, para que la lista quede como se escribió.
        for (final item in items) {
          // Con el mismo id, repetir un envío que perdió su respuesta no duplica el producto.
          await _api.post('/api/shopping', {
            ..._body(item),
            'id': item.id.isEmpty ? newMovementId() : item.id
          });
        }
      });

  @override
  Future<void> update(ShoppingItem changed) =>
      _change(() => _api.put('/api/shopping/${changed.id}', _body(changed)));

  @override
  Future<void> setChecked(ShoppingItem item, bool isChecked) async {
    final userId = _ref.read(authSessionProvider)?.id;
    if (userId == null) return;
    await PendingChecks.set(userId, item.id, isChecked);
    final list = _ref.read(shoppingProvider);
    _ref.read(shoppingProvider.notifier).state = ShoppingList([
      for (final i in list.items)
        i.id == item.id ? i.withChecked(isChecked) : i
    ], list.frequent);
    try {
      await PendingChecks.send(_api, userId,
          () => _ref.read(authSessionProvider)?.id == userId);
    } on CashActionException {
      // La marca queda guardada. Esto avisa que no hay conexión, o cierra una sesión vencida.
      await refresh();
    }
  }

  @override
  Future<void> delete(ShoppingItem item) =>
      _change(() => _api.delete('/api/shopping/${item.id}'));

  @override
  Future<void> checkout(String purchaseId, List<ShoppingItem> items,
          String account, String category, double amount) =>
      _change(() => _api.post('/api/shopping/checkout', {
            'id': purchaseId,
            'accountId': _idOf(
                _ref.read(accountsProvider).where((a) => a.name == account)
                    .map((a) => a.id)),
            'categoryId': _idOf(
                _ref.read(categoriesProvider).where((c) => c.name == category)
                    .map((c) => c.id)),
            'amount': amount,
            'itemIds': [for (final i in items) i.id],
          }));

  static String _idOf(Iterable<String> ids) =>
      ids.firstOrNull ??
      (throw CashActionException(tr('Esa cuenta o categoría ya no existe.')));
}

// ============================================================================
// EN EL DISPOSITIVO
// ============================================================================
class LocalShopping {
  final String email;
  LocalShopping(this.email);

  String get _key => 'cash_u_${email.toLowerCase().trim()}_shopping';

  List<Map<String, dynamic>> load() {
    final raw = globalPrefs.getString(_key);
    return raw == null
        ? []
        : (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
  }

  Future<void> save(List<Map<String, dynamic>> items) =>
      globalPrefs.setString(_key, jsonEncode(items));

  ShoppingList list() {
    final all = load();
    final bought = <String, List<Map<String, dynamic>>>{};
    for (final i in all.where((i) => i['boughtAt'] != null)) {
      bought.putIfAbsent((i['name'] as String).toLowerCase(), () => []).add(i);
    }
    int compareDates(Map<String, dynamic> a, Map<String, dynamic> b) =>
        (b['boughtAt'] as String).compareTo(a['boughtAt']);
    for (final group in bought.values) {
      group.sort(compareDates);
    }
    final groups = bought.values.toList()
      ..sort((a, b) => a.length == b.length
          ? compareDates(a.first, b.first)
          : b.length.compareTo(a.length));
    return ShoppingList([
      for (final i in all)
        if (i['boughtAt'] == null) ShoppingItem.fromJson(i)
    ], [
      for (final g in groups.take(30)) ShoppingItem.fromJson(g.first)
    ]);
  }

  /// Como lo recibe el servidor al copiar los datos de este dispositivo.
  List<Map<String, dynamic>> forServer() => load();
}

class LocalShoppingActions implements ShoppingActions {
  final Ref _ref;
  LocalShoppingActions(this._ref);

  RegisteredUser get _user =>
      _ref.read(authSessionProvider) ??
      (throw CashActionException(tr('Vuelve a entrar para continuar.')));

  Future<void> _change(
      void Function(List<Map<String, dynamic>> items) change) async {
    final store = LocalShopping(_user.email);
    final items = store.load();
    change(items);
    await store.save(items);
    _ref.read(shoppingProvider.notifier).state = store.list();
  }

  static void _edit(List<Map<String, dynamic>> items, String id,
      Map<String, dynamic> changes) {
    for (final i in items) {
      if (i['id'] == id) i.addAll(changes);
    }
  }

  @override
  Future<void> add(List<ShoppingItem> items) =>
      _change((all) => all.addAll([
            for (final i in items)
              {
                'id': newMovementId(),
                'name': i.name,
                'quantity': i.quantity,
                'price': i.price,
                'addedBy': _user.fullName,
                'isChecked': false,
                'createdAt': DateTime.now().toUtc().toIso8601String(),
              }
          ]));

  @override
  Future<void> update(ShoppingItem changed) =>
      _change((all) => _edit(all, changed.id, {
            'name': changed.name,
            'quantity': changed.quantity,
            'price': changed.price
          }));

  @override
  Future<void> setChecked(ShoppingItem item, bool isChecked) =>
      _change((all) => _edit(all, item.id, {'isChecked': isChecked}));

  @override
  Future<void> delete(ShoppingItem item) =>
      _change((all) => all.removeWhere((i) => i['id'] == item.id));

  @override
  Future<void> checkout(String purchaseId, List<ShoppingItem> items,
      String account, String category, double amount) async {
    await _ref.read(householdActionsProvider).addMovement(TxItem(
        id: purchaseId,
        description: 'Compras',
        amount: amount,
        type: 2,
        categoryName: category,
        accountName: account,
        memberName: _user.fullName));
    final now = DateTime.now().toUtc().toIso8601String();
    await _change((all) {
      for (final i in items) {
        _edit(all, i.id, {'boughtAt': now});
      }
    });
    await LocalPantryActions(_ref).restock(items.map((i) => i.name));
  }
}
