import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chores.dart';
import 'models.dart';
import 'pantry.dart';
import 'shopping.dart';
import 'upkeep.dart';

late SharedPreferences globalPrefs;

// ============================================================================
// MOTOR DE BASE DE DATOS Y PERSISTENCIA POR USUARIO (SHARED PREFERENCES)
// ============================================================================
class CashStorageEngine {
  static const String _usersKey = 'cash_prod_users_v2';
  static const String _lastBioEmailKey = 'cash_prod_last_bio_email_v2';

  static List<RegisteredUser> getRegisteredUsers() {
    final raw = globalPrefs.getString(_usersKey);
    if (raw == null) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list.map((e) => RegisteredUser.fromJson(e as Map<String, dynamic>)).toList();
  }

  static Future<void> saveRegisteredUsers(List<RegisteredUser> users) async {
    await globalPrefs.setString(
        _usersKey, jsonEncode(users.map((e) => e.toJson()).toList()));
  }

  // Versiones anteriores guardaban la contraseña en texto plano.
  static Future<void> migratePlainTextPasswords() async {
    final raw = globalPrefs.getString(_usersKey);
    if (raw == null) return;
    final users = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    if (!users.any((u) => u.containsKey('password'))) return;
    for (final u in users) {
      final plain = u.remove('password');
      if (plain is String) u['passwordHash'] = await PasswordHasher.hash(plain);
    }
    await globalPrefs.setString(_usersKey, jsonEncode(users));
  }

  static String? getLastEmail() => globalPrefs.getString(_lastBioEmailKey);

  static Future<void> setLastEmail(String email) async {
    await globalPrefs.setString(_lastBioEmailKey, email.toLowerCase().trim());
  }

  static String _userKey(String email, String suffix) =>
      'cash_u_${email.toLowerCase().trim()}_$suffix';

  // Prepara el espacio de trabajo de una cuenta nueva: saldos en cero y sin movimientos.
  static Future<void> initializeCleanWorkspaceForNewUser(RegisteredUser user) async {
    final email = user.email;
    if (globalPrefs.getString(_userKey(email, 'accounts')) != null) return;

    final cleanAccounts = [
      AccountModel(id: 'acc_1', name: 'Cuenta Bancaria Principal', type: 'Banco', balance: 0.00),
      AccountModel(id: 'acc_2', name: 'Billetera Digital (Payphone / Deuna)', type: 'Billetera Digital', balance: 0.00),
      AccountModel(id: 'acc_3', name: 'Efectivo Disponible', type: 'Efectivo', balance: 0.00),
    ];

    final defaultCategories = [
      CategoryModel(id: 'cat_1', name: 'Supermercado y Alimentación', type: 2, monthlyBudget: 400.00, bucket503020: 'Necesidades (50%)'),
      CategoryModel(id: 'cat_2', name: 'Servicios Básicos (Luz/Agua/Internet)', type: 2, monthlyBudget: 150.00, bucket503020: 'Necesidades (50%)'),
      CategoryModel(id: 'cat_3', name: 'Educación y Salud', type: 2, monthlyBudget: 200.00, bucket503020: 'Necesidades (50%)'),
      CategoryModel(id: 'cat_4', name: 'Transporte y Combustible', type: 2, monthlyBudget: 120.00, bucket503020: 'Necesidades (50%)'),
      CategoryModel(id: 'cat_5', name: 'Restaurantes, Salidas y Ocio', type: 2, monthlyBudget: 100.00, bucket503020: 'Deseos / Estilo de Vida (30%)'),
      CategoryModel(id: 'cat_6', name: 'Sueldo / Ingreso Principal', type: 1, monthlyBudget: 0.00),
      CategoryModel(id: 'cat_7', name: 'Honorarios / Otros Ingresos', type: 1, monthlyBudget: 0.00),
    ];

    final initialMembers = [
      HouseholdMember(id: user.id, name: user.fullName, email: user.email, isOwner: true),
    ];

    await saveAccounts(email, cleanAccounts);
    await saveCategories(email, defaultCategories);
    await saveTransactions(email, []);
    await saveInstallments(email, []);
    await saveGoals(email, []);
    await saveBills(email, []);
    await saveMembers(email, initialMembers);
  }

