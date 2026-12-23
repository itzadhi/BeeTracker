import '../db.dart' show Category;

/// Statistics Repository interface
/// Defines all data operations related to statistics
abstract class StatisticsRepository {
  /// Statistics by category (specified time range and type)
  Future<List<({int? id, String name, String? icon, double total})>> totalsByCategory({
    required int ledgerId,
    required String type,
    required DateTime start,
    required DateTime end,
  });

  /// Statistics by category (supports subcategory expansion)
  Future<List<({int? id, String name, String? icon, int? parentId, int level, double total})>>
      totalsByCategoryWithHierarchy({
    required int ledgerId,
    required String type,
    required DateTime start,
    required DateTime end,
  });

  /// Statistics by day (specified time range and type)
  Future<List<({DateTime day, double total})>> totalsByDay({
    required int ledgerId,
    required String type,
    required DateTime start,
    required DateTime end,
  });

  /// Statistics by month (specified year and type)
  ///
  /// [month] is the cycle label, conventionally DateTime(year, month, 1); actual range determined by ledger
  /// monthStartDay: [y-m-startDay, y-(m+1)-startDay).
  /// The 12 returned buckets are cycle label months, range defined by ledger start day
  /// [current year January cycle start, next year January cycle start).
  Future<List<({DateTime month, double total})>> totalsByMonth({
    required int ledgerId,
    required String type,
    required int year,
  });

  /// Statistics by year (all years, specified type)
  Future<List<({int year, double total})>> totalsByYearSeries({
    required int ledgerId,
    required String type,
  });

  /// Statistics by calendar month (specified arbitrary half-open time range [start, end) and type)
  Future<List<({DateTime month, double total})>> totalsByMonthInRange({
    required int ledgerId,
    required String type,
    required DateTime start,
    required DateTime end,
  });

  /// Statistics by calendar year (specified arbitrary half-open time range [start, end) and type)
  Future<List<({int year, double total})>> totalsByYearInRange({
    required int ledgerId,
    required String type,
    required DateTime start,
    required DateTime end,
  });

  /// Get total income and expense for the specified time range
  Future<(double income, double expense)> totalsInRange({
    required int ledgerId,
    required DateTime start,
    required DateTime end,
  });

  /// Get total income and expense for the specified month
  ///
  /// [month] is the cycle label, conventionally DateTime(year, month, 1); actual range determined by ledger
  /// monthStartDay: [y-m-startDay, y-(m+1)-startDay).
  Future<(double income, double expense)> monthlyTotals({
    required int ledgerId,
    required DateTime month,
  });

  /// Get total income and expense for the specified year
  Future<(double income, double expense)> yearlyTotals({
    required int ledgerId,
    required int year,
  });

  /// §7 Shared Ledger: returns SharedLedgerCategories rows converted to synthetic
  /// db.Category index (key = syntheticIdForSyncId(syncId)). Statistics page uses
  /// this map to assign icons / custom icon paths to the negative ids returned by totalsByCategory.
  /// Returns an empty map for single-user ledgers.
  Future<Map<int, Category>> getSharedSyntheticCategoriesForLedger(
      int ledgerId);
}
