/// Share poster data calculation service
library;

import '../../data/category_rollup.dart';
import '../../data/repositories/base_repository.dart';
import '../../utils/month_range.dart';
import '../../utils/report_period_elapsed.dart';
import '../ui/avatar_service.dart';
import '../../utils/app_localizations_resolver.dart';
import 'share_poster_types.dart';

/// Poster data calculation service
class SharePosterDataService {
  final BaseRepository repository;

  const SharePosterDataService(this.repository, {this.clock});

  /// Optional deterministic clock for read-only period calculations.
  final DateTime Function()? clock;

  DateTime get _today {
    final now = (clock ?? DateTime.now)();
    // Calendar days avoid DST-dependent 23/25-hour day counts.
    return DateTime(now.year, now.month, now.day);
  }

  /// Calculate annual summary poster data
  Future<YearSummaryPosterData> calculateYearSummary({
    required int ledgerId,
    required int year,
  }) async {
    // Time range: Year = 12 custom periods (design D4), [start, end) half-open
    final ledger = await repository.getLedgerById(ledgerId);
    final sd = (ledger?.monthStartDay ?? 1).clamp(1, 28);
    final yr = yearRangeFor(year, sd);
    final startDate = yr.start;
    final endDate = yr.end;

    // 1. Get all transaction records for the specified year (used to calculate days and count)
    final yearTransactions = await repository.getTransactionsByLedger(ledgerId);

    // Filter transactions for the current year (period basis)
    final yearTxs = yearTransactions.where((tx) {
      return !tx.happenedAt.isBefore(startDate) && tx.happenedAt.isBefore(endDate);
    }).toList();

    // Calculate recording days (deduplicated by date)
    final recordDays = yearTxs.map((tx) {
      final date = tx.happenedAt;
      return DateTime(date.year, date.month, date.day);
    }).toSet().length;

    final recordCount = yearTxs.length;

    // 2. Calculate total income and total expense
    double totalIncome = 0.0;
    double totalExpense = 0.0;
    final Map<int, double> monthlyExpenses = {};

    // Iterate through 12 months
    for (int month = 1; month <= 12; month++) {
      final monthStart = DateTime(year, month, 1);

      final (income, expense) = await repository.monthlyTotals(
        ledgerId: ledgerId,
        month: monthStart,
      );

      totalIncome += income;
      totalExpense += expense;
      monthlyExpenses[month] = expense;
    }

    // 3. Find the month with highest expenses
    int? maxExpenseMonth;
    double? maxExpenseAmount;
    if (monthlyExpenses.isNotEmpty) {
      final maxEntry = monthlyExpenses.entries.reduce(
        (a, b) => a.value > b.value ? a : b,
      );
      maxExpenseMonth = maxEntry.key;
      maxExpenseAmount = maxEntry.value;
    }

    // 4. Calculate top categories
    final expenseCategories = await repository.totalsByTopCategory(
      ledgerId: ledgerId,
      type: 'expense',
      start: startDate,
      end: endDate,
    );

    final incomeCategories = await repository.totalsByTopCategory(
      ledgerId: ledgerId,
      type: 'income',
      start: startDate,
      end: endDate,
    );

    // Convert to CategoryTotal and calculate percentage
    final topExpenseCategories = _convertToCategoryTotals(
      expenseCategories.take(3).toList(),
      totalExpense,
    );

    final topIncomeCategories = _convertToCategoryTotals(
      incomeCategories.take(3).toList(),
      totalIncome,
    );

    // 5. Calculate average monthly income and expense
    final elapsedMonths = elapsedReportYearMonths(year,
        monthStartDay: sd, now: _today);
    final avgMonthlyExpense =
        elapsedMonths > 0 ? totalExpense / elapsedMonths : 0.0;
    final avgMonthlyIncome =
        elapsedMonths > 0 ? totalIncome / elapsedMonths : 0.0;

    // 6. Calculate balance
    final balance = totalIncome - totalExpense;

    return YearSummaryPosterData(
      year: year,
      recordDays: recordDays,
      recordCount: recordCount,
      totalIncome: totalIncome,
      totalExpense: totalExpense,
      topExpenseCategories: topExpenseCategories,
      topIncomeCategories: topIncomeCategories,
      avgMonthlyExpense: avgMonthlyExpense,
      avgMonthlyIncome: avgMonthlyIncome,
      maxExpenseMonth: maxExpenseMonth,
      maxExpenseAmount: maxExpenseAmount,
      balance: balance,
    );
  }

