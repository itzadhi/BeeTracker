import '../db.dart';

/// Tag Repository interface
/// Defines all data operations related to tags
abstract class TagRepository {
  // ============================================
  // Basic CRUD operations
  // ============================================

  /// Create tag. Throws [DuplicateNameException] on name collision (name is globally unique).
  /// For silent paths (import / auto-bookkeeping, etc.), use [upsertTag] (get-or-create semantics).
  /// [syncId] Optional: explicitly set a deterministic id for seed paths; UI omits it and uses auto v4.
  Future<int> createTag({
    required String name,
    String? color,
    int sortOrder = 0,
    String? syncId,
  });

  /// Get tag by name; creates one if it doesn't exist. Used for silent paths with get-or-create
  /// semantics like import / auto-bookkeeping — will not throw [DuplicateNameException].
  Future<int> upsertTag({
    required String name,
    String? color,
  });

  /// Update tag
  Future<void> updateTag(
    int id, {
    String? name,
    String? color,
    int? sortOrder,
  });

  /// Delete tag
  Future<void> deleteTag(int id);

  /// Get tag by ID
  Future<Tag?> getTagById(int id);

  /// Get tag by name
  Future<Tag?> getTagByName(String name);

  /// Get all tags
  Future<List<Tag>> getAllTags();

  /// Batch insert tags
  Future<void> batchInsertTags(List<TagsCompanion> tags);

  // ============================================
  // Transaction-Tag association operations
  // ============================================

  /// Add tag to transaction
  Future<void> addTagToTransaction({
    required int transactionId,
    required int tagId,
  });

  /// Add multiple tags to transaction
  Future<void> addTagsToTransaction({
    required int transactionId,
    required List<int> tagIds,
  });

  /// Remove tag from transaction
  Future<void> removeTagFromTransaction({
    required int transactionId,
    required int tagId,
  });

  /// Remove all tags from transaction
  Future<void> removeAllTagsFromTransaction(int transactionId);

  /// Update transaction tags (delete then add)
  Future<void> updateTransactionTags({
    required int transactionId,
    required List<int> tagIds,
  });

  /// Get all tags associated with a transaction
  Future<List<Tag>> getTagsForTransaction(int transactionId);

  /// Batch get tags for multiple transactions
  Future<Map<int, List<Tag>>> getTagsForTransactions(List<int> transactionIds);

  /// Get transaction ID list associated with a tag
  Future<List<int>> getTransactionIdsByTag(int tagId);

  // ============================================
  // Statistical queries
  // ============================================

  /// Get transaction count for a tag
  Future<int> getTransactionCountByTag(int tagId);

  /// Get transaction counts for all tags
  Future<Map<int, int>> getAllTagTransactionCounts();

  /// Get tag statistics (total count, total expense, total income).
  /// [start]/[end] Optional, half-open interval [start, end) filters happenedAt; omitted = all history.
  Future<({int count, double expense, double income})> getTagStats(int tagId,
      {int? ledgerId, DateTime? start, DateTime? end});

  /// Get all transactions under a tag
  Future<List<Transaction>> getTransactionsByTag(int tagId);

  /// Get transactions under a tag within a specified time range
  Future<List<Transaction>> getTransactionsByTagInRange({
    required int tagId,
    required DateTime start,
    required DateTime end,
  });

  // ============================================
  // Responsive listeners
  // ============================================

  /// Watch all tags
  Stream<List<Tag>> watchAllTags();

  /// Watch all tags (with statistics)
  Stream<List<({Tag tag, int transactionCount})>> watchTagsWithStats();

  /// Watch tag details
  Stream<Tag?> watchTag(int tagId);

  /// Watch tags for a transaction
  Stream<List<Tag>> watchTagsForTransaction(int transactionId);

  /// Watch transactions under a tag.
  /// [start]/[end] Optional, half-open interval [start, end) filters happenedAt; omitted = all history.
  Stream<List<Transaction>> watchTransactionsByTag(int tagId,
      {int? ledgerId, DateTime? start, DateTime? end});

  // ============================================
  // Helper methods
  // ============================================

  /// Check if tag name is duplicate
  Future<bool> isTagNameDuplicate({
    required String name,
    int? excludeId,
  });

  /// Batch update tag sort orders
  Future<void> updateTagSortOrders(List<({int id, int sortOrder})> updates);

  /// Get recently used tags
  Future<List<Tag>> getRecentlyUsedTags({int limit = 10});
}
