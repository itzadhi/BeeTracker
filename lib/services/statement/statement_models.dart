/// Pure data models for the Statement of Accounts PDF generator.
/// All monetary values are stored strictly in integer minor units (e.g. paise)
/// so running balances and totals never suffer floating-point drift.
enum StatementPeriodPreset {
  thisMonth,
  lastMonth,
  last3Months,
  thisFinancialYear,
  lastFinancialYear,
  custom,
}

enum StatementRowKind {
  income,
  expense,
  transferIn,
  transferOut,
  adjustment,
}

/// Raw transaction input passed into [StatementBuilder].
class StatementTxInput {
  const StatementTxInput({
    required this.id,
    required this.accountId,
    required this.accountName,
    required this.kind,
    required this.amountMinor,
    required this.occurredAtUtc,
    required this.createdAtUtc,
    required this.categoryName,
    this.note,
    this.paymentMethod,
    this.tags = const [],
  });

  final int id;
  final int accountId;
  final String accountName;
  final StatementRowKind kind;

  /// Always non-negative minor units (e.g. ₹10.50 -> 1050).
  final int amountMinor;
  final DateTime occurredAtUtc;
  final DateTime createdAtUtc;
  final String categoryName;
  final String? note;
  final String? paymentMethod;
  final List<String> tags;

  /// Signed contribution to an account balance.
  int get signedMinor => switch (kind) {
        StatementRowKind.income ||
        StatementRowKind.transferIn ||
        StatementRowKind.adjustment =>
          amountMinor,
        StatementRowKind.expense || StatementRowKind.transferOut => -amountMinor,
      };
}

class StatementRow {
  const StatementRow({
    required this.txId,
    required this.dateIst,
    required this.kind,
    required this.details,
    required this.moneyInMinor,
    required this.moneyOutMinor,
    required this.runningBalanceMinor,
    required this.accountName,
  });

  final int txId;
  final DateTime dateIst;
  final StatementRowKind kind;
  final String details;
  final int moneyInMinor;
  final int moneyOutMinor;
  final int runningBalanceMinor;
  final String accountName;

  String get typeLabel => switch (kind) {
        StatementRowKind.income => 'Income',
        StatementRowKind.expense => 'Expense',
        StatementRowKind.transferIn => 'Transfer In',
        StatementRowKind.transferOut => 'Transfer Out',
        StatementRowKind.adjustment => 'Adjustment',
      };
}

class StatementAccountSection {
  const StatementAccountSection({
    required this.accountId,
    required this.accountName,
    required this.openingBalanceMinor,
    required this.incomeMinor,
    required this.transferInMinor,
    required this.expenseMinor,
    required this.transferOutMinor,
    required this.closingBalanceMinor,
    required this.rows,
  });

  final int accountId;
  final String accountName;
  final int openingBalanceMinor;
  final int incomeMinor;
  final int transferInMinor;
  final int expenseMinor;
  final int transferOutMinor;
  final int closingBalanceMinor;
  final List<StatementRow> rows;

  int get totalMoneyInMinor => incomeMinor + transferInMinor;
  int get totalMoneyOutMinor => expenseMinor + transferOutMinor;
  bool get hasTransfers => transferInMinor > 0 || transferOutMinor > 0;
}

class StatementDocumentData {
  const StatementDocumentData({
    required this.statementId,
    required this.userId,
    required this.holderName,
    required this.holderEmail,
    required this.periodStartIst,
    required this.periodEndIst,
    required this.generatedAtIst,
    required this.isAllAccounts,
    required this.currencyCode,
    required this.sections,
    required this.openingBalanceMinor,
    required this.incomeMinor,
    required this.transferInMinor,
    required this.expenseMinor,
    required this.transferOutMinor,
    required this.closingBalanceMinor,
    required this.totalRowCount,
    this.unsyncedCount = 0,
    this.nonLatinReplacedCount = 0,
  });

  final String statementId;
  final String userId;
  final String holderName;
  final String holderEmail;
  final DateTime periodStartIst;
  final DateTime periodEndIst;
  final DateTime generatedAtIst;
  final bool isAllAccounts;
  final String currencyCode;
  final List<StatementAccountSection> sections;
  final int openingBalanceMinor;
  final int incomeMinor;
  final int transferInMinor;
  final int expenseMinor;
  final int transferOutMinor;
  final int closingBalanceMinor;
  final int totalRowCount;
  final int unsyncedCount;
  final int nonLatinReplacedCount;

  int get totalMoneyInMinor => incomeMinor + transferInMinor;
  int get totalMoneyOutMinor => expenseMinor + transferOutMinor;
  bool get hasTransfers => transferInMinor > 0 || transferOutMinor > 0;
  int get netTransferMinor => transferInMinor - transferOutMinor;
}

class StatementVerificationException implements Exception {
  StatementVerificationException(this.reason);
  final String reason;

  @override
  String toString() => 'The statement could not be verified ($reason).';
}

class StatementOptions {
  const StatementOptions({
    required this.periodStartIst,
    required this.periodEndIst,
    this.includeNotes = true,
    this.includeTags = false,
    this.includePaymentMethod = true,
    this.oldestFirst = true,
    this.filterKind,
    this.filterCategory,
    this.filterPaymentMethod,
  });

  final DateTime periodStartIst;
  final DateTime periodEndIst;
  final bool includeNotes;
  final bool includeTags;
  final bool includePaymentMethod;
  final bool oldestFirst;
  final StatementRowKind? filterKind;
  final String? filterCategory;
  final String? filterPaymentMethod;
}