  /// Calculate monthly summary poster data
  Future<MonthSummaryPosterData> calculateMonthSummary({
    required int ledgerId,
    required int year,
    required int month,
  }) async {
    // Time range: Accounting period based on ledger start day [current month sd day, next month sd day).
    // startDate year/month matches the label, directly usable as monthlyTotals label parameter.
    final ledger = await repository.getLedgerById(ledgerId);
    final sd = (ledger?.monthStartDay ?? 1).clamp(1, 28);
    final range = periodForLabel(year, month, sd);
    final startDate = range.start;
    final endDate = range.end;

    // Previous month label (used for month-over-month calculation, monthlyTotals label semantics)
    final prevMonthStart = DateTime(year, month - 1, 1);

    // 1. Calculate current month income and expense
    final (totalIncome, totalExpense) = await repository.monthlyTotals(
      ledgerId: ledgerId,
      month: startDate,
    );

    // 2. Calculate previous month expense (for month-over-month comparison)
    double? expenseChangeRate;
    try {
      final (_, prevExpense) = await repository.monthlyTotals(
        ledgerId: ledgerId,
        month: prevMonthStart,
      );

      if (prevExpense > 0) {
        expenseChangeRate = (totalExpense - prevExpense) / prevExpense;
      }
    } catch (e) {
      // If fetching previous month data fails, ignore month-over-month comparison
      expenseChangeRate = null;
    }

    // 3. Get transaction count for the current month
    final monthTransactions = await repository.getTransactionsByLedgerInRange(
      ledgerId: ledgerId,
      start: startDate,
      end: endDate,
    );
    final recordCount = monthTransactions.length;

    // 4. Calculate top categories
    final expenseCategories = await repository.totalsByTopCategory(
      ledgerId: ledgerId,
      type: 'expense',
      start: startDate,
      end: endDate,
    );

    final incomeCategories = await repository.totalsByTopCategory(
      ledgerId: ledgerId,
      type: 'income',
      start: startDate,
      end: endDate,
    );

    // Convert to CategoryTotal and calculate percentage
    final topExpenseCategories = _convertToCategoryTotals(
      expenseCategories.take(3).toList(),
      totalExpense,
    );

    final topIncomeCategories = _convertToCategoryTotals(
      incomeCategories.take(3).toList(),
      totalIncome,
    );

    // 5. Calculate average daily expense
    final elapsedDays = elapsedReportDays(range, now: _today);
    final avgDailyExpense = elapsedDays > 0 ? totalExpense / elapsedDays : 0.0;

    // 6. Calculate balance
    final balance = totalIncome - totalExpense;

    return MonthSummaryPosterData(
      year: year,
      month: month,
      recordCount: recordCount,
      totalIncome: totalIncome,
      totalExpense: totalExpense,
      topExpenseCategories: topExpenseCategories,
      topIncomeCategories: topIncomeCategories,
      avgDailyExpense: avgDailyExpense,
      balance: balance,
      expenseChangeRate: expenseChangeRate,
    );
  }

  /// Calculate custom time range summary poster data ([start], [endInclusive] are both local dates, inclusive)
  Future<MonthSummaryPosterData> calculateCustomRangeSummary({
    required int ledgerId,
    required DateTime start,
    required DateTime endInclusive,
    required String title,
  }) async {
    final now = _today;
    final today = DateTime(now.year, now.month, now.day);
    final s = DateTime(start.year, start.month, start.day);
    final rawEnd =
        DateTime(endInclusive.year, endInclusive.month, endInclusive.day);
    final effEnd = rawEnd.isAfter(today) ? today : rawEnd;
    final clampedStart = s.isAfter(effEnd) ? effEnd : s;
    final endExclusive = effEnd.add(const Duration(days: 1));

    final (totalIncome, totalExpense) = await repository.totalsInRange(
      ledgerId: ledgerId,
      start: clampedStart,
      end: endExclusive,
    );

    final transactions = await repository.getTransactionsByLedgerInRange(
      ledgerId: ledgerId,
      start: clampedStart,
      end: endExclusive,
    );
    final recordCount = transactions.length;

    final expenseCategories = await repository.totalsByTopCategory(
      ledgerId: ledgerId,
      type: 'expense',
      start: clampedStart,
      end: endExclusive,
    );
    final incomeCategories = await repository.totalsByTopCategory(
      ledgerId: ledgerId,
      type: 'income',
      start: clampedStart,
      end: endExclusive,
    );

    final topExpenseCategories = _convertToCategoryTotals(
      expenseCategories.take(3).toList(),
      totalExpense,
    );
    final topIncomeCategories = _convertToCategoryTotals(
      incomeCategories.take(3).toList(),
      totalIncome,
    );

    final elapsedDays = effEnd.difference(clampedStart).inDays + 1;
    final avgDailyExpense = elapsedDays > 0 ? totalExpense / elapsedDays : 0.0;
    final balance = totalIncome - totalExpense;

    return MonthSummaryPosterData(
      year: clampedStart.year,
      month: clampedStart.month,
      recordCount: recordCount,
      totalIncome: totalIncome,
      totalExpense: totalExpense,
      topExpenseCategories: topExpenseCategories,
      topIncomeCategories: topIncomeCategories,
      avgDailyExpense: avgDailyExpense,
      balance: balance,
      customTitle: title,
    );
  }

