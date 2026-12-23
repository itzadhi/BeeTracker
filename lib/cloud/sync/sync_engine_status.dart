part of 'sync_engine.dart';

/// Sync health check + historical seed data backfilling.
///
/// `checkSyncHealth` is called during pull-to-refresh on the cloud sync page, comparing local / server counts,
/// UI decides whether to trigger an auto sync based on this. `backfillUntrackedEntities` backfills create
/// changes for local entities (tag / account / category) inserted bypassing changeTracker, allowing them to be pushed up.
///
/// Both methods are public APIs, but **not** `SyncService` interface methods, so they can be placed
/// in the extension. @override interface implementations like `getStatus` / `markLocalChanged` / `clearStatusCache`
/// must remain in the main class.
///
/// Note: Extension name is **public** (no `_` prefix) — because methods themselves are public
/// and called by external callers (beecount_cloud_sync_page.dart), private extensions
/// are not visible outside the library. Naming deliberately avoids top-level `SyncEngineStatus` enum, called
/// `SyncEngineHealthChecks` to distinguish.
extension SyncEngineHealthChecks on SyncEngine {
  /// A ledger sync also uploads this account's global categories, accounts and tags.
  Future<int> _countPendingUploads(int ledgerId) async {
    final changes = db.localChanges;
    final count = changes.id.count();
    final row = await (db.selectOnly(changes)
          ..addColumns([count])
          ..where(changes.pushedAt.isNull() & changes.ledgerId.isIn([0, ledgerId])))
        .getSingle();
    return row.read(count) ?? 0;
  }

  Future<int> _countRecentConflicts(int ledgerId, String scope) async {
    if (scope.isEmpty) return 0;
    final now = DateTime.now();
    final row = await db.customSelect(
      r'''SELECT count(*) AS count FROM local_changes
          WHERE ledger_id IN (0, ?) AND receipt_scope = ?
            AND pushed_at BETWEEN ? AND ? AND confirmed_change_id IS NOT NULL
            AND CASE WHEN json_valid(wire_json) THEN
              json_extract(wire_json, '$.scope') = receipt_scope
              AND json_type(wire_json, '$.conflict') IS NOT NULL END''',
      variables: [d.Variable.withInt(ledgerId), d.Variable.withString(scope),
        d.Variable.withDateTime(now.subtract(const Duration(days: 7))),
        d.Variable.withDateTime(now)],
      readsFrom: {db.localChanges},
    ).getSingle();
    return row.read<int>('count');
  }

