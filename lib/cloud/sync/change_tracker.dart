import 'dart:convert';

import 'package:drift/drift.dart' as d;
import 'package:uuid/uuid.dart';

import '../../data/db.dart';
import 'entity_serializer.dart';
import 'transaction_sync_payload.dart';
import '../../services/system/logger_service.dart';

/// Local change tracker. Captures write operations in the Repository layer, records them to the local_changes table,
/// and the sync engine reads unpushed changes and uploads them to the server.
///
/// ## Scope Contract (Important)
///
/// The `local_changes.ledger_id` field has two semantics depending on whether the entity is user-global:
///
/// - **user-global** (account / category / tag): Shared per entity across users, **not** belonging
///   to a specific ledger. Corresponding changes must be recorded with `ledgerId = 0`. In `sync_engine._push`,
///   `getUnpushedChangesForLedger(0)` queries globalChanges and attaches them to any ledger's sync chain.
///   This ensures that when a user triggers sync on any ledger, updates to accounts/categories/tags are pushed.
/// - **ledger-scoped** (transaction / budget / ledger / ledger_snapshot): Each change is tied to a specific ledger,
///   corresponding to `ledgerId = specific ledger id`. Only when the user syncs this ledger does
///   `getUnpushedChangesForLedger(ledger.id)` push it out.
///
/// To enforce this contract, **callers must not directly call `recordChange`** (private internal method),
/// but instead use these two strongly typed entry points:
///   - [recordUserGlobalChange] — Automatically sets ledgerId=0
///   - [recordLedgerChange] — Must pass a non-zero ledgerId
///
/// Typical consequence of contract violation: account rename is recorded to `account.ledgerId` (not 0).
/// When the currently synced ledger does not match `account.ledgerId`, both queries in `_push()` miss this
/// orphan change -> change is stuck locally and never pushed. See PR#? (Fixed on 2026-04-21).
class ChangeTracker {
  final BeeDatabase db;

  ChangeTracker(this.db);

  /// Known user-global entity types. recordUserGlobalChange uses whitelist validation to prevent
  /// caller misuse (passing transaction etc. might pass types but is blocked by assert).
  static const Set<String> _userGlobalEntityTypes = {
    'account',
    'category',
    'tag',
    'exchange_rate_override'
  };

  /// Exposes a read-only view for the push path of sync_engine to determine whether this change
  /// is of user-global type, deciding the scope field during push.
  static const Set<String> userGlobalEntityTypes = _userGlobalEntityTypes;

  /// Records a change for a user-global entity (account / category / tag).
  /// Automatically sets ledgerId=0, so callers don't need to worry about scope selection.
  ///
  /// When adding a user-global entity type, just update the [_userGlobalEntityTypes] whitelist.
  Future<void> recordUserGlobalChange({
    required String entityType,
    required int entityId,
    required String entitySyncId,
    required String action,
    String? payloadJson,
  }) async {
    assert(
      _userGlobalEntityTypes.contains(entityType),
      'recordUserGlobalChange only accepts user-global entities '
      '($_userGlobalEntityTypes), actually passed "$entityType" — should call '
      'recordLedgerChange and pass a specific ledgerId.',
    );
    await _insert(
      entityType: entityType,
      entityId: entityId,
      entitySyncId: entitySyncId,
      ledgerId: 0,
      action: action,
      payloadJson: payloadJson,
    );
  }

  /// Records a change for a ledger-scoped entity (transaction / budget / ledger / ledger_snapshot).
  /// Must pass a specific ledgerId, 0 is usually wrong (will mix into the user-global channel).
  Future<void> recordLedgerChange({
    required String entityType,
    required int entityId,
    required String entitySyncId,
    required int ledgerId,
    required String action,
    String? payloadJson,
  }) async {
    assert(
      !_userGlobalEntityTypes.contains(entityType),
      'recordLedgerChange does not accept user-global entities '
      '($_userGlobalEntityTypes), actually passed "$entityType" — should call '
      'recordUserGlobalChange (without ledgerId).',
    );
    assert(
      ledgerId > 0,
      'recordLedgerChange requires a specific ledgerId (>0), actually passed $ledgerId. '
      'Passing 0 falls into the user-global channel, which violates this method\'s contract.',
    );
    await _insert(
      entityType: entityType,
      entityId: entityId,
      entitySyncId: entitySyncId,
      ledgerId: ledgerId,
      action: action,
      payloadJson: payloadJson,
    );
  }

