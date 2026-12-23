import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../../core/storage/user_database.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/inr_format.dart';

@immutable
final class MigrationStats {
  const MigrationStats({
    required this.ledgersCount,
    required this.accountsCount,
    required this.categoriesCount,
    required this.transactionsCount,
    required this.totalIncomePaise,
    required this.totalExpensePaise,
    required this.skippedCorruptedRows,
    required this.backupPath,
  });

  final int ledgersCount;
  final int accountsCount;
  final int categoriesCount;
  final int transactionsCount;
  final int totalIncomePaise;
  final int totalExpensePaise;
  final int skippedCorruptedRows;
  final String backupPath;
}

typedef MigrationProgressCallback = void Function(
  String stage,
  int processed,
  int total,
);

/// Non-destructive, batched, idempotent migrator from the legacy Drift SQLite
/// database (`bee_count.db` / `beecount.db`) into a user-scoped `UserDatabaseManager`.
final class LegacyMigrationService {
  LegacyMigrationService({
    required this.dbManager,
    DatabaseFactory? factory,
  }) : _factory = factory ?? databaseFactory;

  final UserDatabaseManager dbManager;
  final DatabaseFactory _factory;
  static const Uuid _uuid = Uuid();
  static const int _batchSize = 500;

  static String deterministicId(String userId, String table, Object legacyId) {
    return _uuid.v5(Namespace.url.value, 'beetracker:$userId:$table:$legacyId');
  }

  Future<File?> findLegacyDatabaseFile(String appDocsDir) async {
    for (final name in const ['bee_count.db', 'beecount.db']) {
      final f = File(p.join(appDocsDir, name));
      if (await f.exists()) return f;
    }
    return null;
  }

