part of 'sync_engine.dart';

/// Cross-device ID resolution: syncId (string, stable across devices) ↔ local int id (autoIncrement,
/// device-private). Heavily used when applying remote changes—server-pushed entity references are
/// all syncIds, while local storage uses int id, converting via these functions in between.
extension _SyncEngineResolvers on SyncEngine {
  /// Look up local int id of a ledger by syncId. Used when applying remote changes to map
  /// the server's external_id (string) to the local autoIncrement id.
  ///
  /// On the pull path if [activePullCache] is non-empty, checks cache first (full-table loaded on prime),
  /// missing goes to DB — eliminating N+1 SELECTs. See [LookupCache] for details.
  Future<int?> _resolveLedgerIdBySyncId(String? syncId) async {
    if (syncId == null || syncId.isEmpty) return null;
    final cached = activePullCache?.ledgerId(syncId);
    if (cached != null) return cached;
    final led = await (db.select(db.ledgers)
          ..where((l) => l.syncId.equals(syncId)))
        .getSingleOrNull();
    if (led != null) activePullCache?.putLedger(syncId, led.id);
    return led?.id;
  }

  /// Look up local int id of a category by syncId. Higher priority than name+kind: between devices
  /// category.syncId is stable, whereas name may have been changed / have duplicates.
  ///
  /// §7 Decision v25: When returning null, caller should check if tx has categorySyncIdOverride
  /// field — in shared ledger scenarios, Editor selects Owner cat, local main table doesn't have the row,
  /// requiring fallback to SharedLedgerCategories table display. Tx UI should prioritize override.
  Future<int?> _resolveCategoryIdBySyncId(String? syncId) async {
    if (syncId == null || syncId.isEmpty) return null;
    final cached = activePullCache?.categoryId(syncId);
    if (cached != null) return cached;
    final cat = await (db.select(db.categories)
          ..where((c) => c.syncId.equals(syncId)))
        .getSingleOrNull();
    if (cat != null) activePullCache?.putCategory(syncId, cat.id);
    return cat?.id;
  }

  /// Look up local int id of an account by syncId. Similarly, stable across devices.
  /// §7 Decision v25: When returning null, caller should check if tx has accountSyncIdOverride
  /// field.
  Future<int?> _resolveAccountIdBySyncId(String? syncId) async {
    if (syncId == null || syncId.isEmpty) return null;
    final cached = activePullCache?.accountId(syncId);
    if (cached != null) return cached;
    final acc = await (db.select(db.accounts)
          ..where((a) => a.syncId.equals(syncId)))
        .getSingleOrNull();
    if (acc != null) activePullCache?.putAccount(syncId, acc.id);
    return acc?.id;
  }

  /// Find categoryId by category name and type
  Future<int?> _resolveCategoryId({
    String? categoryName,
    String? categoryKind,
  }) async {
    if (categoryName == null || categoryName.isEmpty) return null;
    final query = db.select(db.categories)
      ..where((c) => c.name.equals(categoryName));
    if (categoryKind != null) {
      query.where((c) => c.kind.equals(categoryKind));
    }
    final cat = await query.getSingleOrNull();
    return cat?.id;
  }

  /// Find accountId by account name
  ///
  /// Accounts are user-scoped (like category/tag) — all ledgers of the same user share a single
  /// account table. The ledgerId field remaining in the Accounts table is just legacy (schema comment says
  /// "Reserved for v2 migration, will be removed later"), and should not participate in resolution.
  ///
  /// Querying by (name + ledgerId) previously had two issues:
  ///   1. The same account in other ledgers (due to old data split along ledger) cannot be found in this ledger → null
  ///      → web-modified tx account appears empty on mobile.
  ///   2. After multiple syncs, duplicate names might appear in accounts table (treated as different
  ///      entities due to different ledgerId), global query by name would throw; using take(1) here is more conservative.
  Future<int?> _resolveAccountId({
    String? accountName,
    required int ledgerId, // Parameter kept for compatibility with upstream calls
  }) async {
    if (accountName == null || accountName.isEmpty) return null;
    final rows = await (db.select(db.accounts)
          ..where((a) => a.name.equals(accountName))
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first.id;
  }

  Future<String> _getDeviceId() async {
    final user = await provider.auth.currentUser;
    return user?.metadata?['deviceId'] as String? ?? 'unknown';
  }
}