  static List<AccountModel> getAccounts(String email) {
    final raw = globalPrefs.getString(_userKey(email, 'accounts'));
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => AccountModel.fromJson(e)).toList();
  }

  static Future<void> saveAccounts(String email, List<AccountModel> list) async =>
      globalPrefs.setString(_userKey(email, 'accounts'), jsonEncode(list.map((e) => e.toJson()).toList()));

  static List<CategoryModel> getCategories(String email) {
    final raw = globalPrefs.getString(_userKey(email, 'categories'));
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => CategoryModel.fromJson(e)).toList();
  }

  static Future<void> saveCategories(String email, List<CategoryModel> list) async =>
      globalPrefs.setString(_userKey(email, 'categories'), jsonEncode(list.map((e) => e.toJson()).toList()));

  static List<TxItem> getTransactions(String email) {
    final raw = globalPrefs.getString(_userKey(email, 'tx'));
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => TxItem.fromJson(e)).toList();
  }

  static Future<void> saveTransactions(String email, List<TxItem> list) async =>
      globalPrefs.setString(_userKey(email, 'tx'), jsonEncode(list.map((e) => e.toJson()).toList()));

  static List<CreditInstallmentModel> getInstallments(String email) {
    final raw = globalPrefs.getString(_userKey(email, 'installments'));
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => CreditInstallmentModel.fromJson(e)).toList();
  }

  static Future<void> saveInstallments(String email, List<CreditInstallmentModel> list) async =>
      globalPrefs.setString(_userKey(email, 'installments'), jsonEncode(list.map((e) => e.toJson()).toList()));

  static List<SavingsGoalModel> getGoals(String email) {
    final raw = globalPrefs.getString(_userKey(email, 'goals'));
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => SavingsGoalModel.fromJson(e)).toList();
  }

  static Future<void> saveGoals(String email, List<SavingsGoalModel> list) async =>
      globalPrefs.setString(_userKey(email, 'goals'), jsonEncode(list.map((e) => e.toJson()).toList()));

  static List<RecurringBillModel> getBills(String email) {
    final raw = globalPrefs.getString(_userKey(email, 'bills'));
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => RecurringBillModel.fromJson(e)).toList();
  }

  static Future<void> saveBills(String email, List<RecurringBillModel> list) async =>
      globalPrefs.setString(_userKey(email, 'bills'), jsonEncode(list.map((e) => e.toJson()).toList()));

  static List<HouseholdMember> getMembers(String email) {
    final raw = globalPrefs.getString(_userKey(email, 'members'));
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => HouseholdMember.fromJson(e)).toList();
  }

  static Future<void> saveMembers(String email, List<HouseholdMember> list) async =>
      globalPrefs.setString(_userKey(email, 'members'), jsonEncode(list.map((e) => e.toJson()).toList()));

  /// Si la persona anotó algo en este dispositivo, más allá de lo que trae una cuenta nueva.
  static bool hasData(String email) =>
      getTransactions(email).isNotEmpty ||
      getBills(email).isNotEmpty ||
      getInstallments(email).isNotEmpty ||
      getGoals(email).isNotEmpty ||
      LocalChores(email).load().isNotEmpty ||
      LocalShopping(email).load().isNotEmpty ||
      LocalPantry(email).list().isNotEmpty ||
      LocalUpkeep(email).list().isNotEmpty ||
      getAccounts(email).any((a) => a.balance != 0);

  static List<RegisteredUser> usersWithData() =>
      getRegisteredUsers().where((u) => hasData(u.email)).toList();

  static Future<void> replaceUser(RegisteredUser user) => saveRegisteredUsers([
        for (final u in getRegisteredUsers()) u.id == user.id ? user : u
      ]);

  /// Borra la cuenta y todo lo que guardó en este dispositivo.
  static Future<void> deleteUser(RegisteredUser user) async {
    final prefix = _userKey(user.email, '');
    for (final key in globalPrefs.getKeys()) {
      if (key.startsWith(prefix)) await globalPrefs.remove(key);
    }
    if (getLastEmail() == user.email.toLowerCase().trim()) {
      await globalPrefs.remove(_lastBioEmailKey);
    }
    await saveRegisteredUsers([
      for (final u in getRegisteredUsers())
        if (u.id != user.id) u
    ]);
  }
}

/// Un código como ABCD-EFGH-JKMN-PQRS para cambiar una contraseña olvidada.
class RecoveryCode {
  // Sin caracteres que se confunden entre sí, porque se copia a mano.
  static const _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  static String create() {
    final random = Random.secure();
    String group() => List.generate(
        4, (_) => _alphabet[random.nextInt(_alphabet.length)]).join();
    return List.generate(4, (_) => group()).join('-');
  }

  static String normalize(String code) =>
      code.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
}

class PasswordHasher {
  static const _iterations = 100000;

  static Future<String> hash(String password) async {
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final key = await _derive(password, salt, _iterations);
    return 'pbkdf2-sha256:$_iterations:${base64Encode(salt)}:${base64Encode(key)}';
  }

  static Future<bool> verify(String password, String stored) async {
    final parts = stored.split(':');
    if (parts.length != 4 || parts.first != 'pbkdf2-sha256') return false;
    final key =
        await _derive(password, base64Decode(parts[2]), int.parse(parts[1]));
    return base64Encode(key) == parts[3];
  }

  static Future<List<int>> _derive(
      String password, List<int> salt, int iterations) async {
    final algorithm = Pbkdf2(
        macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);
    final key =
        await algorithm.deriveKeyFromPassword(password: password, nonce: salt);
    return key.extractBytes();
  }
}