  /// Calculate ledger summary poster data
  Future<LedgerSummaryPosterData> calculateLedgerSummary({
    required int ledgerId,
  }) async {
    // Get ledger statistics (including balance and transaction count)
    final ledgerStats = await repository.getLedgerStats(ledgerId: ledgerId);
    final recordCount = ledgerStats.transactionCount;

    // Get ledger name
    final ledger = await repository.getLedgerById(ledgerId);
    final ledgerName = ledger?.name ?? resolveAppLocalizations(null).sharePosterDefaultLedgerName;

    // Use year series to calculate income and expense for all years
    final yearSeries = await repository.totalsByYearSeries(
      ledgerId: ledgerId,
      type: 'expense',
    );

    // Calculate income and expense for all years
    double totalIncome = 0.0;
    double totalExpense = 0.0;

    // Get all involved years
    final Set<int> years = {};
    if (yearSeries.isNotEmpty) {
      for (final entry in yearSeries) {
        years.add(entry.year);
      }
    }

    // Calculate income and expense for each year
    for (final year in years) {
      for (int month = 1; month <= 12; month++) {
        final monthStart = DateTime(year, month, 1);
        final (income, expense) = await repository.monthlyTotals(
          ledgerId: ledgerId,
          month: monthStart,
        );
        totalIncome += income;
        totalExpense += expense;
      }
    }

    // If there is no year data, it means there are no transaction records
    if (years.isEmpty) {
      totalIncome = 0.0;
      totalExpense = 0.0;
    }

    // Calculate recording days and date range
    int recordDays = 0;
    DateTime? firstRecordDate;
    DateTime? lastRecordDate;

    final countsResult = await repository.getCountsForLedger(ledgerId: ledgerId);
    recordDays = countsResult.dayCount;

    // Get timestamp of the first and last transaction
    if (recordCount > 0) {
      final firstTx = await repository.getFirstTransactionByLedger(ledgerId);
      final lastTx = await repository.getLastTransactionByLedger(ledgerId);

      if (firstTx != null) {
        firstRecordDate = firstTx.happenedAt;
      }
      if (lastTx != null) {
        lastRecordDate = lastTx.happenedAt;
      }
    }

    // Calculate top categories (using all time ranges)
    final startDate = DateTime(1970, 1, 1);
    final endDate = DateTime.now().add(const Duration(days: 1));

    final expenseCategories = await repository.totalsByTopCategory(
      ledgerId: ledgerId,
      type: 'expense',
      start: startDate,
      end: endDate,
    );

    final incomeCategories = await repository.totalsByTopCategory(
      ledgerId: ledgerId,
      type: 'income',
      start: startDate,
      end: endDate,
    );

    // Convert to CategoryTotal and calculate percentage
    final topExpenseCategories = _convertToCategoryTotals(
      expenseCategories.take(3).toList(),
      totalExpense,
    );

    final topIncomeCategories = _convertToCategoryTotals(
      incomeCategories.take(3).toList(),
      totalIncome,
    );

    // Calculate balance
    final balance = totalIncome - totalExpense;

    return LedgerSummaryPosterData(
      ledgerName: ledgerName,
      recordDays: recordDays,
      recordCount: recordCount,
      totalIncome: totalIncome,
      totalExpense: totalExpense,
      topExpenseCategories: topExpenseCategories,
      topIncomeCategories: topIncomeCategories,
      firstRecordDate: firstRecordDate,
      lastRecordDate: lastRecordDate,
      balance: balance,
    );
  }

  /// Calculate user profile poster data
  Future<UserProfilePosterData> calculateUserProfile({
    required int ledgerId,
  }) async {
    // Get user avatar path
    final avatarPath = await AvatarService.getAvatarPath();

    // Get current ledger information
    final ledger = await repository.getLedgerById(ledgerId);
    final ledgerName = ledger?.name ?? resolveAppLocalizations(null).sharePosterDefaultLedgerName;

    // Get all ledgers count
    final allLedgers = await repository.getAllLedgers();
    final ledgerCount = allLedgers.length;

    // Get statistics for the current ledger
    final countsResult = await repository.getCountsForLedger(ledgerId: ledgerId);
    final recordDays = countsResult.dayCount;

    // Get total transaction count for the current ledger
    final ledgerStats = await repository.getLedgerStats(ledgerId: ledgerId);
    final recordCount = ledgerStats.transactionCount;

    // Get timestamp of the first transaction
    DateTime? firstRecordDate;
    if (recordCount > 0) {
      final firstTx = await repository.getFirstTransactionByLedger(ledgerId);
      if (firstTx != null) {
        firstRecordDate = firstTx.happenedAt;
      }
    }

    return UserProfilePosterData(
      avatarPath: avatarPath,
      recordDays: recordDays,
      recordCount: recordCount,
      ledgerCount: ledgerCount,
      ledgerName: ledgerName,
      firstRecordDate: firstRecordDate,
    );
  }

  /// Convert repository data to a list of CategoryTotal
  List<CategoryTotal> _convertToCategoryTotals(
    List<({int? id, String name, String? icon, double total})> categories,
    double totalAmount,
  ) {
    if (categories.isEmpty || totalAmount <= 0) {
      return [];
    }

    return categories.map((cat) {
      final percentage = cat.total / totalAmount;
      return CategoryTotal(
        id: cat.id,
        name: cat.name,
        icon: cat.icon,
        total: cat.total,
        percentage: percentage,
      );
    }).toList();
  }
}
