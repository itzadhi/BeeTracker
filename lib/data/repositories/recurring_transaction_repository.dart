import '../db.dart';

/// Recurring transaction repository interface
abstract class RecurringTransactionRepository {
  /// Get all recurring transactions
  Future<List<RecurringTransaction>> getAllRecurringTransactions();

  /// Get recurring transactions for the specified ledger
  Future<List<RecurringTransaction>> getRecurringTransactionsByLedger(
      int ledgerId);

  /// Get enabled recurring transactions for the specified ledger
  Future<List<RecurringTransaction>> getEnabledRecurringTransactions(
      int ledgerId);

  /// Add recurring transaction
  ///
  /// [currencyCode] v32 (issue #444) template currency (ISO, case-insensitive).
  /// null = ledger base currency; when an account is linked, generation still uses the account currency as standard (no currency mixing within accounts).
  Future<int> addRecurringTransaction({
    required int ledgerId,
    required String type,
    required double amount,
    int? categoryId,
    int? accountId,
    int? toAccountId,
    String? note,
    required String frequency,
    required int interval,
    int? dayOfMonth,
    int? dayOfWeek,
    int? monthOfYear,
    required DateTime startDate,
    DateTime? endDate,
    bool enabled = true,
    String? currencyCode,
    List<int>? tagIds,
  });

  /// Update recurring transaction
  ///
  /// [tagIds] When null, keeps selected tags, empty list clears tags.
  ///
  /// [updateLastGeneratedDate] Defaults to false, keeps existing `lastGeneratedDate` execution cursor;
  /// Only updates `lastGeneratedDate` to the passed value (can be null to reset) when explicitly passed as true.
  Future<void> updateRecurringTransaction({
    required int id,
    required int ledgerId,
    required String type,
    required double amount,
    int? categoryId,
    int? accountId,
    int? toAccountId,
    String? note,
    required String frequency,
    required int interval,
    int? dayOfMonth,
    int? dayOfWeek,
    int? monthOfYear,
    required DateTime startDate,
    DateTime? endDate,
    bool? enabled,
    DateTime? lastGeneratedDate,
    bool updateLastGeneratedDate = false,
    String? currencyCode,
    List<int>? tagIds,
  });

  /// Delete recurring transaction
  Future<void> deleteRecurringTransaction(int id);

  /// Enable/disable recurring transaction
  Future<void> toggleRecurringTransaction(int id, bool enabled);

  /// Update last generated date
  Future<void> updateLastGeneratedDate(int id, DateTime date);

  /// Number of **active** (enabled=true) recurring transactions referencing this account (hit on either outbound/inbound side counts).
  /// Account hide #240 E2: Hide confirmation dialog uses this number to prompt "There are N recurring bills using this account".
  Future<int> getActiveRecurringCountByAccount(int accountId);

  /// Watch all recurring transaction changes
  Stream<List<RecurringTransaction>> watchAllRecurringTransactions();

  /// Watch recurring transaction changes for the specified ledger
  Stream<List<RecurringTransaction>> watchRecurringTransactionsByLedger(
      int ledgerId);

  /// Batch insert recurring transactions
  Future<void> batchInsertRecurringTransactions(
      List<RecurringTransactionsCompanion> items);
}
