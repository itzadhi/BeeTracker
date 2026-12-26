import '../db.dart';

/// Ledger repository interface
/// Defines all ledger-related data operations
abstract class LedgerRepository {
  /// Watch all ledger lists
  Stream<List<Ledger>> watchLedgers();

  /// Get all ledger lists (one-time query)
  Future<List<Ledger>> getAllLedgers();

  /// Get a single ledger by ID
  Future<Ledger?> getLedgerById(int id);

  /// Get ledger count
  Future<int> getLedgerCount();

  /// Get ledger count (alias method)
  Future<int> ledgerCount();

  /// Get statistics for the specified ledger (number of bookkeeping days, number of transactions)
  Future<({int dayCount, int txCount})> getCountsForLedger({
    required int ledgerId,
  });

  /// Get aggregate statistics for all ledgers (number of bookkeeping days, number of transactions)
  Future<({int dayCount, int txCount})> getCountsAll();

  /// Get ledger statistics (balance, transaction count, etc.)
  Future<({double balance, int transactionCount})> getLedgerStats({
    required int ledgerId,
    bool accountFeatureEnabled = true,
    List<Transaction>? transactions,
  });

  /// Create a ledger
  Future<int> createLedger({
    required String name,
    String currency = 'INR',
  });

  /// Update ledger name
  Future<void> updateLedgerName({
    required int id,
    required String name,
  });

  /// Update ledger information
  Future<void> updateLedger({
    required int id,
    String? name,
    String? currency,
    int? monthStartDay,
  });

  /// Watch a single ledger (automatically notifies watcher when sync pull modifies ledger row)
  Stream<Ledger?> watchLedger(int id);

  /// Delete ledger (and all associated transactions simultaneously)
  Future<void> deleteLedger(int id, {bool recordCloudDeletion = true});

  /// Get the current maximum ledger ID
  Future<int> getMaxLedgerId();

  /// Get the next unoccupied ledger ID
  Future<int> getNextFreeLedgerId();

  /// Migrate ledger ID from fromId to toId (updating associated accounts/transactions simultaneously)
  Future<void> reassignLedgerId({
    required int fromId,
    required int toId,
  });

  /// Clear all transaction records for the specified ledger and return the number of deleted items
  Future<int> clearLedgerTransactions(int ledgerId);

  /// Get the total initial funds of all accounts in the specified ledger
  Future<double> getTotalInitialBalance(int ledgerId);
}
