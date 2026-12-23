/// Share poster types and data models
library;

/// Poster type enumeration
enum PosterType {
  /// Annual bill summary
  yearSummary,

  /// Monthly bill summary
  monthSummary,

  /// Ledger summary
  ledgerSummary,

  /// App promo poster
  appPromo,

  /// User profile poster
  userProfile,
}

/// Poster type extension - used for UI display
extension PosterTypeExtension on PosterType {
  String get displayName {
    switch (this) {
      case PosterType.yearSummary:
        return 'Annual Summary';
      case PosterType.monthSummary:
        return 'Monthly Summary';
      case PosterType.ledgerSummary:
        return 'Ledger Summary';
      case PosterType.appPromo:
        return 'Share App';
      case PosterType.userProfile:
        return 'My Profile';
    }
  }

  String get description {
    switch (this) {
      case PosterType.yearSummary:
        return 'Share your annual bookkeeping achievements';
      case PosterType.monthSummary:
        return 'Share your monthly financial report';
      case PosterType.ledgerSummary:
        return 'Share your ledger statistics';
      case PosterType.appPromo:
        return 'Recommend Beecount to friends';
      case PosterType.userProfile:
        return 'Share your bookkeeping profile';
    }
  }
}

/// Annual summary poster data
class YearSummaryPosterData {
  /// Year
  final int year;

  /// Record days
  final int recordDays;

  /// Record count
  final int recordCount;

  /// Total income
  final double totalIncome;

  /// Total expense
  final double totalExpense;

  /// TOP 3 expense categories
  final List<CategoryTotal> topExpenseCategories;

  /// TOP 3 income categories
  final List<CategoryTotal> topIncomeCategories;

  /// Average monthly expense
  final double avgMonthlyExpense;

  /// Average monthly income
  final double avgMonthlyIncome;

  /// Highest expense month (1-12)
  final int? maxExpenseMonth;

  /// Highest expense amount
  final double? maxExpenseAmount;

  /// Balance
  final double balance;

  const YearSummaryPosterData({
    required this.year,
    required this.recordDays,
    required this.recordCount,
    required this.totalIncome,
    required this.totalExpense,
    required this.topExpenseCategories,
    required this.topIncomeCategories,
    required this.avgMonthlyExpense,
    required this.avgMonthlyIncome,
    this.maxExpenseMonth,
    this.maxExpenseAmount,
    required this.balance,
  });
}

/// Monthly summary poster data
class MonthSummaryPosterData {
  /// Year
  final int year;

  /// Month (1-12)
  final int month;

  /// Record count
  final int recordCount;

  /// Total income
  final double totalIncome;

  /// Total expense
  final double totalExpense;

  /// TOP 3 expense categories
  final List<CategoryTotal> topExpenseCategories;

  /// TOP 3 income categories
  final List<CategoryTotal> topIncomeCategories;

  /// Average daily expense
  final double avgDailyExpense;

  /// Balance
  final double balance;

  /// Expense change rate compared to last month (-1.0 to 1.0, e.g. 0.1 means 10% increase)
  final double? expenseChangeRate;

  /// Custom time range title (displayed in custom range mode when non-empty)
  final String? customTitle;

  const MonthSummaryPosterData({
    required this.year,
    required this.month,
    required this.recordCount,
    required this.totalIncome,
    required this.totalExpense,
    required this.topExpenseCategories,
    required this.topIncomeCategories,
    required this.avgDailyExpense,
    required this.balance,
    this.expenseChangeRate,
    this.customTitle,
  });
}

/// Ledger summary poster data
class LedgerSummaryPosterData {
  /// Ledger name
  final String ledgerName;

  /// Record days
  final int recordDays;

  /// Record count
  final int recordCount;

  /// Total income
  final double totalIncome;

  /// Total expense
  final double totalExpense;

  /// TOP 3 expense categories
  final List<CategoryTotal> topExpenseCategories;

  /// TOP 3 income categories
  final List<CategoryTotal> topIncomeCategories;

  /// Earliest record date
  final DateTime? firstRecordDate;

  /// Latest record date
  final DateTime? lastRecordDate;

  /// Balance
  final double balance;

  const LedgerSummaryPosterData({
    required this.ledgerName,
    required this.recordDays,
    required this.recordCount,
    required this.totalIncome,
    required this.totalExpense,
    required this.topExpenseCategories,
    required this.topIncomeCategories,
    this.firstRecordDate,
    this.lastRecordDate,
    required this.balance,
  });
}

/// Category summary data
class CategoryTotal {
  /// Category ID (may be null, indicating uncategorized)
  final int? id;

  /// Category name
  final String name;

  /// Category icon
  final String? icon;

  /// Total amount
  final double total;

  /// Percentage (0.0 to 1.0)
  final double percentage;

  const CategoryTotal({
    this.id,
    required this.name,
    this.icon,
    required this.total,
    required this.percentage,
  });
}

/// User profile poster data
class UserProfilePosterData {
  /// User avatar path (can be null, indicating default avatar)
  final String? avatarPath;

  /// Record days
  final int recordDays;

  /// Record count
  final int recordCount;

  /// Ledger count
  final int ledgerCount;

  /// Current ledger name
  final String ledgerName;

  /// Start bookkeeping date
  final DateTime? firstRecordDate;

  const UserProfilePosterData({
    this.avatarPath,
    required this.recordDays,
    required this.recordCount,
    required this.ledgerCount,
    required this.ledgerName,
    this.firstRecordDate,
  });
}
