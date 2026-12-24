import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_client.dart';
import 'models.dart';
import 'storage.dart';

// ============================================================================
// PROVIDERS GLOBALES SINCRONIZADOS CON PERSISTENCIA
// ============================================================================
final authSessionProvider = StateProvider<RegisteredUser?>(
    (ref) => AppConfig.isShared ? ApiSession.load()?.user : null);
final isDarkModeProvider = StateProvider<bool>((ref) => false);
final navIndexProvider = StateProvider<int>((ref) => 0);
final copilotSubTabProvider = StateProvider<int>((ref) => 0);
final selectedMemberFilterProvider = StateProvider<String?>((ref) => null);
final searchQueryProvider = StateProvider<String>((ref) => '');

final accountsProvider = StateProvider<List<AccountModel>>((ref) {
  final user = ref.watch(authSessionProvider);
  if (user == null || AppConfig.isShared) return [];
  return CashStorageEngine.getAccounts(user.email);
});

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

// Solo existen en un hogar compartido por el servidor.
final pendingInvitationsProvider =
    StateProvider<List<EmailInvitation>>((ref) {
  ref.watch(authSessionProvider);
  return [];
});

// En un hogar compartido solo invita quien lo creó.
final canInviteProvider = StateProvider<bool>((ref) => true);

// REGLA AUTOMÁTICA: 1 persona = Modo Personal (false) | >1 personas = Modo Familiar (true)
final isFamilyModeProvider = Provider<bool>((ref) {
  final members = ref.watch(householdMembersProvider);
  return members.length > 1;
});
