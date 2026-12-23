import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'database_providers.dart';
import 'ui_state_providers.dart';
import 'currency_providers.dart';
import '../services/system/logger_service.dart';

// Statistics: number of ledgers
final ledgerCountProvider = FutureProvider.autoDispose<int>((ref) async {
  final repo = ref.watch(repositoryProvider);
  // Depend on global statistics refresh tick to ensure recalculation after manual refresh or restoration
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return repo.ledgerCount();
});

// Statistics: bookkeeping days and total transaction count for a ledger
final countsForLedgerProvider = FutureProvider.family
    .autoDispose<({int dayCount, int txCount}), int>((ref, ledgerId) async {
  final repo = ref.watch(repositoryProvider);
  // Depend on tick to trigger refresh
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return repo.getCountsForLedger(ledgerId: ledgerId);
});

// Statistics refresh tick (global): +1 each time triggers statistics-related Providers to refetch
final statsRefreshProvider = StateProvider<int>((ref) => 0);

// Statistics: app-wide bookkeeping days and total transaction count (cross-ledger aggregation)
final lastCountsAllProvider =
    StateProvider<({int dayCount, int txCount})?>((ref) => null);

final countsAllProvider =
    FutureProvider.autoDispose<({int dayCount, int txCount})>((ref) async {
  final repo = ref.watch(repositoryProvider);
  // Depend on tick to trigger manual refresh
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  final res = await repo.getCountsAll();
  // Write the most recent successful value for UI to display old value during refresh
  ref.read(lastCountsAllProvider.notifier).state = res;
  return res;
});

// Statistics: current ledger total balance
final currentBalanceProvider =
    FutureProvider.family.autoDispose<double, int>((ref, ledgerId) async {
  final repo = ref.watch(repositoryProvider);
  // Depend on tick to trigger refresh
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());

  // Get account feature enabled status
  final accountFeatureEnabled = await ref.watch(accountFeatureEnabledProvider.future);

  final stats = await repo.getLedgerStats(
    ledgerId: ledgerId,
    accountFeatureEnabled: accountFeatureEnabled,
  );
  return stats.balance;
});

// Statistics: recent monthly summary values (to prevent loading flicker)
final lastMonthlyTotalsProvider = StateProvider.family<(double income, double expense)?, ({int ledgerId, DateTime month})>((ref, params) => null);

// Statistics: monthly summary (income, expense)
final monthlyTotalsProvider = FutureProvider.family
    .autoDispose<(double income, double expense), ({int ledgerId, DateTime month})>(
        (ref, params) async {
  final repo = ref.watch(repositoryProvider);
  // Depend on tick to trigger refresh
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  final res = await repo.monthlyTotals(ledgerId: params.ledgerId, month: params.month);
  // Write the most recent successful value for UI to display old value during refresh
  ref.read(lastMonthlyTotalsProvider(params).notifier).state = res;
  return res;
});

// Statistics: single account statistics (balance, expense, income)
final accountStatsProvider = FutureProvider.family
    .autoDispose<({double balance, double expense, double income}), int>(
        (ref, accountId) async {
  final repo = ref.watch(repositoryProvider);
  // Depend on tick to trigger refresh
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return repo.getAccountStats(accountId);
});

// Statistics: all account statistics (balance, expense, income for each account)
// v1.15.0: No longer limit ledgers, get all accounts
final allAccountStatsProvider = FutureProvider.autoDispose<Map<int, ({double balance, double expense, double income})>>(
        (ref) async {
  final repo = ref.watch(repositoryProvider);
  logger.info('AllAccountStats', 'Repository type used: ${repo.runtimeType}');
  // Depend on tick to trigger refresh
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  final stats = await repo.getAllAccountStats();
  logger.info('AllAccountStats', 'Retrieved statistics for ${stats.length} accounts');
  return stats;
});

// Statistics: all accounts summary statistics (total balance, total expense, total income)
// v1.15.0: No longer limit ledgers, get all accounts
final allAccountsTotalStatsProvider = FutureProvider.autoDispose<({double totalBalance, double totalExpense, double totalIncome})>(
        (ref) async {
  final repo = ref.watch(repositoryProvider);
  logger.info('AllAccountsTotalStats', 'Repository type used: ${repo.runtimeType}');
  // Depend on tick to trigger refresh
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  final stats = await repo.getAllAccountsTotalStats();
  logger.info('AllAccountsTotalStats', 'Total balance: ${stats.totalBalance}, total expense: ${stats.totalExpense}, total income: ${stats.totalIncome}');
  return stats;
});

// Statistics: net worth breakdown (total assets, total liabilities, net worth)
final netWorthBreakdownProvider = FutureProvider.autoDispose<({double totalAssets, double totalLiabilities, double netWorth})>(
        (ref) async {
  final repo = ref.watch(repositoryProvider);
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return repo.getNetWorthBreakdown();
});

// Statistics: net worth breakdown grouped by currency
final netWorthBreakdownByCurrencyProvider = FutureProvider.autoDispose<
    Map<String, ({double totalAssets, double totalLiabilities, double netWorth})>>(
  (ref) async {
    final repo = ref.watch(repositoryProvider);
    ref.watch(statsRefreshProvider);
    final link = ref.keepAlive();
    ref.onDispose(() => link.close());
    return repo.getNetWorthBreakdownByCurrency();
  },
);

// Statistics: net worth daily trend
final netWorthTrendProvider = FutureProvider.family
    .autoDispose<List<({DateTime date, double balance})>, ({DateTime startDate, DateTime endDate})>(
        (ref, params) async {
  final repo = ref.watch(repositoryProvider);
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return repo.getNetWorthDailyBalances(startDate: params.startDate, endDate: params.endDate);
});

/// Net worth trend series (assets/liabilities/net worth daily), parameterized range.
final netWorthTrendSeriesProvider = FutureProvider.family.autoDispose<
    List<({DateTime date, double assets, double liabilities, double net})>,
    ({DateTime startDate, DateTime endDate})>((ref, params) async {
  final repo = ref.watch(repositoryProvider);
  ref.watch(statsRefreshProvider);
  // Converted to base currency, same basis as net worth card (convertedNetWorthProvider): each currency → base exchange rate,
  // base itself is 1.0; currencies lacking exchange rates are removed entirely within the repo. Thus trend endpoint = current net worth.
  final base = ref.watch(baseCurrencyProvider).toUpperCase();
  final rates = await ref.watch(effectiveRatesProvider.future);
  final ratesToBase = <String, double>{base: 1.0};
  for (final e in rates.entries) {
    final r = double.tryParse(e.value.rate);
    if (r != null && r > 0) ratesToBase[e.key.toUpperCase()] = r;
  }
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return repo.getNetWorthTrendSeries(
      startDate: params.startDate, endDate: params.endDate, ratesToBase: ratesToBase);
});

/// Occurrence time of the global earliest transaction (starting point of net worth trend "all" range). Returns null if no transactions.
final earliestTransactionDateProvider =
    FutureProvider.autoDispose<DateTime?>((ref) async {
  final repo = ref.watch(repositoryProvider);
  ref.watch(statsRefreshProvider);
  return repo.getEarliestTransactionDate();
});

// Statistics: asset composition (grouped by account type)
final assetCompositionProvider = FutureProvider.autoDispose<List<({String type, double totalBalance})>>(
        (ref) async {
  final repo = ref.watch(repositoryProvider);
  ref.watch(statsRefreshProvider);
  final link = ref.keepAlive();
  ref.onDispose(() => link.close());
  return repo.getAssetCompositionByType();
});