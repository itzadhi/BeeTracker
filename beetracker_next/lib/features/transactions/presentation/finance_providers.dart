import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_controller.dart';
import '../data/finance_repository.dart';
import '../domain/models.dart';

final financeRepositoryProvider = Provider<FinanceRepository>(
  (ref) => FinanceRepository(ref.watch(userDatabaseManagerProvider)),
);

/// Active ledger filter (`null` means All Ledgers / All Account).
final selectedLedgerIdProvider =
    NotifierProvider<SelectedLedgerController, String?>(
      SelectedLedgerController.new,
    );

final class SelectedLedgerController extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(authControllerProvider.select((s) => s.userId));
    return null;
  }

  void select(String? ledgerId) => state = ledgerId;
}

final ledgersProvider = FutureProvider<List<LedgerModel>>((ref) async {
  final userId = ref.watch(authControllerProvider.select((s) => s.userId));
  if (userId == null) return const [];
  return ref.watch(financeRepositoryProvider).fetchLedgers(userId);
});

final categoriesProvider = FutureProvider<List<CategoryModel>>((ref) async {
  final userId = ref.watch(authControllerProvider.select((s) => s.userId));
  if (userId == null) return const [];
  return ref.watch(financeRepositoryProvider).fetchCategories(userId);
});

final homeSummaryProvider = FutureProvider<HomeSummary>((ref) async {
  final auth = ref.watch(authControllerProvider);
  final userId = auth.userId;
  if (userId == null || !auth.isAuthenticated) {
    return const HomeSummary.empty();
  }
  final ledgerId = ref.watch(selectedLedgerIdProvider);
  return ref
      .watch(financeRepositoryProvider)
      .fetchHomeSummary(userId: userId, ledgerId: ledgerId);
});

final budgetsProvider = FutureProvider<List<BudgetModel>>((ref) async {
  final userId = ref.watch(authControllerProvider.select((s) => s.userId));
  if (userId == null) return const [];
  final ledgers = await ref.watch(ledgersProvider.future);
  if (ledgers.isEmpty) return const [];
  final activeId = ref.watch(selectedLedgerIdProvider) ?? ledgers.first.id;
  return ref.watch(financeRepositoryProvider).fetchBudgets(userId, activeId);
});

final recurringProvider = FutureProvider<List<RecurringModel>>((ref) async {
  final userId = ref.watch(authControllerProvider.select((s) => s.userId));
  if (userId == null) return const [];
  final ledgers = await ref.watch(ledgersProvider.future);
  if (ledgers.isEmpty) return const [];
  final activeId = ref.watch(selectedLedgerIdProvider) ?? ledgers.first.id;
  return ref.watch(financeRepositoryProvider).fetchRecurring(userId, activeId);
});