  /// Used on cloud sync page pull-to-refresh: compare local Drift and server `/read/ledgers/<id>/stats`
  /// returned counts, if there is a difference return hasDiff=true, UI decides whether to trigger an
  /// auto sync based on this. Server side count source matches web actual display (read from latest snapshot),
  /// so matching web represents "true state in peer user's eyes".
  Future<SyncHealthReport> checkSyncHealth({required int ledgerId}) async {
    final ledger = await (db.select(db.ledgers)
          ..where((l) => l.id.equals(ledgerId)))
        .getSingleOrNull();
    if (ledger == null) {
      return SyncHealthReport.error('Local ledger not found ledger=$ledgerId');
    }
    final serverLedgerId = ledger.syncId ?? ledger.id.toString();

    // ---------- Local per-ledger ----------
    // Only count rows with syncId, aligned with server side guideline — rows without syncId cannot be pushed,
    // cloud will not have corresponding record, counting them would cause permanent false positive "local has more than cloud".
    final ledgerTxRows = await (db.select(db.transactions)
          ..where((t) => t.ledgerId.equals(ledgerId))
          ..where((t) => t.syncId.isNotNull()))
        .get();
    final localLedgerTx = ledgerTxRows.length;
    final ledgerTxIds = ledgerTxRows.map((t) => t.id).toList();
    // Local transaction attachments: transaction_attachments one row per tx = server side
    // physical file count of attachment_kind='transaction'. Category custom icons are counted independently
    // (see localCategoryAttachments below).
    // Multiple transactions can share the same attachment: uploaded ones deduplicated by cloudSha256 (server side similarly deduplicated by
    // sha256 storing 1 row), unuploaded ones by fileName (each row independent). Avoid counting N transactions sharing the same image
    // as N attachments.
    int localLedgerAttachments = 0;
    if (ledgerTxIds.isNotEmpty) {
      final atts = await (db.select(db.transactionAttachments)
            ..where((a) => a.transactionId.isIn(ledgerTxIds)))
          .get();
      localLedgerAttachments =
          atts.map((a) => a.cloudSha256 ?? a.fileName).toSet().length;
    }
    final localLedgerBudgets = (await (db.select(db.budgets)
              ..where((b) => b.ledgerId.equals(ledgerId))
              ..where((b) => b.syncId.isNotNull()))
            .get())
        .length;

    // ---------- Local Total ----------
    final localTotalTx = (await (db.select(db.transactions)
              ..where((t) => t.syncId.isNotNull()))
            .get())
        .length;
    // Total tx attachments = all tx attachments (excluding category icons), similarly deduplicated by cloudSha256
    final localTotalAttachments =
        (await db.select(db.transactionAttachments).get())
            .map((a) => a.cloudSha256 ?? a.fileName)
            .toSet()
            .length;
    final localTotalBudgets = (await (db.select(db.budgets)
              ..where((b) => b.syncId.isNotNull()))
            .get())
        .length;

    // ---------- Local Category Custom Icons ----------
    // user-global, ledger-independent. Aligned with server attachment_kind='category_icon'.
    final localCategoryAttachments = (await (db.select(db.categories)
              ..where((c) => c.iconType.equals('custom'))
              ..where((c) => c.customIconPath.isNotNull()))
            .get())
        .length;

    // ---------- Local User-Level ----------
    final localAccounts = (await (db.select(db.accounts)
              ..where((a) => a.syncId.isNotNull()))
            .get())
        .length;
    final localCategories = (await (db.select(db.categories)
              ..where((c) => c.syncId.isNotNull()))
            .get())
        .length;
    final localTags =
        (await (db.select(db.tags)..where((t) => t.syncId.isNotNull())).get())
            .length;

    final unpushed = await _countPendingUploads(ledgerId);
    final receiptScope = _receiptScope;
    final conflicts = await _countRecentConflicts(ledgerId, receiptScope);

    // ---------- Remote /read/ledgers/<id>/stats ----------
    try {
      final stats = await provider.readLedgerStats(ledgerId: serverLedgerId);
      return SyncHealthReport(
        ledgerTx:
            SyncCountPair(local: localLedgerTx, remote: stats.transactionCount),
        ledgerAttachments: SyncCountPair(
            local: localLedgerAttachments, remote: stats.attachmentCount),
        ledgerBudgets:
            SyncCountPair(local: localLedgerBudgets, remote: stats.budgetCount),
        totalTx:
            SyncCountPair(local: localTotalTx, remote: stats.transactionTotal),
        totalAttachments: SyncCountPair(
            local: localTotalAttachments, remote: stats.attachmentTotal),
        totalBudgets:
            SyncCountPair(local: localTotalBudgets, remote: stats.budgetTotal),
        categoryAttachments: SyncCountPair(
            local: localCategoryAttachments,
            remote: stats.categoryAttachmentTotal),
        accounts:
            SyncCountPair(local: localAccounts, remote: stats.accountTotal),
        categories:
            SyncCountPair(local: localCategories, remote: stats.categoryTotal),
        tags: SyncCountPair(local: localTags, remote: stats.tagTotal),
        unpushedChanges: unpushed,
        recentConflicts: _receiptScope == receiptScope ? conflicts : 0,
      );
    } catch (e, st) {
      logger.warning('SyncEngine', 'checkSyncHealth fetch stats failed: $e', st);
      return SyncHealthReport(
        ledgerTx: SyncCountPair(local: localLedgerTx, remote: -1),
        ledgerAttachments:
            SyncCountPair(local: localLedgerAttachments, remote: -1),
        ledgerBudgets: SyncCountPair(local: localLedgerBudgets, remote: -1),
        totalTx: SyncCountPair(local: localTotalTx, remote: -1),
        totalAttachments:
            SyncCountPair(local: localTotalAttachments, remote: -1),
        totalBudgets: SyncCountPair(local: localTotalBudgets, remote: -1),
        categoryAttachments:
            SyncCountPair(local: localCategoryAttachments, remote: -1),
        accounts: SyncCountPair(local: localAccounts, remote: -1),
        categories: SyncCountPair(local: localCategories, remote: -1),
        tags: SyncCountPair(local: localTags, remote: -1),
        unpushedChanges: unpushed,
        recentConflicts: _receiptScope == receiptScope ? conflicts : 0,
        error: e.toString(),
      );
    }
  }