  /// Save exactly the fields this edit changed. Older Cloud versions receive
  /// the accompanying full row; newer ones can preserve independent Web edits.
  Future<void> recordTransactionEdit(
      Transaction before, Transaction after) async {
    final oldValues = EntitySerializer.serializeTransaction(before);
    final newValues = EntitySerializer.serializeTransaction(after);
    final patch = <String, dynamic>{};
    for (final key in const [
      'type',
      'amount',
      'happenedAt',
      'note',
      'currencyCode',
      'nativeAmount',
      'excludeFromStats',
      'excludeFromBudget'
    ]) {
      if (oldValues[key] != newValues[key]) patch[key] = newValues[key];
    }
    final relationKeys = <String>{
      if (before.categoryId != after.categoryId ||
          before.categorySyncIdOverride != after.categorySyncIdOverride) ...[
        'categoryId',
        'categoryName',
        'categoryKind'
      ],
      if (before.accountId != after.accountId ||
          before.type != after.type ||
          before.accountSyncIdOverride != after.accountSyncIdOverride) ...[
        'accountId',
        'accountName',
        'fromAccountId',
        'fromAccountName'
      ],
      if (before.toAccountId != after.toAccountId ||
          before.toAccountSyncIdOverride != after.toAccountSyncIdOverride) ...[
        'toAccountId',
        'toAccountName'
      ],
    };
    if (relationKeys.isNotEmpty) {
      final payload = await serializeTransactionForSync(db, after, null);
      for (final key in relationKeys) {
        // Empty strings are the cross-version wire representation for clearing
        // a transaction's category/account relationship.
        patch[key] = payload[key] ?? '';
      }
    }
    if (patch.isEmpty) return;
    await recordLedgerChange(
        entityType: 'transaction',
        entityId: after.id,
        entitySyncId: after.syncId!,
        ledgerId: after.ledgerId,
        action: 'update',
        payloadJson: jsonEncode(patch));
  }

  Future<void> recordTransactionAttachments(int transactionId) async {
    final tx = await (db.select(db.transactions)
          ..where((t) => t.id.equals(transactionId)))
        .getSingleOrNull();
    if (tx == null || tx.syncId == null) return;
    final attachments = await readTransactionSyncAttachments(db, transactionId);
    await recordLedgerChange(
        entityType: 'transaction',
        entityId: transactionId,
        entitySyncId: tx.syncId!,
        ledgerId: tx.ledgerId,
        action: 'update',
        payloadJson: jsonEncode({'attachments': attachments}));
  }

  /// Low-level insert, not publicly exposed. Unified path: all record*Change go through here,
  /// with behavior (logging / insert semantics) maintained in one place.
  Future<void> _insert({
    required String entityType,
    required int entityId,
    required String entitySyncId,
    required int ledgerId,
    required String action,
    String? payloadJson,
  }) async {
    await db.transaction(() async {
      final previous = await (db.select(db.localChanges)
            ..where((c) =>
                c.entityType.equals(entityType) &
                c.entitySyncId.equals(entitySyncId) &
                c.writeMicros.isNotNull())
            ..orderBy([(c) => d.OrderingTerm.desc(c.id)])
            ..limit(1))
          .getSingleOrNull();
      final now = DateTime.now().microsecondsSinceEpoch;
      final last = previous?.writeMicros ?? 0;
      await db.into(db.localChanges).insert(LocalChangesCompanion.insert(
            entityType: entityType,
            entityId: entityId,
            entitySyncId: entitySyncId,
            ledgerId: ledgerId,
            action: action,
            payloadJson: d.Value(payloadJson),
            operationId: d.Value(const Uuid().v4()),
            writeMicros: d.Value(now > last ? now : last + 1),
          ));
    });
    logger.debug('ChangeTracker', '$action $entityType($entitySyncId)');
  }

