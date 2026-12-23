import '../db.dart';
import '../../models/note_history.dart';

/// Single update payload when updating transactions in batch by syncId.
class TransactionUpdateBySyncIdData {
  final String syncId;
  final String type;
  final double amount;
  final int? categoryId;
  final int? accountId;
  final int? toAccountId;
  final DateTime happenedAt;
  final String? note;

  const TransactionUpdateBySyncIdData({
    required this.syncId,
    required this.type,
    required this.amount,
    this.categoryId,
    this.accountId,
    this.toAccountId,
    required this.happenedAt,
    this.note,
  });
}

/// Attachment metadata included when batch inserting transactions. Since transaction
/// rows are not yet inserted and txId is unknown, the repo finds the newly inserted
/// txId by index within the batch and assembles AttachmentsCompanion.
class BatchAttachmentData {
  final String fileName;
  final String? originalName;
  final int? fileSize;
  final int? width;
  final int? height;
  final int sortOrder;
  final String? cloudFileId;
  final String? cloudSha256;

  const BatchAttachmentData({
    required this.fileName,
    this.originalName,
    this.fileSize,
    this.width,
    this.height,
    this.sortOrder = 0,
    this.cloudFileId,
    this.cloudSha256,
  });
}

/// Local calendar selection expressed as two instants with an exclusive end.
typedef TransactionDateRange = ({DateTime start, DateTime endExclusive});

/// Transaction Repository interface
/// Defines all data operations related to transactions
abstract class TransactionRepository {
  /// Get recent transaction records
  Stream<List<Transaction>> watchRecentTransactions({
    required int ledgerId,
    int limit = 20,
  });

  /// Get transaction records for the specified month
  ///
  /// [month] is the cycle label, conventionally passed as DateTime(year, month, 1);
  /// the actual range is determined by the ledger's monthStartDay:
  /// [y-m-start_day, y-(m+1)-start_day).
  Stream<List<Transaction>> watchTransactionsInMonth({
    required int ledgerId,
    required DateTime month,
  });

  /// Get all transaction records (with category info)
  /// [ledgerId] Optional, if not passed, gets transactions for all ledgers
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> watchTransactionsWithCategoryAll({
    int? ledgerId,
  });

  /// Get all transaction records (with category info) - Non-Stream version
  /// [ledgerId] Optional, if not passed, gets transactions for all ledgers
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> transactionsWithCategoryAll({
    int? ledgerId,
  });

  /// Get recent transaction records (with category info) - For preloading
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> getRecentTransactionsWithCategory({
    required int ledgerId,
    required int limit,
  });

  /// Watch the count in one ledger, including all transaction types.
  Stream<int> watchTransactionCount({
    required int ledgerId,
    TransactionDateRange? range,
  });

  /// Get transactions within [start, end) along with their category, source/destination accounts.
  ///
  /// Shared ledgers will backfill synthetic categories and accounts via overrides; callers do not need to handle this separately.
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> getTransactionsWithCategoryInRange({
    required int ledgerId,
    required DateTime start,
    required DateTime end,
  });

  /// Batch read transactions and associated categories and accounts by transaction ID.
  ///
  /// Results are not guaranteed to match the input order of [transactionIds]; callers should map by ID.
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> getTransactionsWithCategoryByIds({
    required int ledgerId,
    required List<int> transactionIds,
  });

  /// Aggregate historical notes for the specified ledger.
  ///
  /// When both [categoryId] and [categorySyncId] are empty, query all categories in the ledger;
  /// in shared ledgers, when an Owner category has no local ID, the caller passes [categorySyncId] to precisely match the override.
  Future<List<NoteHistoryEntry>> getNoteHistory({
    required int ledgerId,
    int? categoryId,
    String? categorySyncId,
    required NoteHistorySort sort,
    int limit = 20,
  });

  /// Get a single transaction by ID
  Future<Transaction?> getTransactionById(int id);

  /// Get transaction records for the specified month (with category info)
  ///
  /// [month] is the cycle label, conventionally passed as DateTime(year, month, 1);
  /// the actual range is determined by the ledger's monthStartDay:
  /// [y-m-start_day, y-(m+1)-start_day).
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> watchTransactionsWithCategoryInMonth({
    required int ledgerId,
    required DateTime month,
  });

  /// Get transaction records for the specified year (with category info)
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> watchTransactionsWithCategoryInYear({
    required int ledgerId,
    required int year,
  });

  /// Get transaction records for the specified category and time range (with category info)
  Stream<
      List<
          ({
            Transaction t,
            Category? category,
            Account? account,
            Account? toAccount
          })>> watchTransactionsForCategoryInRange({
    required int ledgerId,
    required DateTime start,
    required DateTime end,
    int? categoryId,
    required String type,
  });

