import 'package:drift/drift.dart' as drift;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../data/db.dart';
import '../system/logger_service.dart';

class SupabaseSyncResult {
  const SupabaseSyncResult({
    required this.pulledLedgers,
    required this.pulledCategories,
    required this.pulledAccounts,
    required this.pulledTransactions,
    required this.pushedTransactions,
  });

  final int pulledLedgers;
  final int pulledCategories;
  final int pulledAccounts;
  final int pulledTransactions;
  final int pushedTransactions;

  int get totalPulled =>
      pulledLedgers + pulledCategories + pulledAccounts + pulledTransactions;
}

/// Idempotent, paginated PostgreSQL sync between local Drift SQLite and
/// Supabase (`ledgers`, `categories`, `accounts`, `transactions`).
class SupabaseDataSyncService {
  SupabaseDataSyncService({
    required this.db,
    required this.client,
  });

  final BeeDatabase db;
  final SupabaseClient client;
  static const int _pageSize = 500;
  static const _uuid = Uuid();
  static Future<SupabaseSyncResult>? _inFlightSync;

  Future<List<Map<String, dynamic>>> _fetchAllPaged(
    String table, {
    String orderBy = 'created_at',
  }) async {
    final all = <Map<String, dynamic>>[];
    var offset = 0;
    while (true) {
      final rows = await client
          .from(table)
          .select()
          .order(orderBy, ascending: true)
          .range(offset, offset + _pageSize - 1);
      final batch = (rows as List).cast<Map<String, dynamic>>();
      all.addAll(batch);
      if (batch.length < _pageSize) break;
      offset += _pageSize;
    }
    return all;
  }

  String _syncKey(Map<String, dynamic> row) {
    final syncId = (row['sync_id'] as String?)?.trim();
    if (syncId != null && syncId.isNotEmpty) return syncId;
    return row['id'].toString();
  }

  Future<SupabaseSyncResult> syncAll({bool Function()? isCancelled}) {
    final active = _inFlightSync;
    if (active != null) return active;
    final future = _syncAllInternal(isCancelled: isCancelled).whenComplete(() {
      _inFlightSync = null;
    });
    _inFlightSync = future;
    return future;
  }

  /// Translates low-level Supabase/network errors into safe plain-English copy
  /// without leaking raw PostgrestException payloads to end users.
  static String friendlyError(Object error) {
    if (error is PostgrestException) {
      if (error.code == '42501') {
        return 'Your session could not be verified for cloud sync. Please sign in again and retry.';
      }
      if (error.code == 'PGRST301' || error.code == '401') {
        return 'Your session expired. Please sign in again to sync.';
      }
      return 'Cloud sync failed (code ${error.code ?? 'unknown'}). Please try again.';
    }
    final msg = error.toString().toLowerCase();
    if (msg.contains('not signed in') || msg.contains('session')) {
      return 'Please sign in again to sync your data.';
    }
    if (msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network')) {
      return 'No internet connection. Your changes are saved on this device and will sync later.';
    }
    if (msg.contains('timeout')) {
      return 'Cloud sync timed out. Please try again.';
    }
    return 'Cloud sync failed. Please try again.';
  }

