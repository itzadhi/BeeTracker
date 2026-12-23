import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../core/storage/user_database.dart';
import '../../../core/utils/inr_format.dart';
import '../domain/models.dart';

/// Reads and writes user-scoped SQLite rows and enqueues offline mutations
/// tagged with the owning [userId].
final class FinanceRepository {
  FinanceRepository(this._dbManager);

  final UserDatabaseManager _dbManager;
  static const Uuid _uuid = Uuid();

  Future<Database> _db(String userId) => _dbManager.openForUser(userId);

  Future<List<LedgerModel>> fetchLedgers(String userId) async {
    final db = await _db(userId);
    final rows = await db.query(
      'ledgers',
      where: 'is_deleted = 0',
      orderBy: 'created_at ASC',
    );
    return rows
        .map(
          (r) => LedgerModel(
            id: r['id'] as String,
            userId: r['user_id'] as String,
            name: r['name'] as String,
            currency: (r['currency'] as String?) ?? 'INR',
            isShared: (r['is_shared'] as int? ?? 0) == 1,
            monthStartDay: (r['month_start_day'] as int?) ?? 1,
          ),
        )
        .toList();
  }

  Future<List<CategoryModel>> fetchCategories(String userId) async {
    final db = await _db(userId);
    final rows = await db.query(
      'categories',
      where: 'is_deleted = 0',
      orderBy: 'sort_order ASC, name ASC',
    );
    return rows
        .map(
          (r) => CategoryModel(
            id: r['id'] as String,
            name: r['name'] as String,
            kind: _parseTxType(r['kind'] as String),
            icon: r['icon'] as String?,
            sortOrder: (r['sort_order'] as int?) ?? 0,
          ),
        )
        .toList();
  }

  Future<List<AccountModel>> fetchAccounts(
    String userId, {
    String? ledgerId,
  }) async {
    final db = await _db(userId);
    final where = ledgerId == null
        ? 'is_deleted = 0'
        : 'is_deleted = 0 AND ledger_id = ?';
    final args = ledgerId == null ? null : [ledgerId];
    final rows = await db.query(
      'accounts',
      where: where,
      whereArgs: args,
      orderBy: 'sort_order ASC, name ASC',
    );
    return rows
        .map(
          (r) => AccountModel(
            id: r['id'] as String,
            ledgerId: r['ledger_id'] as String,
            name: r['name'] as String,
            type: r['type'] as String,
            balance: (r['balance'] as num).toDouble(),
            includeInNetWorth: (r['include_in_net_worth'] as int? ?? 1) == 1,
            hidden: (r['hidden'] as int? ?? 0) == 1,
          ),
        )
        .toList();
  }