  Future<MigrationStats> migrate({
    required String userId,
    required String legacyDbPath,
    MigrationProgressCallback? onProgress,
  }) async {
    final legacyFile = File(legacyDbPath);
    if (!await legacyFile.exists()) {
      throw StateError('Legacy database file not found: $legacyDbPath');
    }

    // 1. Create a timestamped backup copy first.
    final backupPath =
        '$legacyDbPath.bak.${DateTime.now().millisecondsSinceEpoch}';
    await legacyFile.copy(backupPath);

    final srcDb = await _factory.openDatabase(
      legacyDbPath,
      options: OpenDatabaseOptions(readOnly: true),
    );

    try {
      final dstDb = await dbManager.openForUser(userId);
      final nowIso = DateTime.now().toUtc().toIso8601String();

      final srcLedgers = await _safeQuery(srcDb, 'ledgers');
      final srcAccounts = await _safeQuery(srcDb, 'accounts');
      final srcCategories = await _safeQuery(srcDb, 'categories');
      final srcTxCountRows = await _safeRawQuery(
        srcDb,
        'SELECT COUNT(*) AS cnt FROM transactions',
      );
      final totalTx = (srcTxCountRows.firstOrNull?['cnt'] as int?) ?? 0;

      final ledgerIdMap = <int, String>{};
      final accountIdMap = <int, String>{};
      final categoryIdMap = <int, String>{};

      var expectedIncomePaise = 0;
      var expectedExpensePaise = 0;
      var skippedCorrupted = 0;

      // 2. Ledgers
      onProgress?.call('Migrating ledgers', 0, srcLedgers.length);
      await dstDb.transaction((txn) async {
        final batch = txn.batch();
        for (final row in srcLedgers) {
          final rawId = row['id'];
          if (rawId is! int) {
            skippedCorrupted++;
            continue;
          }
          final syncId = (row['sync_id'] as String?)?.trim();
          final newId = (syncId != null && syncId.isNotEmpty)
              ? syncId
              : deterministicId(userId, 'ledgers', rawId);
          ledgerIdMap[rawId] = newId;
          batch.insert(
            'ledgers',
            {
              'id': newId,
              'user_id': userId,
              'name': (row['name']?.toString().trim().isNotEmpty ?? false)
                  ? row['name'].toString().trim()
                  : 'Personal',
              'currency': 'INR',
              'is_shared': (row['is_shared'] == 1 || row['is_shared'] == true)
                  ? 1
                  : 0,
              'month_start_day': (row['month_start_day'] as int?) ?? 1,
              'is_deleted': 0,
              'created_at': _toIso(row['created_at'], nowIso),
              'updated_at': nowIso,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        await batch.commit(noResult: true);
      });

      // 3. Accounts
      onProgress?.call('Migrating accounts', 0, srcAccounts.length);
      await dstDb.transaction((txn) async {
        final batch = txn.batch();
        for (final row in srcAccounts) {
          final rawId = row['id'];
          if (rawId is! int) {
            skippedCorrupted++;
            continue;
          }
          final syncId = (row['sync_id'] as String?)?.trim();
          final newId = (syncId != null && syncId.isNotEmpty)
              ? syncId
              : deterministicId(userId, 'accounts', rawId);
          accountIdMap[rawId] = newId;
          final mappedLedgerId = ledgerIdMap[row['ledger_id']] ??
              (ledgerIdMap.values.isNotEmpty ? ledgerIdMap.values.first : '');
          if (mappedLedgerId.isEmpty) {
            skippedCorrupted++;
            continue;
          }
          batch.insert(
            'accounts',
            {
              'id': newId,
              'user_id': userId,
              'ledger_id': mappedLedgerId,
              'name': (row['name']?.toString().trim().isNotEmpty ?? false)
                  ? row['name'].toString().trim()
                  : 'Account',
              'type': row['type']?.toString() ?? 'cash',
              'balance': (row['initial_balance'] as num?)?.toDouble() ?? 0.0,
              'currency': 'INR',
              'include_in_net_worth': 1,
              'hidden': (row['hidden'] == 1) ? 1 : 0,
              'sort_order': (row['sort_order'] as int?) ?? 0,
              'is_deleted': 0,
              'created_at': _toIso(row['created_at'], nowIso),
              'updated_at': _toIso(row['updated_at'], nowIso),
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        await batch.commit(noResult: true);
      });

      // 4. Categories
      onProgress?.call('Migrating categories', 0, srcCategories.length);
      await dstDb.transaction((txn) async {
        final batch = txn.batch();
        for (final row in srcCategories) {
          final rawId = row['id'];
          if (rawId is! int) {
            skippedCorrupted++;
            continue;
          }
          final syncId = (row['sync_id'] as String?)?.trim();
          final newId = (syncId != null && syncId.isNotEmpty)
              ? syncId
              : deterministicId(userId, 'categories', rawId);
          categoryIdMap[rawId] = newId;
          batch.insert(
            'categories',
            {
              'id': newId,
              'user_id': userId,
              'ledger_id': ledgerIdMap.values.firstOrNull,
              'name': (row['name']?.toString().trim().isNotEmpty ?? false)
                  ? row['name'].toString().trim()
                  : 'General',
              'kind': row['kind']?.toString() ?? 'expense',
              'icon': row['icon']?.toString(),
              'sort_order': (row['sort_order'] as int?) ?? 0,
              'is_deleted': 0,
              'created_at': nowIso,
              'updated_at': nowIso,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }
        await batch.commit(noResult: true);
      });

      // 5. Transactions in batches of 500
      var offset = 0;
      var migratedTxCount = 0;
      while (offset < totalTx) {
        final rows = await srcDb.query(
          'transactions',
          orderBy: 'id ASC',
          limit: _batchSize,
          offset: offset,
        );
        if (rows.isEmpty) break;

        await dstDb.transaction((txn) async {
          final batch = txn.batch();
          for (final row in rows) {
            final rawId = row['id'];
            final rawAmount = row['amount'];
            final typeStr = row['type']?.toString();
            if (rawId is! int ||
                rawAmount is! num ||
                rawAmount.isNaN ||
                rawAmount < 0 ||
                (typeStr != 'expense' &&
                    typeStr != 'income' &&
                    typeStr != 'transfer')) {
              skippedCorrupted++;
              continue;
            }
            final mappedLedgerId = ledgerIdMap[row['ledger_id']];
            if (mappedLedgerId == null) {
              skippedCorrupted++;
              continue;
            }
            final syncId = (row['sync_id'] as String?)?.trim();
            final newId = (syncId != null && syncId.isNotEmpty)
                ? syncId
                : deterministicId(userId, 'transactions', rawId);

            final paise = InrFormat.toPaise(rawAmount.toDouble());
            if (typeStr == 'income') expectedIncomePaise += paise;
            if (typeStr == 'expense') expectedExpensePaise += paise;

            final occurredIso = _toIso(row['happened_at'], nowIso);
            final txRow = {
              'id': newId,
              'user_id': userId,
              'ledger_id': mappedLedgerId,
              'account_id': accountIdMap[row['account_id']],
              'target_account_id': accountIdMap[row['to_account_id']],
              'category_id': categoryIdMap[row['category_id']],
              'type': typeStr,
              'amount': paise / 100.0,
              'currency': 'INR',
              'note': row['note']?.toString(),
              'occurred_at': occurredIso,
              'exclude_from_stats': (row['exclude_from_stats'] == 1) ? 1 : 0,
              'exclude_from_budget': (row['exclude_from_budget'] == 1) ? 1 : 0,
              'is_deleted': 0,
              'created_at': occurredIso,
              'updated_at': nowIso,
            };

            batch.insert(
              'transactions',
              txRow,
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            batch.insert(
              'sync_queue',
              {
                'user_id': userId,
                'entity_type': 'transaction',
                'entity_id': newId,
                'operation': 'upsert',
                'payload_json': jsonEncode({
                  'id': newId,
                  'user_id': userId,
                  'ledger_id': mappedLedgerId,
                  'account_id': txRow['account_id'],
                  'target_account_id': txRow['target_account_id'],
                  'category_id': txRow['category_id'],
                  'type': typeStr,
                  'amount': paise / 100.0,
                  'currency': 'INR',
                  'note': txRow['note'],
                  'occurred_at': occurredIso,
                  'is_deleted': false,
                  'sync_id': newId,
                  'updated_at': nowIso,
                }),
                'attempts': 0,
                'created_at': nowIso,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
            migratedTxCount++;
          }
          await batch.commit(noResult: true);
        });

        offset += rows.length;
        onProgress?.call('Moving your data', offset, totalTx);
      }

      // 6. Verify exact paise sums after migration.
      final verifyRows = await dstDb.rawQuery('''
        SELECT
          COUNT(*) AS cnt,
          COALESCE(SUM(CASE WHEN type = 'income' THEN CAST(ROUND(amount * 100) AS INTEGER) ELSE 0 END), 0) AS inc_paise,
          COALESCE(SUM(CASE WHEN type = 'expense' THEN CAST(ROUND(amount * 100) AS INTEGER) ELSE 0 END), 0) AS exp_paise
        FROM transactions
        WHERE user_id = ? AND is_deleted = 0
      ''', [userId]);

      final verifiedCount = (verifyRows.first['cnt'] as int?) ?? 0;
      final verifiedInc = (verifyRows.first['inc_paise'] as int?) ?? 0;
      final verifiedExp = (verifyRows.first['exp_paise'] as int?) ?? 0;

      if (verifiedCount < migratedTxCount ||
          verifiedInc < expectedIncomePaise ||
          verifiedExp < expectedExpensePaise) {
        await dbManager.wipeUser(userId);
        throw StateError(
          'Migration verification mismatch (income/expense totals). Rolled back cleanly; legacy data intact.',
        );
      }

      return MigrationStats(
        ledgersCount: ledgerIdMap.length,
        accountsCount: accountIdMap.length,
        categoriesCount: categoryIdMap.length,
        transactionsCount: verifiedCount,
        totalIncomePaise: verifiedInc,
        totalExpensePaise: verifiedExp,
        skippedCorruptedRows: skippedCorrupted,
        backupPath: backupPath,
      );
    } finally {
      await srcDb.close();
    }
  }

  Future<List<Map<String, Object?>>> _safeQuery(
    Database db,
    String table,
  ) async {
    try {
      return await db.query(table);
    } catch (e) {
      AppLogger.warning('Migration', 'Table $table query skipped: $e');
      return const [];
    }
  }

  Future<List<Map<String, Object?>>> _safeRawQuery(
    Database db,
    String sql,
  ) async {
    try {
      return await db.rawQuery(sql);
    } catch (e) {
      AppLogger.warning('Migration', 'Raw query skipped: $e');
      return const [];
    }
  }

  static String _toIso(Object? raw, String fallbackIso) {
    if (raw is int) {
      final ms = raw < 100000000000 ? raw * 1000 : raw;
      return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)
          .toIso8601String();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) return parsed.toUtc().toIso8601String();
    }
    return fallbackIso;
  }
}