  Future<SupabaseSyncResult> _syncAllInternal({
    bool Function()? isCancelled,
  }) async {
    if (isCancelled?.call() == true) {
      throw StateError('Sync cancelled due to session change');
    }
    final session = client.auth.currentSession;
    final user = client.auth.currentUser;
    if (session == null || user == null) {
      throw StateError('Not signed in to Supabase');
    }
    if (session.isExpired) {
      await client.auth.refreshSession();
    }
    final expectedUserId = client.auth.currentUser?.id ?? user.id;

    // 0. Flush pending local delete tombstones to Supabase BEFORE pulling, so
    // deleted rows are marked is_deleted=true remotely and never resurrected.
    final pendingTombstones = await db.select(db.syncTombstones).get();
    final remainingTombstoneKeys = <String>{};
    if (pendingTombstones.isNotEmpty) {
      for (final tomb in pendingTombstones) {
        final key = tomb.entitySyncId.trim();
        if (key.isEmpty) continue;
        final (table, ownerCol) = switch (tomb.entityType) {
          'ledger' => ('ledgers', 'owner_id'),
          'category' => ('categories', 'user_id'),
          'account' => ('accounts', 'user_id'),
          'transaction' => ('transactions', 'user_id'),
          _ => ('', ''),
        };
        if (table.isEmpty) continue;
        try {
          final updated = await client
              .from(table)
              .update({'is_deleted': true})
              .eq(ownerCol, expectedUserId)
              .eq('sync_id', key)
              .select('id');
          if ((updated as List).isEmpty &&
              RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$')
                  .hasMatch(key)) {
            await client
                .from(table)
                .update({'is_deleted': true})
                .eq(ownerCol, expectedUserId)
                .eq('id', key);
          }
          await (db.delete(db.syncTombstones)
                ..where((t) =>
                    t.entityType.equals(tomb.entityType) &
                    t.entitySyncId.equals(tomb.entitySyncId)))
              .go();
        } catch (e, st) {
          // Keep tombstone so the pull step refuses to resurrect this row and
          // the next sync retries the remote delete.
          remainingTombstoneKeys.add('${tomb.entityType}::$key');
          logger.warning(
            'SupabaseSync',
            'Failed to push delete tombstone (${tomb.entityType}) — will retry',
            st,
          );
        }
      }
    }

    // 1. Pull remote state (paginated, no 1000-row truncation).
    final remoteLedgers = await _fetchAllPaged('ledgers');
    final remoteCategories = await _fetchAllPaged('categories');
    final remoteAccounts = await _fetchAllPaged('accounts');
    final remoteTransactions = await _fetchAllPaged(
      'transactions',
      orderBy: 'occurred_at',
    );

    if (isCancelled?.call() == true ||
        client.auth.currentUser?.id != expectedUserId) {
      throw StateError('Sync aborted: session changed before applying');
    }

    var pulledLedgers = 0;
    var pulledCategories = 0;
    var pulledAccounts = 0;
    var pulledTransactions = 0;

    final ledgerUuidToLocalId = <String, int>{};
    final categoryUuidToLocalId = <String, int>{};
    final accountUuidToLocalId = <String, int>{};

    await db.transaction(() async {
      // --- Ledgers ---
      final localLedgers = await db.select(db.ledgers).get();
      final localBySync = <String, Ledger>{
        for (final l in localLedgers)
          if ((l.syncId ?? '').isNotEmpty) l.syncId!: l,
      };

      for (final r in remoteLedgers) {
        final remoteUuid = r['id'].toString();
        final sKey = _syncKey(r);
        final isDeleted = r['is_deleted'] == true;
        final name = (r['name'] as String?)?.trim() ?? 'Default Ledger';
        final currency = (r['currency'] as String?)?.trim() ?? 'INR';

        var existing = localBySync[sKey] ?? localBySync[remoteUuid];
        if (existing == null &&
            localLedgers.length == 1 &&
            (localLedgers.first.syncId == null ||
                localLedgers.first.syncId!.isEmpty)) {
          existing = localLedgers.first;
        } else if (existing == null) {
          for (final l in localLedgers) {
            if (l.name.trim().toLowerCase() == name.toLowerCase()) {
              existing = l;
              break;
            }
          }
        }

        if (isDeleted ||
            remainingTombstoneKeys.contains('ledger::$sKey') ||
            remainingTombstoneKeys.contains('ledger::$remoteUuid')) {
          if (existing != null) {
            await (db.delete(db.ledgers)
                  ..where((t) => t.id.equals(existing!.id)))
                .go();
          }
          continue;
        }

        if (existing != null) {
          await (db.update(db.ledgers)..where((t) => t.id.equals(existing!.id)))
              .write(LedgersCompanion(
            name: drift.Value(name),
            currency: drift.Value(currency),
            syncId: drift.Value(sKey),
          ));
          ledgerUuidToLocalId[remoteUuid] = existing.id;
        } else {
          final id = await db.into(db.ledgers).insert(
                LedgersCompanion.insert(
                  name: name,
                  currency: drift.Value(currency),
                  syncId: drift.Value(sKey),
                ),
              );
          ledgerUuidToLocalId[remoteUuid] = id;
          pulledLedgers++;
        }
      }

      // --- Categories ---
      final localCategories = await db.select(db.categories).get();
      final localCatBySync = <String, Category>{
        for (final c in localCategories)
          if ((c.syncId ?? '').isNotEmpty) c.syncId!: c,
      };
      final localCatByNameKind = <String, Category>{
        for (final c in localCategories)
          '${c.kind.toLowerCase()}::${c.name.trim().toLowerCase()}': c,
      };

      for (final r in remoteCategories) {
        final remoteUuid = r['id'].toString();
        final sKey = _syncKey(r);
        final isDeleted = r['is_deleted'] == true;
        final name = (r['name'] as String?)?.trim() ?? 'Other';
        final kind = (r['kind'] as String?)?.trim() ?? 'expense';
        final icon = (r['icon'] as String?)?.trim();
        final sortOrder = (r['sort_order'] as num?)?.toInt() ?? 0;

        final existing = localCatBySync[sKey] ??
            localCatBySync[remoteUuid] ??
            localCatByNameKind['${kind.toLowerCase()}::${name.toLowerCase()}'];

        if (isDeleted ||
            remainingTombstoneKeys.contains('category::$sKey') ||
            remainingTombstoneKeys.contains('category::$remoteUuid')) {
          if (existing != null) {
            await (db.delete(db.categories)
                  ..where((t) => t.id.equals(existing.id)))
                .go();
          }
          continue;
        }

        if (existing != null) {
          await (db.update(db.categories)
                ..where((t) => t.id.equals(existing.id)))
              .write(CategoriesCompanion(
            name: drift.Value(name),
            kind: drift.Value(kind),
            icon: drift.Value(icon ?? existing.icon),
            sortOrder: drift.Value(sortOrder),
            syncId: drift.Value(sKey),
          ));
          categoryUuidToLocalId[remoteUuid] = existing.id;
        } else {
          final id = await db.into(db.categories).insert(
                CategoriesCompanion.insert(
                  name: name,
                  kind: kind,
                  icon: drift.Value(icon),
                  sortOrder: drift.Value(sortOrder),
                  syncId: drift.Value(sKey),
                ),
              );
          categoryUuidToLocalId[remoteUuid] = id;
          pulledCategories++;
        }
      }

      // --- Accounts ---
      final localAccounts = await db.select(db.accounts).get();
      final localAccBySync = <String, Account>{
        for (final a in localAccounts)
          if ((a.syncId ?? '').isNotEmpty) a.syncId!: a,
      };
      final defaultLocalLedgerId =
          localLedgers.isNotEmpty ? localLedgers.first.id : 1;

      for (final r in remoteAccounts) {
        final remoteUuid = r['id'].toString();
        final sKey = _syncKey(r);
        final isDeleted = r['is_deleted'] == true;
        final name = (r['name'] as String?)?.trim() ?? 'Cash';
        final type = (r['type'] as String?)?.trim() ?? 'cash';
        final currency = (r['currency'] as String?)?.trim() ?? 'INR';
        final balance = (r['balance'] as num?)?.toDouble() ?? 0.0;
        final ledgerId = ledgerUuidToLocalId[r['ledger_id']?.toString()] ??
            defaultLocalLedgerId;

        var existing = localAccBySync[sKey] ?? localAccBySync[remoteUuid];
        if (existing == null) {
          for (final a in localAccounts) {
            if (a.ledgerId == ledgerId &&
                a.name.trim().toLowerCase() == name.toLowerCase()) {
              existing = a;
              break;
            }
          }
        }

        if (isDeleted ||
            remainingTombstoneKeys.contains('account::$sKey') ||
            remainingTombstoneKeys.contains('account::$remoteUuid')) {
          if (existing != null) {
            await (db.delete(db.accounts)
                  ..where((t) => t.id.equals(existing!.id)))
                .go();
          }
          continue;
        }

        if (existing != null) {
          await (db.update(db.accounts)..where((t) => t.id.equals(existing!.id)))
              .write(AccountsCompanion(
            ledgerId: drift.Value(ledgerId),
            name: drift.Value(name),
            type: drift.Value(type),
            currency: drift.Value(currency),
            initialBalance: drift.Value(balance),
            syncId: drift.Value(sKey),
          ));
          accountUuidToLocalId[remoteUuid] = existing.id;
        } else {
          final id = await db.into(db.accounts).insert(
                AccountsCompanion.insert(
                  ledgerId: ledgerId,
                  name: name,
                  type: drift.Value(type),
                  currency: drift.Value(currency),
                  initialBalance: drift.Value(balance),
                  syncId: drift.Value(sKey),
                ),
              );
          accountUuidToLocalId[remoteUuid] = id;
          pulledAccounts++;
        }
      }

      // --- Transactions ---
      final localTxs = await db.select(db.transactions).get();
      final localTxBySync = <String, Transaction>{
        for (final tx in localTxs)
          if ((tx.syncId ?? '').isNotEmpty) tx.syncId!: tx,
      };

      for (final r in remoteTransactions) {
        final remoteUuid = r['id'].toString();
        final sKey = _syncKey(r);
        final isDeleted = r['is_deleted'] == true;
        final ledgerId = ledgerUuidToLocalId[r['ledger_id']?.toString()] ??
            defaultLocalLedgerId;
        final type = (r['type'] as String?)?.trim() ?? 'expense';
        final amount = (r['amount'] as num?)?.toDouble() ?? 0.0;
        final currency = (r['currency'] as String?)?.trim() ?? 'INR';
        final note = r['note'] as String?;
        final occurredAtStr = r['occurred_at']?.toString();
        final occurredAt = occurredAtStr != null
            ? DateTime.tryParse(occurredAtStr)?.toLocal() ?? DateTime.now()
            : DateTime.now();
        final catId = categoryUuidToLocalId[r['category_id']?.toString()];
        final accId = accountUuidToLocalId[r['account_id']?.toString()];
        final toAccId =
            accountUuidToLocalId[r['target_account_id']?.toString()];

        final existing = localTxBySync[sKey] ?? localTxBySync[remoteUuid];

        if (isDeleted ||
            remainingTombstoneKeys.contains('transaction::$sKey') ||
            remainingTombstoneKeys.contains('transaction::$remoteUuid')) {
          if (existing != null) {
            await (db.delete(db.transactions)
                  ..where((t) => t.id.equals(existing.id)))
                .go();
          }
          continue;
        }

        if (existing != null) {
          await (db.update(db.transactions)
                ..where((t) => t.id.equals(existing.id)))
              .write(TransactionsCompanion(
            ledgerId: drift.Value(ledgerId),
            type: drift.Value(type),
            amount: drift.Value(amount),
            categoryId: drift.Value(catId),
            accountId: drift.Value(accId),
            toAccountId: drift.Value(toAccId),
            happenedAt: drift.Value(occurredAt),
            note: drift.Value(note),
            currencyCode: drift.Value(currency),
            syncId: drift.Value(sKey),
          ));
        } else {
          await db.into(db.transactions).insert(
                TransactionsCompanion.insert(
                  ledgerId: ledgerId,
                  type: type,
                  amount: amount,
                  categoryId: drift.Value(catId),
                  accountId: drift.Value(accId),
                  toAccountId: drift.Value(toAccId),
                  happenedAt: drift.Value(occurredAt),
                  note: drift.Value(note),
                  currencyCode: drift.Value(currency),
                  syncId: drift.Value(sKey),
                ),
              );
          pulledTransactions++;
        }
      }
    });

    // 2. Push any local-only records that don't yet exist on the server.
    if (isCancelled?.call() == true ||
        client.auth.currentSession == null ||
        client.auth.currentUser?.id != expectedUserId) {
      throw StateError('Sync aborted: session changed before push');
    }
    final pushedTransactions = await _pushMissingLocalRecords(
      userId: expectedUserId,
      remoteLedgers: remoteLedgers,
      remoteCategories: remoteCategories,
      remoteAccounts: remoteAccounts,
      remoteTransactions: remoteTransactions,
    );

    logger.info(
      'SupabaseSync',
      'Sync complete: pulled(L=$pulledLedgers, C=$pulledCategories, A=$pulledAccounts, T=$pulledTransactions), pushed(T=$pushedTransactions)',
    );

    return SupabaseSyncResult(
      pulledLedgers: pulledLedgers,
      pulledCategories: pulledCategories,
      pulledAccounts: pulledAccounts,
      pulledTransactions: pulledTransactions,
      pushedTransactions: pushedTransactions,
    );
  }

