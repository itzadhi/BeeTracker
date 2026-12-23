import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../../core/env/app_env.dart';
import '../../../core/storage/user_database.dart';
import '../../../core/utils/app_logger.dart';

/// Per-user, session-scoped sync service. Every async step verifies that
/// [sessionEpoch] and [userId] still match before touching local or remote state.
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

  Future<int> pendingQueueCount(String userId) async {
    final db = dbManager.requireOpenDb(userId);
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM sync_queue WHERE user_id = ?',
      [userId],
    );
    final count = rows.first['cnt'];
    return count is int ? count : 0;
  }

  Future<void> enqueueMutation({
    required String userId,
    required String entityType,
    required String entityId,
    required String operation,
    required Map<String, dynamic> payload,
  }) async {
    final db = dbManager.requireOpenDb(userId);
    await db.insert('sync_queue', {
      'user_id': userId,
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'payload_json': jsonEncode(payload),
      'attempts': 0,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Ensures a newly signed-in user has at least one personal ledger & starter
  /// categories, pulls remote records, and flushes pending offline mutations.
  Future<void> syncAll({
    required String userId,
    required int sessionEpoch,
  }) async {
    if (!isSessionValid(sessionEpoch, userId)) return;

    final session = client.auth.currentSession;
    if (session == null || client.auth.currentUser?.id != userId) {
      throw StateError('No active authenticated session for sync.');
    }
    if (session.isExpired) {
      await client.auth.refreshSession().timeout(const Duration(seconds: 6));
    }

    final db = await dbManager.openForUser(userId);
    if (!isSessionValid(sessionEpoch, userId)) return;

    await _flushQueue(db: db, userId: userId, sessionEpoch: sessionEpoch);
    if (!isSessionValid(sessionEpoch, userId)) return;

    await _pullLedgersAndCore(
      db: db,
      userId: userId,
      sessionEpoch: sessionEpoch,
    );
    if (!isSessionValid(sessionEpoch, userId)) return;

    await _ensureDefaultLedgerAndCategories(
      db: db,
      userId: userId,
      sessionEpoch: sessionEpoch,
    );
  }

  Future<void> _flushQueue({
    required Database db,
    required String userId,
    required int sessionEpoch,
  }) async {
    final queued = await db.query(
      'sync_queue',
      where: 'user_id = ?',
      whereArgs: [userId],
      orderBy: 'id ASC',
      limit: 100,
    );

    for (final item in queued) {
      if (!isSessionValid(sessionEpoch, userId)) return;
      final queueId = item['id'] as int;
      final entityType = item['entity_type'] as String;
      final payload =
          jsonDecode(item['payload_json'] as String) as Map<String, dynamic>;

      try {
        await _pushSingleEntity(entityType, payload);
        await db.delete('sync_queue', where: 'id = ?', whereArgs: [queueId]);
      } catch (e) {
        AppLogger.warning('SyncEngine', 'Queue item $queueId failed: $e');
        await db.update(
          'sync_queue',
          {
            'attempts': (item['attempts'] as int) + 1,
            'last_error': e.toString(),
          },
          where: 'id = ?',
          whereArgs: [queueId],
        );
        rethrow;
      }
    }
  }

  Future<void> _pushSingleEntity(
    String entityType,
    Map<String, dynamic> payload,
  ) async {
    switch (entityType) {
      case 'ledger':
        await client
            .from('ledgers')
            .upsert(payload)
            .timeout(const Duration(seconds: 6));
      case 'account':
        await client
            .from('accounts')
            .upsert(payload)
            .timeout(const Duration(seconds: 6));
      case 'category':
        await client
            .from('categories')
            .upsert(payload)
            .timeout(const Duration(seconds: 6));
      case 'transaction':
        await client
            .from('transactions')
            .upsert(payload)
            .timeout(const Duration(seconds: 6));
      case 'budget':
        await client
            .from('budgets')
            .upsert(payload)
            .timeout(const Duration(seconds: 6));
      case 'tag':
        await client
            .from('tags')
            .upsert(payload)
            .timeout(const Duration(seconds: 6));
      case 'recurring':
        await client
            .from('recurring_transactions')
            .upsert(payload)
            .timeout(const Duration(seconds: 6));
      default:
        throw ArgumentError('Unsupported sync entity: $entityType');
    }
  }

  Future<void> _pullLedgersAndCore({
    required Database db,
    required String userId,
    required int sessionEpoch,
  }) async {
    final ledgers = await client
        .from('ledgers')
        .select(
          'id, owner_id, name, currency, icon, is_shared, is_deleted, created_at, updated_at',
        )
        .eq('is_deleted', false)
        .order('created_at', ascending: true)
        .limit(100)
        .timeout(const Duration(seconds: 8));

    if (!isSessionValid(sessionEpoch, userId)) return;

    final accounts = await client
        .from('accounts')
        .select(
          'id, user_id, ledger_id, name, type, balance, currency, include_in_net_worth, sort_order, is_deleted, created_at, updated_at',
        )
        .eq('is_deleted', false)
        .limit(200)
        .timeout(const Duration(seconds: 8));

    final categories = await client
        .from('categories')
        .select(
          'id, user_id, ledger_id, name, kind, icon, color, sort_order, is_deleted, created_at, updated_at',
        )
        .eq('is_deleted', false)
        .limit(300)
        .timeout(const Duration(seconds: 8));

    final transactions = await client
        .from('transactions')
        .select(
          'id, user_id, ledger_id, account_id, target_account_id, category_id, type, amount, currency, note, occurred_at, is_deleted, created_at, updated_at',
        )
        .eq('is_deleted', false)
        .order('occurred_at', ascending: false)
        .limit(1000)
        .timeout(const Duration(seconds: 10));

    final budgets = await client
        .from('budgets')
        .select(
          'id, user_id, ledger_id, category_id, period, amount, is_deleted, created_at, updated_at',
        )
        .eq('is_deleted', false)
        .limit(100)
        .timeout(const Duration(seconds: 8));

    if (!isSessionValid(sessionEpoch, userId)) return;

    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final row in ledgers) {
        batch.insert('ledgers', {
          'id': row['id'],
          'user_id': row['owner_id'],
          'name': row['name'],
          'currency': row['currency'] ?? 'INR',
          'icon': row['icon'],
          'is_shared': (row['is_shared'] == true) ? 1 : 0,
          'is_deleted': 0,
          'created_at': row['created_at'],
          'updated_at': row['updated_at'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in accounts) {
        batch.insert('accounts', {
          'id': row['id'],
          'user_id': row['user_id'],
          'ledger_id': row['ledger_id'],
          'name': row['name'],
          'type': row['type'],
          'balance': (row['balance'] as num).toDouble(),
          'currency': row['currency'] ?? 'INR',
          'include_in_net_worth': (row['include_in_net_worth'] == true) ? 1 : 0,
          'sort_order': row['sort_order'] ?? 0,
          'is_deleted': 0,
          'created_at': row['created_at'],
          'updated_at': row['updated_at'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in categories) {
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
      for (final row in transactions) {
        batch.insert('transactions', {
          'id': row['id'],
          'user_id': row['user_id'],
          'ledger_id': row['ledger_id'],
          'account_id': row['account_id'],
          'target_account_id': row['target_account_id'],
          'category_id': row['category_id'],
          'type': row['type'],
          'amount': (row['amount'] as num).toDouble(),
          'currency': row['currency'] ?? 'INR',
          'note': row['note'],
          'occurred_at': row['occurred_at'],
          'is_deleted': 0,
          'created_at': row['created_at'],
          'updated_at': row['updated_at'],
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in budgets) {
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
      'created_at': now,
      'updated_at': now,
    };
    await client
        .from('ledgers')
        .upsert(ledgerPayload)
        .timeout(const Duration(seconds: 6));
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
      catRows.add({
        'id': _uuid.v4(),
        'user_id': userId,
        'ledger_id': ledgerId,
        'name': name,
        'kind': kind,
        'icon': icon,
        'sort_order': i,
        'is_deleted': false,
        'created_at': now,
        'updated_at': now,
      });
    }
    await client
        .from('categories')
        .upsert(catRows)
        .timeout(const Duration(seconds: 6));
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
}