  Future<HomeSummary> fetchHomeSummary({
    required String userId,
    String? ledgerId,
  }) async {
    final db = await _db(userId);
    final ledgerFilter = ledgerId == null ? '' : ' AND t.ledger_id = ?';
    final baseArgs = ledgerId == null ? <Object>[] : <Object>[ledgerId];

    final now = DateTime.now();
    final todayStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).toUtc().toIso8601String();
    final weekStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 6)).toUtc().toIso8601String();
    final monthStart = DateTime(now.year, now.month).toUtc().toIso8601String();

    final aggRows = await db.rawQuery(
      '''
      SELECT
        COALESCE(SUM(CASE WHEN t.type = 'income' THEN t.amount WHEN t.type = 'expense' THEN -t.amount ELSE 0 END), 0) AS net_balance,
        COALESCE(SUM(CASE WHEN t.type = 'expense' AND t.occurred_at >= ? THEN t.amount ELSE 0 END), 0) AS today_expense,
        COALESCE(SUM(CASE WHEN t.type = 'expense' AND t.occurred_at >= ? THEN t.amount ELSE 0 END), 0) AS weekly_expense,
        COALESCE(SUM(CASE WHEN t.type = 'income' AND t.occurred_at >= ? THEN t.amount ELSE 0 END), 0) AS month_income,
        COALESCE(SUM(CASE WHEN t.type = 'expense' AND t.occurred_at >= ? THEN t.amount ELSE 0 END), 0) AS month_expense
      FROM transactions t
      WHERE t.is_deleted = 0 AND t.exclude_from_stats = 0$ledgerFilter
    ''',
      [todayStart, weekStart, monthStart, monthStart, ...baseArgs],
    );

    final agg = aggRows.first;
    final recent = await fetchTransactions(
      userId: userId,
      ledgerId: ledgerId,
      limit: 30,
    );

    return HomeSummary(
      totalBalance: (agg['net_balance'] as num?)?.toDouble() ?? 0,
      todayExpense: (agg['today_expense'] as num?)?.toDouble() ?? 0,
      weeklyExpense: (agg['weekly_expense'] as num?)?.toDouble() ?? 0,
      monthlyIncome: (agg['month_income'] as num?)?.toDouble() ?? 0,
      monthlyExpense: (agg['month_expense'] as num?)?.toDouble() ?? 0,
      recentTransactions: recent,
    );
  }

  Future<List<TransactionModel>> fetchTransactions({
    required String userId,
    String? ledgerId,
    String? query,
    TxType? type,
    int limit = 50,
    int offset = 0,
  }) async {
    final db = await _db(userId);
    final clauses = <String>['t.is_deleted = 0'];
    final args = <Object>[];

    if (ledgerId != null) {
      clauses.add('t.ledger_id = ?');
      args.add(ledgerId);
    }
    if (type != null) {
      clauses.add('t.type = ?');
      args.add(type.name);
    }
    if (query != null && query.trim().isNotEmpty) {
      clauses.add('(LOWER(t.note) LIKE ? OR LOWER(c.name) LIKE ?)');
      final pattern = '%${query.trim().toLowerCase()}%';
      args.addAll([pattern, pattern]);
    }

    args.addAll([limit, offset]);
    final rows = await db.rawQuery('''
      SELECT t.*, c.name AS category_name
      FROM transactions t
      LEFT JOIN categories c ON c.id = t.category_id
      WHERE ${clauses.join(' AND ')}
      ORDER BY t.occurred_at DESC
      LIMIT ? OFFSET ?
    ''', args);

    return rows
        .map(
          (r) => TransactionModel(
            id: r['id'] as String,
            ledgerId: r['ledger_id'] as String,
            type: _parseTxType(r['type'] as String),
            amount: (r['amount'] as num).toDouble(),
            occurredAt: DateTime.parse(r['occurred_at'] as String).toLocal(),
            accountId: r['account_id'] as String?,
            targetAccountId: r['target_account_id'] as String?,
            categoryId: r['category_id'] as String?,
            categoryName: r['category_name'] as String?,
            note: r['note'] as String?,
            excludeFromStats: (r['exclude_from_stats'] as int? ?? 0) == 1,
            excludeFromBudget: (r['exclude_from_budget'] as int? ?? 0) == 1,
          ),
        )
        .toList();
  }

  Future<TransactionModel> saveTransaction({
    required String userId,
    required String ledgerId,
    required TxType type,
    required double amount,
    required DateTime occurredAt,
    String? existingId,
    String? categoryId,
    String? accountId,
    String? targetAccountId,
    String? note,
  }) async {
    final db = await _db(userId);
    final id = existingId ?? _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final occurredIso = occurredAt.toUtc().toIso8601String();

    final localRow = {
      'id': id,
      'user_id': userId,
      'ledger_id': ledgerId,
      'account_id': accountId,
      'target_account_id': targetAccountId,
      'category_id': categoryId,
      'type': type.name,
      'amount': amount,
      'currency': 'INR',
      'note': note?.trim().isEmpty ?? true ? null : note!.trim(),
      'occurred_at': occurredIso,
      'exclude_from_stats': 0,
      'exclude_from_budget': 0,
      'is_deleted': 0,
      'created_at': nowIso,
      'updated_at': nowIso,
    };

    final remotePayload = {
      'id': id,
      'user_id': userId,
      'ledger_id': ledgerId,
      'account_id': accountId,
      'target_account_id': targetAccountId,
      'category_id': categoryId,
      'type': type.name,
      'amount': amount,
      'currency': 'INR',
      'note': localRow['note'],
      'occurred_at': occurredIso,
      'is_deleted': false,
      'sync_id': id,
      'updated_at': nowIso,
    };

    await db.transaction((txn) async {
      await txn.insert(
        'transactions',
        localRow,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.insert('sync_queue', {
        'user_id': userId,
        'entity_type': 'transaction',
        'entity_id': id,
        'operation': 'upsert',
        'payload_json': jsonEncode(remotePayload),
        'attempts': 0,
        'created_at': nowIso,
      });
    });

    return TransactionModel(
      id: id,
      ledgerId: ledgerId,
      type: type,
      amount: amount,
      occurredAt: occurredAt,
      accountId: accountId,
      targetAccountId: targetAccountId,
      categoryId: categoryId,
      note: localRow['note'] as String?,
    );
  }

  Future<void> deleteTransaction({
    required String userId,
    required String transactionId,
  }) async {
    final db = await _db(userId);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.update(
        'transactions',
        {'is_deleted': 1, 'updated_at': nowIso},
        where: 'id = ? AND user_id = ?',
        whereArgs: [transactionId, userId],
      );
      await txn.insert('sync_queue', {
        'user_id': userId,
        'entity_type': 'transaction',
        'entity_id': transactionId,
        'operation': 'delete',
        'payload_json': jsonEncode({
          'id': transactionId,
          'user_id': userId,
          'is_deleted': true,
          'updated_at': nowIso,
        }),
        'attempts': 0,
        'created_at': nowIso,
      });
    });
  }

  Future<void> createAccount({
    required String userId,
    required String ledgerId,
    required String name,
    required String type,
    required double openingBalance,
  }) async {
    final db = await _db(userId);
    final id = _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final cleanBalance = InrFormat.toPaise(openingBalance) / 100.0;
    await db.transaction((txn) async {
      await txn.insert('accounts', {
        'id': id,
        'user_id': userId,
        'ledger_id': ledgerId,
        'name': name.trim(),
        'type': type,
        'balance': cleanBalance,
        'currency': 'INR',
        'include_in_net_worth': 1,
        'hidden': 0,
        'sort_order': 0,
        'is_deleted': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      await txn.insert('sync_queue', {
        'user_id': userId,
        'entity_type': 'account',
        'entity_id': id,
        'operation': 'upsert',
        'payload_json': jsonEncode({
          'id': id,
          'user_id': userId,
          'ledger_id': ledgerId,
          'name': name.trim(),
          'type': type,
          'balance': cleanBalance,
          'currency': 'INR',
          'include_in_net_worth': true,
          'sort_order': 0,
          'is_deleted': false,
          'sync_id': id,
          'created_at': nowIso,
          'updated_at': nowIso,
        }),
        'attempts': 0,
        'created_at': nowIso,
      });
    });
  }

  Future<void> createLedger({
    required String userId,
    required String name,
  }) async {
    final db = await _db(userId);
    final id = _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.insert('ledgers', {
        'id': id,
        'user_id': userId,
        'name': name.trim(),
        'currency': 'INR',
        'is_shared': 0,
        'is_deleted': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      await txn.insert('sync_queue', {
        'user_id': userId,
        'entity_type': 'ledger',
        'entity_id': id,
        'operation': 'upsert',
        'payload_json': jsonEncode({
          'id': id,
          'owner_id': userId,
          'name': name.trim(),
          'currency': 'INR',
          'is_shared': false,
          'is_deleted': false,
          'sync_id': id,
          'created_at': nowIso,
          'updated_at': nowIso,
        }),
        'attempts': 0,
        'created_at': nowIso,
      });
    });
  }

  Future<List<BudgetModel>> fetchBudgets(String userId, String ledgerId) async {
    final db = await _db(userId);
    final rows = await db.query(
      'budgets',
      where: 'is_deleted = 0 AND ledger_id = ?',
      whereArgs: [ledgerId],
    );
    return rows
        .map(
          (r) => BudgetModel(
            id: r['id'] as String,
            ledgerId: r['ledger_id'] as String,
            period: r['period'] as String,
            amount: (r['amount'] as num).toDouble(),
            categoryId: r['category_id'] as String?,
          ),
        )
        .toList();
  }

  Future<void> saveBudget({
    required String userId,
    required String ledgerId,
    required String period,
    required double amount,
  }) async {
    final db = await _db(userId);
    final id = _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.insert('budgets', {
        'id': id,
        'user_id': userId,
        'ledger_id': ledgerId,
        'period': period,
        'amount': amount,
        'is_deleted': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      await txn.insert('sync_queue', {
        'user_id': userId,
        'entity_type': 'budget',
        'entity_id': id,
        'operation': 'upsert',
        'payload_json': jsonEncode({
          'id': id,
          'user_id': userId,
          'ledger_id': ledgerId,
          'period': period,
          'amount': amount,
          'is_deleted': false,
          'created_at': nowIso,
          'updated_at': nowIso,
        }),
        'attempts': 0,
        'created_at': nowIso,
      });
    });
  }

  Future<List<RecurringModel>> fetchRecurring(
    String userId,
    String ledgerId,
  ) async {
    final db = await _db(userId);
    final rows = await db.query(
      'recurring_transactions',
      where: 'is_deleted = 0 AND ledger_id = ?',
      whereArgs: [ledgerId],
      orderBy: 'next_run_at ASC',
    );
    return rows
        .map(
          (r) => RecurringModel(
            id: r['id'] as String,
            ledgerId: r['ledger_id'] as String,
            type: _parseTxType(r['type'] as String),
            amount: (r['amount'] as num).toDouble(),
            rrule: r['rrule'] as String,
            nextRunAt: DateTime.parse(r['next_run_at'] as String).toLocal(),
            note: r['note'] as String?,
            enabled: (r['enabled'] as int? ?? 1) == 1,
          ),
        )
        .toList();
  }

  Future<void> saveRecurring({
    required String userId,
    required String ledgerId,
    required TxType type,
    required double amount,
    required String frequency,
    String? note,
  }) async {
    final db = await _db(userId);
    final id = _uuid.v4();
    final now = DateTime.now().toUtc();
    final nowIso = now.toIso8601String();
    final rrule = 'FREQ=${frequency.toUpperCase()};INTERVAL=1';
    await db.transaction((txn) async {
      await txn.insert('recurring_transactions', {
        'id': id,
        'user_id': userId,
        'ledger_id': ledgerId,
        'type': type.name,
        'amount': amount,
        'note': note?.trim(),
        'rrule': rrule,
        'next_run_at': now.add(const Duration(days: 30)).toIso8601String(),
        'enabled': 1,
        'is_deleted': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      await txn.insert('sync_queue', {
        'user_id': userId,
        'entity_type': 'recurring',
        'entity_id': id,
        'operation': 'upsert',
        'payload_json': jsonEncode({
          'id': id,
          'user_id': userId,
          'ledger_id': ledgerId,
          'type': type.name,
          'amount': amount,
          'note': note?.trim(),
          'rrule': rrule,
          'next_run_at': now.add(const Duration(days: 30)).toIso8601String(),
          'enabled': true,
          'is_deleted': false,
          'created_at': nowIso,
          'updated_at': nowIso,
        }),
        'attempts': 0,
        'created_at': nowIso,
      });
    });
  }

  Future<TransactionModel?> fetchTransactionById(
    String userId,
    String txId,
  ) async {
    final db = await _db(userId);
    final rows = await db.rawQuery(
      '''
      SELECT t.*, c.name AS category_name
      FROM transactions t
      LEFT JOIN categories c ON c.id = t.category_id
      WHERE t.id = ? AND t.user_id = ? AND t.is_deleted = 0
      LIMIT 1
    ''',
      [txId, userId],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return TransactionModel(
      id: r['id'] as String,
      ledgerId: r['ledger_id'] as String,
      type: _parseTxType(r['type'] as String),
      amount: (r['amount'] as num).toDouble(),
      occurredAt: DateTime.parse(r['occurred_at'] as String).toLocal(),
      accountId: r['account_id'] as String?,
      targetAccountId: r['target_account_id'] as String?,
      categoryId: r['category_id'] as String?,
      categoryName: r['category_name'] as String?,
      note: r['note'] as String?,
      excludeFromStats: (r['exclude_from_stats'] as int? ?? 0) == 1,
      excludeFromBudget: (r['exclude_from_budget'] as int? ?? 0) == 1,
    );
  }

  Future<void> createCategory({
    required String userId,
    required String ledgerId,
    required String name,
    required TxType kind,
    String icon = 'category',
  }) async {
    final db = await _db(userId);
    final id = _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.insert('categories', {
        'id': id,
        'user_id': userId,
        'ledger_id': ledgerId,
        'name': name.trim(),
        'kind': kind.name,
        'icon': icon,
        'sort_order': 99,
        'is_deleted': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      await txn.insert('sync_queue', {
        'user_id': userId,
        'entity_type': 'category',
        'entity_id': id,
        'operation': 'upsert',
        'payload_json': jsonEncode({
          'id': id,
          'user_id': userId,
          'ledger_id': ledgerId,
          'name': name.trim(),
          'kind': kind.name,
          'icon': icon,
          'sort_order': 99,
          'is_deleted': false,
          'sync_id': id,
          'created_at': nowIso,
          'updated_at': nowIso,
        }),
        'attempts': 0,
        'created_at': nowIso,
      });
    });
  }

  Future<int> migrateCategoryTransactions({
    required String userId,
    required String fromCategoryId,
    required String toCategoryId,
  }) async {
    final db = await _db(userId);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    return db.update(
      'transactions',
      {'category_id': toCategoryId, 'updated_at': nowIso},
      where: 'user_id = ? AND category_id = ? AND is_deleted = 0',
      whereArgs: [userId, fromCategoryId],
    );
  }

  Future<List<Map<String, Object?>>> fetchTags(String userId) async {
    final db = await _db(userId);
    return db.query(
      'tags',
      where: 'user_id = ? AND is_deleted = 0',
      whereArgs: [userId],
      orderBy: 'name ASC',
    );
  }

  Future<void> createTag({
    required String userId,
    required String ledgerId,
    required String name,
  }) async {
    final db = await _db(userId);
    final id = _uuid.v4();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await db.transaction((txn) async {
      await txn.insert('tags', {
        'id': id,
        'user_id': userId,
        'ledger_id': ledgerId,
        'name': name.trim(),
        'is_deleted': 0,
        'created_at': nowIso,
        'updated_at': nowIso,
      });
      await txn.insert('sync_queue', {
        'user_id': userId,
        'entity_type': 'tag',
        'entity_id': id,
        'operation': 'upsert',
        'payload_json': jsonEncode({
          'id': id,
          'user_id': userId,
          'ledger_id': ledgerId,
          'name': name.trim(),
          'is_deleted': false,
          'created_at': nowIso,
          'updated_at': nowIso,
        }),
        'attempts': 0,
        'created_at': nowIso,
      });
    });
  }

  Future<void> deleteTag({
    required String userId,
    required String tagId,
  }) async {
    final db = await _db(userId);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    await db.update(
      'tags',
      {'is_deleted': 1, 'updated_at': nowIso},
      where: 'id = ? AND user_id = ?',
      whereArgs: [tagId, userId],
    );
  }

  Future<int> cleanupOrphanData(String userId) async {
    final db = await _db(userId);
    return db.delete(
      'transactions',
      where: 'user_id = ? AND is_deleted = 1',
      whereArgs: [userId],
    );
  }

  static TxType _parseTxType(String raw) {
    return switch (raw) {
      'income' => TxType.income,
      'transfer' => TxType.transfer,
      _ => TxType.expense,
    };
  }
}