  Future<int> _pushMissingLocalRecords({
    required String userId,
    required List<Map<String, dynamic>> remoteLedgers,
    required List<Map<String, dynamic>> remoteCategories,
    required List<Map<String, dynamic>> remoteAccounts,
    required List<Map<String, dynamic>> remoteTransactions,
  }) async {
    final remoteLedgerKeys = <String, String>{};
    final remoteLedgerByName = <String, String>{};
    for (final r in remoteLedgers) {
      final uuid = r['id'].toString();
      remoteLedgerKeys[_syncKey(r)] = uuid;
      remoteLedgerKeys[uuid] = uuid;
      final rName = (r['name'] as String?)?.trim().toLowerCase() ?? '';
      if (rName.isNotEmpty) {
        remoteLedgerByName[rName] = uuid;
      }
    }

    final localLedgers = await db.select(db.ledgers).get();
    final localToRemoteLedgerUuid = <int, String>{};

    for (final l in localLedgers) {
      var syncId = (l.syncId ?? '').trim();
      if (syncId.isEmpty) {
        syncId = _uuid.v4();
        await (db.update(db.ledgers)..where((t) => t.id.equals(l.id)))
            .write(LedgersCompanion(syncId: drift.Value(syncId)));
      }
      final existingUuid = remoteLedgerKeys[syncId] ??
          remoteLedgerByName[l.name.trim().toLowerCase()];
      if (existingUuid != null) {
        localToRemoteLedgerUuid[l.id] = existingUuid;
      } else if ((l.ownerUserId ?? '').isNotEmpty && l.ownerUserId != userId) {
        // Never attempt to upsert a ledger owned by another user (triggers RLS 42501).
        logger.warning(
          'SupabaseSync',
          'Skipping ledger push owned by a different account (localId=${l.id})',
        );
      } else {
        try {
          final inserted = await client
              .from('ledgers')
              .upsert({
                'owner_id': userId,
                'name':
                    l.name.trim().isEmpty ? 'Default Ledger' : l.name.trim(),
                'currency':
                    l.currency.trim().isEmpty ? 'INR' : l.currency.trim(),
                'sync_id': syncId,
              }, onConflict: 'owner_id,sync_id')
              .select('id')
              .single();
          localToRemoteLedgerUuid[l.id] = inserted['id'].toString();
        } on PostgrestException catch (e, st) {
          if (e.code == '42501' || e.code == 'PGRST301') {
            logger.warning(
              'SupabaseSync',
              'Ledger upsert denied (code=${e.code}); refreshing session and retrying once',
              st,
            );
            await client.auth.refreshSession();
            final refreshedUid = client.auth.currentUser?.id;
            if (refreshedUid == null) rethrow;
            final inserted = await client
                .from('ledgers')
                .upsert({
                  'owner_id': refreshedUid,
                  'name':
                      l.name.trim().isEmpty ? 'Default Ledger' : l.name.trim(),
                  'currency':
                      l.currency.trim().isEmpty ? 'INR' : l.currency.trim(),
                  'sync_id': syncId,
                }, onConflict: 'owner_id,sync_id')
                .select('id')
                .single();
            localToRemoteLedgerUuid[l.id] = inserted['id'].toString();
          } else {
            rethrow;
          }
        }
      }
    }

    final remoteCatKeys = <String, String>{};
    for (final r in remoteCategories) {
      remoteCatKeys[_syncKey(r)] = r['id'].toString();
      remoteCatKeys[r['id'].toString()] = r['id'].toString();
    }
    final localCats = await db.select(db.categories).get();
    final localToRemoteCatUuid = <int, String>{};
    final catBatch = <Map<String, dynamic>>[];

    for (final c in localCats) {
      var syncId = (c.syncId ?? '').trim();
      if (syncId.isEmpty) {
        syncId = _uuid.v4();
        await (db.update(db.categories)..where((t) => t.id.equals(c.id)))
            .write(CategoriesCompanion(syncId: drift.Value(syncId)));
      }
      final existingUuid = remoteCatKeys[syncId];
      if (existingUuid != null) {
        localToRemoteCatUuid[c.id] = existingUuid;
      } else {
        catBatch.add({
          'user_id': userId,
          'name': c.name.trim().isEmpty ? 'Other' : c.name.trim(),
          'kind': c.kind,
          'icon': c.icon,
          'sort_order': c.sortOrder,
          'sync_id': syncId,
        });
      }
    }

    if (catBatch.isNotEmpty) {
      final rows = await client
          .from('categories')
          .upsert(catBatch, onConflict: 'user_id,sync_id')
          .select('id, sync_id');
      final syncToCatId = <String, int>{
        for (final c in localCats)
          if ((c.syncId ?? '').isNotEmpty) c.syncId!: c.id,
      };
      for (final r in (rows as List).cast<Map<String, dynamic>>()) {
        final sId = r['sync_id'] as String?;
        if (sId != null && syncToCatId.containsKey(sId)) {
          localToRemoteCatUuid[syncToCatId[sId]!] = r['id'].toString();
        }
      }
    }

    final remoteAccKeys = <String, String>{};
    for (final r in remoteAccounts) {
      remoteAccKeys[_syncKey(r)] = r['id'].toString();
      remoteAccKeys[r['id'].toString()] = r['id'].toString();
    }
    final localAccs = await db.select(db.accounts).get();
    final localToRemoteAccUuid = <int, String>{};
    final accBatch = <Map<String, dynamic>>[];

    for (final a in localAccs) {
      var syncId = (a.syncId ?? '').trim();
      if (syncId.isEmpty) {
        syncId = _uuid.v4();
        await (db.update(db.accounts)..where((t) => t.id.equals(a.id)))
            .write(AccountsCompanion(syncId: drift.Value(syncId)));
      }
      final existingUuid = remoteAccKeys[syncId];
      if (existingUuid != null) {
        localToRemoteAccUuid[a.id] = existingUuid;
      } else {
        final remoteLedgerUuid = localToRemoteLedgerUuid[a.ledgerId];
        if (remoteLedgerUuid == null) continue;
        const allowedTypes = {
          'cash',
          'bank',
          'credit',
          'ewallet',
          'investment',
          'other',
        };
        final safeType = allowedTypes.contains(a.type) ? a.type : 'other';
        accBatch.add({
          'user_id': userId,
          'ledger_id': remoteLedgerUuid,
          'name': a.name.trim().isEmpty ? 'Cash' : a.name.trim(),
          'type': safeType,
          'balance': a.initialBalance,
          'currency': a.currency.trim().isEmpty ? 'INR' : a.currency.trim(),
          'sync_id': syncId,
        });
      }
    }

    if (accBatch.isNotEmpty) {
      final rows = await client
          .from('accounts')
          .upsert(accBatch, onConflict: 'user_id,sync_id')
          .select('id, sync_id');
      final syncToAccId = <String, int>{
        for (final a in localAccs)
          if ((a.syncId ?? '').isNotEmpty) a.syncId!: a.id,
      };
      for (final r in (rows as List).cast<Map<String, dynamic>>()) {
        final sId = r['sync_id'] as String?;
        if (sId != null && syncToAccId.containsKey(sId)) {
          localToRemoteAccUuid[syncToAccId[sId]!] = r['id'].toString();
        }
      }
    }

    final remoteTxKeys = <String>{
      for (final r in remoteTransactions) ...[
        _syncKey(r),
        r['id'].toString(),
      ],
    };

    final localTxs = await db.select(db.transactions).get();
    final txPayloads = <Map<String, dynamic>>[];

    for (final tx in localTxs) {
      var syncId = (tx.syncId ?? '').trim();
      if (syncId.isEmpty) {
        syncId = _uuid.v4();
        await (db.update(db.transactions)..where((t) => t.id.equals(tx.id)))
            .write(TransactionsCompanion(syncId: drift.Value(syncId)));
      }
      if (remoteTxKeys.contains(syncId)) continue;

      final remoteLedgerUuid = localToRemoteLedgerUuid[tx.ledgerId];
      if (remoteLedgerUuid == null) continue;

      txPayloads.add({
        'user_id': userId,
        'ledger_id': remoteLedgerUuid,
        'account_id':
            tx.accountId != null ? localToRemoteAccUuid[tx.accountId!] : null,
        'target_account_id': tx.toAccountId != null
            ? localToRemoteAccUuid[tx.toAccountId!]
            : null,
        'category_id':
            tx.categoryId != null ? localToRemoteCatUuid[tx.categoryId!] : null,
        'type': tx.type,
        'amount': tx.amount,
        'currency': (tx.currencyCode ?? 'INR').trim().isEmpty
            ? 'INR'
            : tx.currencyCode!.trim(),
        'note': tx.note,
        'occurred_at': tx.happenedAt.toUtc().toIso8601String(),
        'sync_id': syncId,
      });
    }

    var pushed = 0;
    const chunkSize = 200;
    for (var i = 0; i < txPayloads.length; i += chunkSize) {
      final chunk = txPayloads.sublist(
        i,
        i + chunkSize > txPayloads.length ? txPayloads.length : i + chunkSize,
      );
      await client
          .from('transactions')
          .upsert(chunk, onConflict: 'user_id,sync_id');
      pushed += chunk.length;
    }

    return pushed;
  }
}
