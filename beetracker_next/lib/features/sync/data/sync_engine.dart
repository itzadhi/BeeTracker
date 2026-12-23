import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/env/app_env.dart';
import '../../../core/storage/user_database.dart';
import '../../../core/utils/app_logger.dart';

/// Per-user, session-scoped sync engine.
/// Conflict rule: Last-Write-Wins (LWW) using UTC `updated_at`, while any row
/// with a pending local mutation in `sync_queue` is protected until pushed.
final class SyncEngine {
  SyncEngine({
    required this.client,
    required this.dbManager,
    required this.env,
    required this.isSessionValid,
  });

  final SupabaseClient client;
  final UserDatabaseManager dbManager;
  final AppEnv env;
  final bool Function(int epoch, String userId) isSessionValid;

  static const Uuid _uuid = Uuid();
  static const int _pageSize = 500;
  static const int _pushBatchSize = 50;
  static const List<String> _pushOrder = <String>[
    'ledger',
    'account',
    'category',
    'tag',
    'transaction',
    'budget',
    'recurring',
  ];

  Future<int> pendingQueueCount(String userId) async {
    final db = dbManager.requireOpenDb(userId);
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM sync_queue WHERE user_id = ?',
      [userId],
    );
    final count = rows.first['cnt'];
    return count is int ? count : 0;
  }

  Future<void> syncAll({
    required String userId,
    required int sessionEpoch,
  }) async {
    if (!isSessionValid(sessionEpoch, userId)) return;

    final session = client.auth.currentSession;
    if (session == null || client.auth.currentUser?.id != userId) {
      throw StateError('Please sign in again to sync your data.');
    }
    if (session.isExpired) {
      await _withRetry(
        () => client.auth.refreshSession().timeout(const Duration(seconds: 6)),
      );
    }

    final db = await dbManager.openForUser(userId);
    if (!isSessionValid(sessionEpoch, userId)) return;

    await _flushQueueBatched(
      db: db,
      userId: userId,
      sessionEpoch: sessionEpoch,
    );
    if (!isSessionValid(sessionEpoch, userId)) return;

    await _pullAllPaginated(db: db, userId: userId, sessionEpoch: sessionEpoch);
    if (!isSessionValid(sessionEpoch, userId)) return;

    await _ensureDefaultLedgerAndCategories(
      db: db,
      userId: userId,
      sessionEpoch: sessionEpoch,
    );
  }

  Future<void> _flushQueueBatched({
    required Database db,
    required String userId,
    required int sessionEpoch,
  }) async {
    final queued = await db.query(
      'sync_queue',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'id ASC',
    );
    if (queued.isEmpty) return;

    final byEntity = <String, List<Map<String, Object?>>>{};
    for (final row in queued) {
      final entityType = row['entity_type'] as String;
      byEntity.putIfAbsent(entityType, () => <Map<String, Object?>>[]).add(row);
    }

    final errors = <String>[];
    for (final entityType in _pushOrder) {
      final items = byEntity[entityType];
      if (items == null || items.isEmpty) continue;

      for (var i = 0; i < items.length; i += _pushBatchSize) {
        if (!isSessionValid(sessionEpoch, userId)) return;
        final chunk = items.sublist(
          i,
          (i + _pushBatchSize).clamp(0, items.length),
        );
        final payloads = chunk
            .map(
              (r) =>
                  jsonDecode(r['payload_json'] as String)
                      as Map<String, dynamic>,
            )
            .toList();
        final queueIds = chunk.map((r) => r['id'] as int).toList();

        try {
          await _withRetry(() => _upsertBatch(entityType, payloads));
          final placeholders = List.filled(queueIds.length, '?').join(',');
          await db.delete(
            'sync_queue',
            where: 'id IN ($placeholders)',
            whereArgs: queueIds,
          );
        } catch (e) {
          AppLogger.warning(
            'SyncEngine',
            'Batch push failed for $entityType (${chunk.length} rows): $e',
          );
          for (final item in chunk) {
            await db.update(
              'sync_queue',
              {
                'attempts': (item['attempts'] as int) + 1,
                'last_error': e.toString(),
              },
              where: 'id = ?',
              whereArgs: [item['id']],
            );
          }
          if (isOfflineError(e)) rethrow;
          errors.add('$entityType: $e');
        }
      }
    }

    if (errors.isNotEmpty) {
      throw StateError(errors.first);
    }
  }

  Future<void> _upsertBatch(
    String entityType,
    List<Map<String, dynamic>> payloads,
  ) async {
    final table = switch (entityType) {
      'ledger' => 'ledgers',
      'account' => 'accounts',
      'category' => 'categories',
      'transaction' => 'transactions',
      'budget' => 'budgets',
      'tag' => 'tags',
      'recurring' => 'recurring_transactions',
      _ => throw ArgumentError('Unsupported sync entity: $entityType'),
    };

    await client
        .from(table)
        .upsert(payloads, onConflict: 'id')
        .timeout(const Duration(seconds: 10));
  }

  Future<List<Map<String, dynamic>>> _fetchPaged(
    String table,
    String columns, {
    String orderBy = 'created_at',
    bool ascending = true,
  }) async {
    final all = <Map<String, dynamic>>[];
    var offset = 0;
    while (true) {
      final rows = await _withRetry(
        () => client
            .from(table)
            .select(columns)
            .eq('is_deleted', false)
            .order(orderBy, ascending: ascending)
            .range(offset, offset + _pageSize - 1)
            .timeout(const Duration(seconds: 10)),
      );
      final batch = (rows as List).cast<Map<String, dynamic>>();
      all.addAll(batch);
      if (batch.length < _pageSize) break;
      offset += _pageSize;
    }
    return all;
  }

  Future<void> _pullAllPaginated({
    required Database db,
    required String userId,
    required int sessionEpoch,
  }) async {
    final ledgers = await _fetchPaged(
      'ledgers',
      'id, owner_id, name, currency, icon, is_shared, is_deleted, created_at, updated_at',
    );
    if (!isSessionValid(sessionEpoch, userId)) return;

    final accounts = await _fetchPaged(
      'accounts',
      'id, user_id, ledger_id, name, type, balance, currency, include_in_net_worth, sort_order, is_deleted, created_at, updated_at',
    );
    final categories = await _fetchPaged(
      'categories',
      'id, user_id, ledger_id, name, kind, icon, color, sort_order, is_deleted, created_at, updated_at',
    );
    final tags = await _fetchPaged(
      'tags',
      'id, user_id, ledger_id, name, color, is_deleted, created_at, updated_at',
    );
    final transactions = await _fetchPaged(
      'transactions',
      'id, user_id, ledger_id, account_id, target_account_id, category_id, type, amount, currency, note, occurred_at, is_deleted, created_at, updated_at',
      orderBy: 'occurred_at',
      ascending: false,
    );
    final budgets = await _fetchPaged(
      'budgets',
      'id, user_id, ledger_id, category_id, period, amount, is_deleted, created_at, updated_at',
    );
    final recurring = await _fetchPaged(
      'recurring_transactions',
      'id, user_id, ledger_id, account_id, category_id, type, amount, note, rrule, next_run_at, enabled, is_deleted, created_at, updated_at',
    );
    if (!isSessionValid(sessionEpoch, userId)) return;

    // Protect rows that still have unsynced local edits in sync_queue.
    final pendingRows = await db.query(
      'sync_queue',
      columns: ['entity_type', 'entity_id'],
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    final pendingKeys = pendingRows
        .map((r) => '${r['entity_type']}:${r['entity_id']}')
        .toSet();

    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final row in ledgers) {
        if (pendingKeys.contains('ledger:${row['id']}')) continue;
        batch.insert('ledgers', {
          'id': row['id'],
          'user_id': row['owner_id'],
          'name': row['name'],
          'currency': 'INR',
          'icon': row['icon'],
          'is_shared': (row['is_shared'] == true) ? 1 : 0,
          'is_deleted': 0,
          'created_at': row['created_at'],
          'updated_at': row['updated_at'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in accounts) {
        if (pendingKeys.contains('account:${row['id']}')) continue;
        batch.insert('accounts', {
          'id': row['id'],
          'user_id': row['user_id'],
          'ledger_id': row['ledger_id'],
          'name': row['name'],
          'type': row['type'],
          'balance': (row['balance'] as num).toDouble(),
          'currency': 'INR',
          'include_in_net_worth': (row['include_in_net_worth'] == true) ? 1 : 0,
          'sort_order': row['sort_order'] ?? 0,
          'is_deleted': 0,
          'created_at': row['created_at'],
          'updated_at': row['updated_at'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in categories) {
        if (pendingKeys.contains('category:${row['id']}')) continue;
        batch.insert('categories', {
          'id': row['id'],
          'user_id': row['user_id'],
          'ledger_id': row['ledger_id'],
          'name': row['name'],
          'kind': row['kind'],
          'icon': row['icon'],
          'color': row['color'],
          'sort_order': row['sort_order'] ?? 0,
          'is_deleted': 0,
          'created_at': row['created_at'],
          'updated_at': row['updated_at'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in tags) {
        if (pendingKeys.contains('tag:${row['id']}')) continue;
        batch.insert('tags', {
          'id': row['id'],
          'user_id': row['user_id'],
          'ledger_id': row['ledger_id'],
          'name': row['name'],
          'color': row['color'],
          'is_deleted': 0,
          'created_at': row['created_at'],
          'updated_at': row['updated_at'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in transactions) {
        if (pendingKeys.contains('transaction:${row['id']}')) continue;
        batch.insert('transactions', {
          'id': row['id'],
          'user_id': row['user_id'],
          'ledger_id': row['ledger_id'],
          'account_id': row['account_id'],
          'target_account_id': row['target_account_id'],
          'category_id': row['category_id'],
          'type': row['type'],
          'amount': (row['amount'] as num).toDouble(),
          'currency': 'INR',
          'note': row['note'],
          'occurred_at': row['occurred_at'],
          'is_deleted': 0,
          'created_at': row['created_at'],
          'updated_at': row['updated_at'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in budgets) {
        if (pendingKeys.contains('budget:${row['id']}')) continue;
        batch.insert('budgets', {
          'id': row['id'],
          'user_id': row['user_id'],
          'ledger_id': row['ledger_id'],
          'category_id': row['category_id'],
          'period': row['period'],
          'amount': (row['amount'] as num).toDouble(),
          'is_deleted': 0,
          'created_at': row['created_at'],
          'updated_at': row['updated_at'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in recurring) {
        if (pendingKeys.contains('recurring:${row['id']}')) continue;
        batch.insert('recurring_transactions', {
          'id': row['id'],
          'user_id': row['user_id'],
          'ledger_id': row['ledger_id'],
          'account_id': row['account_id'],
          'category_id': row['category_id'],
          'type': row['type'],
          'amount': (row['amount'] as num).toDouble(),
          'note': row['note'],
          'rrule': row['rrule'],
          'next_run_at': row['next_run_at'],
          'enabled': (row['enabled'] == true) ? 1 : 0,
          'is_deleted': 0,
          'created_at': row['created_at'],
          'updated_at': row['updated_at'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }

  Future<void> _ensureDefaultLedgerAndCategories({
    required Database db,
    required String userId,
    required int sessionEpoch,
  }) async {
    final existingLedgers = await db.query(
      'ledgers',
      where: 'is_deleted = 0',
      limit: 1,
    );
    if (existingLedgers.isNotEmpty) return;

    final now = DateTime.now().toUtc().toIso8601String();
    final ledgerId = _uuid.v4();
    final ledgerPayload = {
      'id': ledgerId,
      'owner_id': userId,
      'name': 'Personal',
      'currency': 'INR',
      'is_shared': false,
      'is_deleted': false,
      'sync_id': ledgerId,
      'created_at': now,
      'updated_at': now,
    };
    await _withRetry(
      () => client
          .from('ledgers')
          .upsert(ledgerPayload, onConflict: 'id')
          .timeout(const Duration(seconds: 6)),
    );
    if (!isSessionValid(sessionEpoch, userId)) return;

    await db.insert('ledgers', {
      'id': ledgerId,
      'user_id': userId,
      'name': 'Personal',
      'currency': 'INR',
      'is_shared': 0,
      'is_deleted': 0,
      'created_at': now,
      'updated_at': now,
    });

    const defaults = <(String, String, String)>[
      ('Food & Dining', 'expense', 'restaurant'),
      ('Groceries', 'expense', 'shopping_basket'),
      ('Transport', 'expense', 'directions_car'),
      ('Bills & Utilities', 'expense', 'receipt_long'),
      ('Shopping', 'expense', 'shopping_bag'),
      ('Health', 'expense', 'medical_services'),
      ('Salary', 'income', 'payments'),
      ('Freelance', 'income', 'work'),
      ('Investments', 'income', 'trending_up'),
    ];

    final catRows = <Map<String, dynamic>>[];
    for (var i = 0; i < defaults.length; i++) {
      final (name, kind, icon) = defaults[i];
      final catId = _uuid.v4();
      catRows.add({
        'id': catId,
        'user_id': userId,
        'ledger_id': ledgerId,
        'name': name,
        'kind': kind,
        'icon': icon,
        'sort_order': i,
        'is_deleted': false,
        'sync_id': catId,
        'created_at': now,
        'updated_at': now,
      });
    }
    await _withRetry(
      () => client
          .from('categories')
          .upsert(catRows, onConflict: 'id')
          .timeout(const Duration(seconds: 6)),
    );
    if (!isSessionValid(sessionEpoch, userId)) return;

    final batch = db.batch();
    for (final c in catRows) {
      batch.insert('categories', {
        'id': c['id'],
        'user_id': userId,
        'ledger_id': ledgerId,
        'name': c['name'],
        'kind': c['kind'],
        'icon': c['icon'],
        'sort_order': c['sort_order'],
        'is_deleted': 0,
        'created_at': now,
        'updated_at': now,
      });
    }
    await batch.commit(noResult: true);
  }

  Future<int?> checkHeartbeatLatencyMs() async {
    final sw = Stopwatch()..start();
    try {
      final res = await http
          .get(Uri.parse('${env.apiBaseUrl}/api/health'))
          .timeout(const Duration(seconds: 5));
      sw.stop();
      return res.statusCode == 200 ? sw.elapsedMilliseconds : null;
    } catch (e) {
      sw.stop();
      AppLogger.warning('Heartbeat', 'Health ping failed: $e');
      return null;
    }
  }

  static bool isOfflineError(Object error) {
    if (error is SocketException || error is TimeoutException) return true;
    final msg = error.toString().toLowerCase();
    return msg.contains('socketexception') ||
        msg.contains('timed out') ||
        msg.contains('failed host lookup') ||
        msg.contains('network is unreachable');
  }

  static Future<T> _withRetry<T>(Future<T> Function() fn) async {
    const delaysMs = <int>[400, 800, 1600];
    Object? lastError;
    for (var attempt = 0; attempt <= delaysMs.length; attempt++) {
      try {
        return await fn();
      } catch (e) {
        lastError = e;
        if (attempt >= delaysMs.length || !isOfflineError(e)) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: delaysMs[attempt]));
      }
    }
    throw lastError!;
  }
}