  /// Add transaction
  ///
  /// §7 v25 Shared Ledger: When the editor selects an Owner's SharedLedger* row,
  /// leave categoryId / accountId / toAccountId null, and fill in the *SyncIdOverride string instead.
  /// Owner / single-user ledger scenario: use categoryId int (old path), leave override null.
  Future<int> addTransaction({
    required int ledgerId,
    required String type,
    required double amount,
    int? categoryId,
    int? accountId,
    int? toAccountId,
    required DateTime happenedAt,
    String? note,
    String? syncId,
    String? categorySyncIdOverride,
    String? accountSyncIdOverride,
    String? toAccountSyncIdOverride,
    bool excludeFromStats = false,
    bool excludeFromBudget = false,
    int? recurringId,
    // v30 Transaction-level multi-currency: when not passed, aggregation layer falls back (currencyCode=account currency/base currency;
    // nativeAmount foreign currency is first converted at effective rate, if not available then =amount, see design 02 §6).
    String? currencyCode,
    double? nativeAmount,
  });

  /// Batch insert transactions, inserted within a single transaction, returns the number of inserted rows.
  ///
  /// [recordChanges] defaults to true, which will register changeTracker.recordLedgerChange one by one.
  /// FullPull path needs to pass false to avoid "data pulled from cloud being pushed back in reverse".
  Future<int> insertTransactionsBatch(
    List<TransactionsCompanion> items, {
    bool recordChanges = true,
  });

  /// Insert a single transaction (using Companion object)
  ///
  /// [recordChanges] Same as [insertTransactionsBatch].
  Future<int> insertTransactionCompanion(
    TransactionsCompanion item, {
    bool recordChanges = true,
  });

  /// Batch insert transactions + related data (tags / attachments), all completed within a single transaction.
  ///
  /// Used for import paths with tags / attachments — the original "single insert + single
  /// updateTransactionTags + single createAttachment" would cause N+1 + nested transactions,
  /// taking tens of minutes for 10,000 tagged records; this method collapses N single transactions into 1,
  /// and uses `db.batch` to merge INSERTs for tags / attachments / local_changes.
  ///
  /// [tagIdsByIndex] - index within batch → list of tagIds. Callers must ensure tagIds are deduplicated
  ///   (TransactionTags table has no UNIQUE constraint, this method does not do select-based deduplication).
  /// [attachmentsByIndex] - index within batch → list of attachment metadata.
  /// [recordChanges] - Same as [insertTransactionsBatch].
  ///
  /// Returns the list of inserted tx IDs, aligned in order with the [transactions] input.
  Future<List<int>> insertTransactionsBatchWithRelations({
    required List<TransactionsCompanion> transactions,
    Map<int, List<int>> tagIdsByIndex = const {},
    Map<int, List<BatchAttachmentData>> attachmentsByIndex = const {},
    bool recordChanges = true,
  });

  /// Update transaction
  Future<void> updateTransaction({
    required int id,
    required String type,
    required double amount,
    int? categoryId,
    String? note,
    DateTime? happenedAt,
    dynamic accountId,
    String? categorySyncIdOverride,
    String? accountSyncIdOverride,
    String? toAccountSyncIdOverride,
    bool? excludeFromStats,
    bool? excludeFromBudget,
    // v30 Transaction-level multi-currency: not passed (null) = do not change existing value; aggregation layer handles amount/account changes
    // with conversion fallback.
    String? currencyCode,
    double? nativeAmount,
  });

  /// Delete transaction
  Future<void> deleteTransaction(int id);

  /// Get the number of transactions for the specified type and time range
  Future<int> countByTypeInRange({
    required int ledgerId,
    required String type,
    required DateTime start,
    required DateTime end,
  });

  /// Get all transaction records for the ledger
  Future<List<Transaction>> getTransactionsByLedger(int ledgerId);

  /// Get transaction records for the ledger within the specified time range
  Future<List<Transaction>> getTransactionsByLedgerInRange({
    required int ledgerId,
    required DateTime start,
    required DateTime end,
  });

  /// Recent [limit] transactions (sorted by happenedAt descending), pure [Transaction] rows, no category/account
  /// joins, no exclude filtering.
  ///
  /// For desktop widget "recent transactions" type fetching (`WidgetDataService.gatherRecent`,
  /// `.docs/home-widget/plan.md` §1.3). When category name/icon/account name is needed, the caller
  /// queries CategoryRepository.getCategoryById / AccountRepository.getAccount themselves by the transaction's
  /// categoryId / accountId — unlike [getRecentTransactionsWithCategory]: the latter additionally performs
  /// synthetic category/account hydration for shared ledger overrides, having a heavier semantics
  /// which is unnecessary for widget scenarios.
  Future<List<Transaction>> getRecentTransactions(
    int ledgerId, {
    int limit = 10,
  });

