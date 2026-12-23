import 'dart:io';

import 'package:beetracker_next/core/storage/user_database.dart';
import 'package:beetracker_next/features/migration/data/legacy_migration_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<String> _createLegacyDb(
  String dir,
  String name, {
  required int txCount,
  bool includeCorrupted = false,
}) async {
  final dbPath = p.join(dir, name);
  final db = await databaseFactoryFfi.openDatabase(
    dbPath,
    options: OpenDatabaseOptions(
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE ledgers (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            currency TEXT,
            is_shared INTEGER,
            month_start_day INTEGER,
            sync_id TEXT,
            created_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE accounts (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ledger_id INTEGER NOT NULL,
            name TEXT NOT NULL,
            type TEXT,
            initial_balance REAL,
            hidden INTEGER,
            sort_order INTEGER,
            sync_id TEXT,
            created_at TEXT,
            updated_at TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE categories (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            kind TEXT NOT NULL,
            icon TEXT,
            sort_order INTEGER,
            sync_id TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE transactions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ledger_id INTEGER NOT NULL,
            type TEXT NOT NULL,
            amount REAL NOT NULL,
            category_id INTEGER,
            account_id INTEGER,
            to_account_id INTEGER,
            happened_at TEXT NOT NULL,
            note TEXT,
            sync_id TEXT,
            exclude_from_stats INTEGER,
            exclude_from_budget INTEGER
          )
        ''');
      },
    ),
  );

  if (txCount > 0 || includeCorrupted) {
    await db.insert('ledgers', {
      'id': 1,
      'name': 'Main',
      'currency': 'INR',
      'created_at': '2026-01-01T00:00:00Z',
    });
    await db.insert('accounts', {
      'id': 1,
      'ledger_id': 1,
      'name': 'HDFC Bank',
      'type': 'bank',
      'initial_balance': 5000.0,
    });
    await db.insert('categories', {'id': 1, 'name': 'Food', 'kind': 'expense'});

    await db.transaction((txn) async {
      final batch = txn.batch();
      for (var i = 0; i < txCount; i++) {
        final isIncome = i % 5 == 0;
        batch.insert('transactions', {
          'ledger_id': 1,
          'type': isIncome ? 'income' : 'expense',
          'amount': isIncome ? 100.50 : 20.25,
          'category_id': 1,
          'account_id': 1,
          'happened_at': '2026-06-01T10:00:00Z',
          'note': 'Row $i',
        });
      }
      if (includeCorrupted) {
        batch.insert('transactions', {
          'ledger_id': 999, // missing ledger
          'type': 'expense',
          'amount': -50.0, // invalid negative
          'happened_at': '2026-06-01T10:00:00Z',
        });
      }
      await batch.commit(noResult: true);
    });
  }
  await db.close();
  return dbPath;
}

void main() {
  sqfliteFfiInit();

  test(
    'migrates empty, corrupted, 10,000-row, and resumed DBs idempotently',
    () async {
      final tmp = await Directory.systemTemp.createTemp('bee_mig_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final dbManager = UserDatabaseManager(
        factory: databaseFactoryFfi,
        baseDir: () async => tmp.path,
      );
      final svc = LegacyMigrationService(
        dbManager: dbManager,
        factory: databaseFactoryFfi,
      );

      // 1. Empty DB
      final emptyPath = await _createLegacyDb(tmp.path, 'empty.db', txCount: 0);
      final emptyStats = await svc.migrate(
        userId: 'u-empty',
        legacyDbPath: emptyPath,
      );
      expect(emptyStats.transactionsCount, 0);
      expect(File(emptyStats.backupPath).existsSync(), isTrue);

      // 2. 10,000 rows + 1 corrupted row + idempotent re-run
      final bigPath = await _createLegacyDb(
        tmp.path,
        'big.db',
        txCount: 10000,
        includeCorrupted: true,
      );
      final bigStats1 = await svc.migrate(
        userId: 'u-big',
        legacyDbPath: bigPath,
      );
      expect(bigStats1.transactionsCount, 10000);
      expect(bigStats1.skippedCorruptedRows, 1);
      expect(bigStats1.totalIncomePaise, 2000 * 10050);
      expect(bigStats1.totalExpensePaise, 8000 * 2025);

      // Re-run (simulates interrupted resume) -> must stay exactly 10000 with 0 duplicates
      final bigStats2 = await svc.migrate(
        userId: 'u-big',
        legacyDbPath: bigPath,
      );
      expect(bigStats2.transactionsCount, 10000);

      await dbManager.close();
    },
  );
}