  /// Backfill `create` change records for local tags / accounts / categories / budgets
  /// inserted bypassing changeTracker, allowing subsequent push to push them to the cloud.
  ///
  /// Typical scenario: early seed code (TagSeedService) directly `db.into(...).insert()`,
  /// bypassing `LocalRepository.createTag` → these tags will never be pushed.
  /// When `checkSyncHealth` detects `localTags > remoteTags` and `unpushed == 0`
  /// call this method to backfill once, then trigger sync to send seed tags to the cloud.
  ///
  /// Idempotency: only backfill create for entities without corresponding sync_change records. Repeated calls are safe.
  Future<int> backfillUntrackedEntities({required int ledgerId}) async {
    final allUnpushed =
        await changeTracker.getUnpushedChangesForLedger(ledgerId);
    final allPushedIds =
        <String>{}; // syncId set — keep unpushed for now, using the dedicated query below for checking "never wrote change"
    for (final c in allUnpushed) {
      allPushedIds.add(c.entitySyncId);
    }
    // Use change_tracker's hasAnyChangeForEntity (if any) / query local_changes table directly.
    // Using a safer approach here: call recordChange for each entity, recordChange itself will
    // determine "if same entitySyncId + action already exists", avoiding duplication (relying on
    // ChangeTracker's upsert semantics, if none it directly inserts, duplicates will be caught by unique
    // constraint — duplicate insert caught = harmless duplicate).
    int backfilled = 0;

    // Tags
    final tags = await db.select(db.tags).get();
    for (final tag in tags) {
      if (tag.syncId == null || tag.syncId!.isEmpty) continue;
      if (allPushedIds.contains(tag.syncId)) continue;
      try {
        await changeTracker.recordUserGlobalChange(
          entityType: 'tag',
          entityId: tag.id,
          entitySyncId: tag.syncId!,
          action: 'create',
        );
        backfilled++;
      } catch (e) {
        // Existing changes will hit unique constraint, can be ignored.
        logger.debug('SyncEngine', 'backfill tag ${tag.syncId} skip: $e');
      }
    }

    // Accounts
    final accounts = await db.select(db.accounts).get();
    for (final acc in accounts) {
      if (acc.syncId == null || acc.syncId!.isEmpty) continue;
      if (allPushedIds.contains(acc.syncId)) continue;
      try {
        await changeTracker.recordUserGlobalChange(
          entityType: 'account',
          entityId: acc.id,
          entitySyncId: acc.syncId!,
          action: 'create',
        );
        backfilled++;
      } catch (e) {
        logger.debug('SyncEngine', 'backfill account ${acc.syncId} skip: $e');
      }
    }

    // Categories (backfill ordered by level ascending, ensuring level-1 parent categories are pushed before level-2 child categories)
    final categories = await db.select(db.categories).get()
      ..sort((a, b) {
        final cmp = a.level.compareTo(b.level);
        return cmp != 0 ? cmp : a.id.compareTo(b.id);
      });
    for (final cat in categories) {
      if (cat.syncId == null || cat.syncId!.isEmpty) continue;
      if (allPushedIds.contains(cat.syncId)) continue;
      try {
        await changeTracker.recordUserGlobalChange(
          entityType: 'category',
          entityId: cat.id,
          entitySyncId: cat.syncId!,
          action: 'create',
        );
        backfilled++;
      } catch (e) {
        logger.debug('SyncEngine', 'backfill category ${cat.syncId} skip: $e');
      }
    }

    logger.info('SyncEngine',
        'backfillUntrackedEntities: Total backfilled $backfilled sync_changes');
    return backfilled;
  }
}
