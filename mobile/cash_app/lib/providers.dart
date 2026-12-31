import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_client.dart';
import 'models.dart';
import 'planning.dart';
import 'storage.dart';

// ============================================================================
// PROVIDERS GLOBALES SINCRONIZADOS CON PERSISTENCIA
// ============================================================================
final authSessionProvider = StateProvider<RegisteredUser?>(
    (ref) => AppConfig.isShared ? ApiSession.load()?.user : null);
final isDarkModeProvider =
    NotifierProvider<DarkModeNotifier, bool>(DarkModeNotifier.new);
final navIndexProvider = StateProvider<int>((ref) => 0);
final copilotSubTabProvider = StateProvider<int>((ref) => 0);

class DarkModeNotifier extends Notifier<bool> {
  static const _key = 'cash_dark';

  @override
  bool build() => globalPrefs.getBool(_key) ?? false;

  void toggle() {
    state = !state;
    globalPrefs.setBool(_key, state);
  }
}

final accountsProvider = StateProvider<List<AccountModel>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return [];
  return CashStorageEngine.getAccounts(user.email);
});

/// Donde hay dinero para gastar, sin los préstamos.
/// Una tarjeta lleva la fecha de su próximo pago, según [cardDueDate].
final moneyAccountsProvider = Provider<List<AccountModel>>((ref) => [
      for (final a in ref.watch(accountsProvider))
        if (a.isCard)
          a.withDueDate(cardDueDate(a, ref.watch(transactionsListProvider),
              ref.watch(todayProvider)))
        else if (!a.isLoan)
          a
    ]);

final loansProvider = Provider<List<AccountModel>>(
    (ref) => ref.watch(accountsProvider).where((a) => a.isLoan).toList());

/// Los préstamos y las tarjetas, que pueden tener una fecha de pago.
final debtsProvider = Provider<List<AccountModel>>((ref) => [
      ...ref.watch(loansProvider),
      ...ref.watch(moneyAccountsProvider).where((a) => a.isCard),
    ]);

final categoriesProvider = StateProvider<List<CategoryModel>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return [];
  return CashStorageEngine.getCategories(user.email);
});

final transactionsListProvider = StateProvider<List<TxItem>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return [];
  return CashStorageEngine.getTransactions(user.email);
});

final installmentsProvider = StateProvider<List<CreditInstallmentModel>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return [];
  return CashStorageEngine.getInstallments(user.email);
});

final savingsGoalsProvider = StateProvider<List<SavingsGoalModel>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return [];
  return CashStorageEngine.getGoals(user.email);
});

final recurringBillsProvider = StateProvider<List<RecurringBillModel>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return [];
  return CashStorageEngine.getBills(user.email);
});

final householdMembersProvider = StateProvider<List<HouseholdMember>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return [];
  return CashStorageEngine.getMembers(user.email);
});

/// El servidor tarda más de lo normal en responder.
final slowServerProvider = StateProvider<bool>((ref) => false);

// Los totales por mes que calculó el servidor. Sin servidor salen de los movimientos.
final serverMonthsProvider = StateProvider<List<MonthSummary>>((ref) {
  ref.watch(authSessionProvider);
  return [];
});

final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// El día de hoy. Cambia solo a medianoche, para que una app abierta no se quede en el mes anterior.
final todayProvider = Provider<DateTime>((ref) {
  final now = ref.watch(clockProvider)();
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(
      midnight.difference(now) + const Duration(seconds: 1), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return DateTime(now.year, now.month, now.day);
});

/// Los últimos meses, del más antiguo al actual, desde el primero con movimientos.
final monthsProvider = Provider<List<MonthSummary>>((ref) {
  final movements = ref.watch(transactionsListProvider);
  final now = ref.watch(todayProvider);
  if (!AppConfig.isShared) return summarizeMonths(movements, now, 12);
  return mergeMonths(ref.watch(serverMonthsProvider), movements, now);
});

// Solo existen en un hogar compartido por el servidor.
final pendingInvitationsProvider =
    StateProvider<List<EmailInvitation>>((ref) {
  ref.watch(authSessionProvider);
  return [];
});

// En un hogar compartido solo invita quien es titular.
final canInviteProvider = StateProvider<bool>((ref) => true);

// REGLA AUTOMÁTICA: 1 persona = Modo Personal (false) | >1 personas = Modo Familiar (true)
final isFamilyModeProvider = Provider<bool>((ref) {
  final members = ref.watch(householdMembersProvider);
  return members.length > 1;
});
