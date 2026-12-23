import '../../data/repositories/base_repository.dart';
import '../../models/note_history.dart';

/// Note history service
/// Aggregates notes from transaction records, providing a history list filterable by scope and sorting rules.
class NoteHistoryService {
  /// Gets the list of historical notes.
  ///
  /// [repository] Repository instance
  /// [ledgerId] Ledger ID
  /// [scope] Query scope
  /// [sort] Sorting rule
  /// [categoryId] Current local category ID
  /// [categorySyncId] Current shared ledger category sync ID
  /// [limit] Return count limit
  static Future<List<NoteHistoryEntry>> getHistoryNotes({
    required BaseRepository repository,
    required int ledgerId,
    required NoteHistoryScope scope,
    required NoteHistorySort sort,
    int? categoryId,
    String? categorySyncId,
    int limit = 20,
  }) async {
    // Fall back to all categories when the current category mode has no valid category, avoiding empty results in scenarios like transfers.
    final shouldFilterByCategory = scope == NoteHistoryScope.currentCategory &&
        (categoryId != null || (categorySyncId?.isNotEmpty ?? false));
    return repository.getNoteHistory(
      ledgerId: ledgerId,
      categoryId: shouldFilterByCategory ? categoryId : null,
      categorySyncId: shouldFilterByCategory ? categorySyncId : null,
      sort: sort,
      limit: limit,
    );
  }

  /// Saves a note to history (legacy code compatibility, no longer actually needed)
  @Deprecated('Notes are now aggregated from database transaction records and no longer need to be saved separately')
  static Future<void> saveNote(String note) async {
    // Empty implementation to preserve interface compatibility
  }
}
