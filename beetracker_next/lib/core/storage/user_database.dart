import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Opens and manages a strictly user-scoped SQLite database file so accounts
/// never share or leak local records across sign-out or account switches.
final class UserDatabaseManager {
  UserDatabaseManager({
    DatabaseFactory? factory,
    Future<String> Function()? baseDir,
  }) : _factory = factory ?? databaseFactory,
       _baseDir = baseDir ?? _defaultDbDir;

  final DatabaseFactory _factory;
  final Future<String> Function() _baseDir;

  Database? _db;
  String? _openUserId;

  String? get activeUserId => _openUserId;
  bool get isOpen => _db != null && _db!.isOpen;

  static Future<String> _defaultDbDir() async {
    final dir = await getApplicationDocumentsDirectory();
    return dir.path;
  }

  static String dbFileNameForUser(String userId) {
    final hash = sha256
        .convert(utf8.encode(userId))
        .toString()
        .substring(0, 16);
    return 'beetracker_$hash.db';
  }

  Future<Database> openForUser(String userId) async {
    if (_db != null && _db!.isOpen && _openUserId == userId) {
      return _db!;
    }
    await close();

    final base = await _baseDir();
    final dbPath = p.join(base, dbFileNameForUser(userId));
    final db = await _factory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _onCreate,
      ),
    );
    _db = db;
    _openUserId = userId;
    return db;
  }

  Database requireOpenDb(String expectedUserId) {
    final db = _db;
    if (db == null || !db.isOpen || _openUserId != expectedUserId) {
      throw StateError('User database is not open for active session.');
    }
    return db;
  }

  Future<void> close() async {
    final db = _db;
    _db = null;
    _openUserId = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }

  Future<void> wipeUser(String userId) async {
    if (_openUserId == userId) {
      await close();
    }
    final base = await _baseDir();
    final dbPath = p.join(base, dbFileNameForUser(userId));
    final file = File(dbPath);
    if (await file.exists()) {
      await file.delete();
    }
    for (final suffix in const ['-wal', '-shm', '-journal']) {
      final sidecar = File('$dbPath$suffix');
      if (await sidecar.exists()) {
        await sidecar.delete();
      }
    }
  }

  static Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE ledgers (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        name TEXT NOT NULL,
        currency TEXT NOT NULL DEFAULT 'INR',
        icon TEXT,
        is_shared INTEGER NOT NULL DEFAULT 0,
        month_start_day INTEGER NOT NULL DEFAULT 1,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE accounts (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        ledger_id TEXT NOT NULL,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        balance REAL NOT NULL DEFAULT 0,
        currency TEXT NOT NULL DEFAULT 'INR',
        include_in_net_worth INTEGER NOT NULL DEFAULT 1,
        hidden INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        ledger_id TEXT,
        name TEXT NOT NULL,
        kind TEXT NOT NULL,
        icon TEXT,
        color TEXT,
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE tags (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        ledger_id TEXT,
        name TEXT NOT NULL,
        color TEXT,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        ledger_id TEXT NOT NULL,
        account_id TEXT,
        target_account_id TEXT,
        category_id TEXT,
        type TEXT NOT NULL,
        amount REAL NOT NULL,
        currency TEXT NOT NULL DEFAULT 'INR',
        note TEXT,
        occurred_at TEXT NOT NULL,
        exclude_from_stats INTEGER NOT NULL DEFAULT 0,
        exclude_from_budget INTEGER NOT NULL DEFAULT 0,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE transaction_tags (
        transaction_id TEXT NOT NULL,
        tag_id TEXT NOT NULL,
        PRIMARY KEY (transaction_id, tag_id)
      )
    ''');

    await db.execute('''
      CREATE TABLE budgets (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        ledger_id TEXT NOT NULL,
        category_id TEXT,
        period TEXT NOT NULL,
        amount REAL NOT NULL,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE recurring_transactions (
        id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        ledger_id TEXT NOT NULL,
        account_id TEXT,
        category_id TEXT,
        type TEXT NOT NULL,
        amount REAL NOT NULL,
        note TEXT,
        rrule TEXT NOT NULL,
        next_run_at TEXT NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute(
      'CREATE INDEX idx_tx_ledger_occurred ON transactions(ledger_id, occurred_at DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_tx_user ON transactions(user_id, is_deleted)',
    );
    await db.execute(
      'CREATE INDEX idx_accounts_ledger ON accounts(ledger_id, sort_order)',
    );
    await db.execute(
      'CREATE INDEX idx_sync_queue_user ON sync_queue(user_id, id)',
    );
  }
}