  /// Only updates explicitly passed transaction fields, does not rewrite amount, exchange rate snapshot, or other associations.
  /// When writeNote / writeCategory are true, null means clearing; otherwise preserves original value.
  /// accountId / toAccountId take dynamic:dart `null` = absent (do not update);
  /// `d.Value<int?>(null)` = explicitly clear; `int` = write value. When shared ledger editor writes
  /// synthetic accounts, accountId is written as null, writing the Owner account's syncId override via writeAccountSyncIdOverride
  /// + accountSyncIdOverride.
  Future<void> updateTransactionFields({
    required int id,
    dynamic accountId,
    dynamic toAccountId,
    String? accountSyncIdOverride,
    String? toAccountSyncIdOverride,
    bool writeAccountSyncIdOverride,
    bool writeToAccountSyncIdOverride,
    int? categoryId,
    String? categorySyncIdOverride,
    bool writeCategory,
    String? note,
    bool writeNote,
  });

  /// Get the ledger's first transaction (sorted by time)
  Future<Transaction?> getFirstTransactionByLedger(int ledgerId);

  /// Get the ledger's last transaction (sorted by time)
  Future<Transaction?> getLastTransactionByLedger(int ledgerId);

  /// The occurrence time of the globally earliest transaction (unlimited ledger, used as the start point for net worth trend "all" range). Returns null if no transactions.
  Future<DateTime?> getEarliestTransactionDate();

  // ==================== Calendar Feature Related ====================

  /// Get daily transaction statistics for the specified month
  /// Returns `Map<Date string, (income, expense)>`
  /// Example: {"2025-01-15": (500.0, 1200.0), ...}
  Future<Map<String, (double income, double expense)>> getDailyTotalsByMonth({
    required int ledgerId,
    required DateTime month,
  });

  /// Get all transactions for the specified date (including category, tags, attachments, account)
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            List<Tag> tags,
            List<TransactionAttachment> attachments,
            Account? account,
          })>> getTransactionsByDate({
    required int ledgerId,
    required DateTime date,
  });

  /// Get transaction list for the specified time range (used for calendar current month list)
  Future<
      List<
          ({
            Transaction t,
            Category? category,
            List<Tag> tags,
            List<TransactionAttachment> attachments,
            Account? account,
          })>> getTransactionsByDateRange({
    required int ledgerId,
    required DateTime startDate,
    required DateTime endDate,
  });

  /// Get list of all dates with transactions in the specified month
  /// Returns ["2025-01-15", "2025-01-16", ...]
  Future<List<String>> getTransactionDatesByMonth({
    required int ledgerId,
    required DateTime month,
  });

  /// Get transaction by syncId
  Future<Transaction?> getTransactionBySyncId(String syncId);

  /// Update all fields of a transaction by syncId
  Future<void> updateTransactionBySyncId({
    required String syncId,
    required String type,
    required double amount,
    int? categoryId,
    int? accountId,
    int? toAccountId,
    required DateTime happenedAt,
    String? note,
  });

  /// Delete transaction by syncId
  Future<void> deleteTransactionBySyncId(String syncId);

  /// Batch delete transactions by syncId (when WebDAV/Supabase sync pulls ledgers from remote, if local has
  /// an old ledger + user chooses "prefer remote" to overwrite, N individual delete by syncId awaits would
  /// run for several minutes; this method uses a single `DELETE WHERE syncId IN (...)` to delete at once).
  ///
  /// [recordChanges] defaults to true, wrapper will batch add transaction:delete change logs.
  /// Returns the actual number of deleted rows.
  Future<int> deleteTransactionsBatchBySyncIds(
    List<String> syncIds, {
    bool recordChanges = true,
  });

  /// Batch update main table fields of transactions by syncId. Individual UPDATEs within the same transaction, N cross-isolate
  /// boundaries but BEGIN/COMMIT runs only once.
  ///
  /// **Does not involve tag updates** — caller gets the returned `Map<syncId, txId>` and then batch
  /// calls `updateTransactionTags` themselves (or a more efficient batch interface if added in the future).
  Future<Map<String, int>> updateTransactionsBatchBySyncId(
    List<TransactionUpdateBySyncIdData> updates, {
    bool recordChanges = true,
  });
}