  /// Registers the local state of an entity **pulled down from the server**.
  ///
  /// Writes a `local_changes` row, with **pushedAt set to now** (indicating "server already has this
  /// entity, local does not need to push it again").
  ///
  /// Purpose: On the fullPush path, [SyncEngine._backfillLegacyUserGlobalChanges]
  /// scans local_changes to identify "which user-global entities are known". If pulled apply
  /// entities are not registered, legacy backfill will misjudge them as "v18→v19 old data" and re-register them ->
  /// When a second device syncs, it re-pushes server-existing user-global entities -> server
  /// sync_changes table 2x inflation.
  ///
  /// **Idempotency**: Multiple calls with the same (entityType, entitySyncId) insert only once (the same entity
  /// applied via multiple updates will not bloat the table).
  Future<void> recordPulledFromServer({
    required String entityType,
    required int entityId,
    required String entitySyncId,
    required int ledgerId,
  }) async {
    final existing = await (db.select(db.localChanges)
          ..where((c) =>
              c.entityType.equals(entityType) &
              c.entitySyncId.equals(entitySyncId))
          ..limit(1))
        .getSingleOrNull();
    if (existing != null) return;

    final now = DateTime.now();
    await db.into(db.localChanges).insert(LocalChangesCompanion.insert(
          entityType: entityType,
          entityId: entityId,
          entitySyncId: entitySyncId,
          ledgerId: ledgerId,
          action: 'upsert',
          pushedAt: d.Value(now),
        ));
    logger.debug('ChangeTracker',
        'pulled-from-server marker: $entityType($entitySyncId)');
  }

  /// Get all unpushed changes
  Future<List<LocalChange>> getUnpushedChanges() async {
    return await (db.select(db.localChanges)
          ..where((c) => c.pushedAt.isNull())
          ..orderBy([(c) => d.OrderingTerm.asc(c.id)]))
        .get();
  }

  /// Get unpushed changes for the specified ledger
  Future<List<LocalChange>> getUnpushedChangesForLedger(int ledgerId) async {
    return await (db.select(db.localChanges)
          ..where((c) => c.pushedAt.isNull() & c.ledgerId.equals(ledgerId))
          ..orderBy([(c) => d.OrderingTerm.asc(c.id)]))
        .get();
  }

  Future<LocalChange?> pendingEntity(String entityType, String syncId) =>
      (db.select(db.localChanges)
            ..where((c) =>
                c.entityType.equals(entityType) &
                c.entitySyncId.equals(syncId) &
                c.pushedAt.isNull())
            ..orderBy([(c) => d.OrderingTerm.desc(c.id)])
            ..limit(1))
          .getSingleOrNull();

  Future<bool> hasPendingEntity(String entityType, String entitySyncId) async =>
      await pendingEntity(entityType, entitySyncId) != null;

  /// Mark changes as pushed
  Future<void> markPushed(List<int> changeIds) async {
    if (changeIds.isEmpty) return;
    final now = DateTime.now();
    await (db.update(db.localChanges)..where((c) => c.id.isIn(changeIds)))
        .write(LocalChangesCompanion(pushedAt: d.Value(now)));
    logger.debug('ChangeTracker', 'Marked ${changeIds.length} changes as pushed');
  }

  /// Clean up pushed old changes (keep last 7 days)
  Future<int> cleanupPushedChanges(
      {Duration retention = const Duration(days: 7)}) async {
    final cutoff = DateTime.now().subtract(retention);
    final count = await (db.delete(db.localChanges)
          ..where((c) =>
              c.pushedAt.isNotNull() & c.pushedAt.isSmallerThanValue(cutoff)))
        .go();
    if (count > 0) {
      logger.info('ChangeTracker', 'Cleaned up $count pushed old changes');
    }
    return count;
  }

  /// Get unpushed change count
  Future<int> getUnpushedCount() async {
    final result = await (db.select(db.localChanges)
          ..where((c) => c.pushedAt.isNull()))
        .get();
    return result.length;
  }
}
