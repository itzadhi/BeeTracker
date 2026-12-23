import 'dart:io';

import 'package:beetracker_next/core/storage/user_database.dart';
import 'package:beetracker_next/features/transactions/data/finance_repository.dart';
import 'package:beetracker_next/features/transactions/domain/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  test('Account A -> wipe -> Account B has zero data leakage', () async {
    final tempDir = await Directory.systemTemp.createTemp('beetracker_iso_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final dbManager = UserDatabaseManager(
      factory: databaseFactoryFfi,
      baseDir: () async => tempDir.path,
    );
    final repo = FinanceRepository(dbManager);

    // Account A creates ledger and expense
    await repo.createLedger(userId: 'user-a', name: 'Personal A');
    final ledgersA = await repo.fetchLedgers('user-a');
    expect(ledgersA.length, 1);

    await repo.saveTransaction(
      userId: 'user-a',
      ledgerId: ledgersA.first.id,
      type: TxType.expense,
      amount: 1200,
      occurredAt: DateTime(2026, 12, 23),
      note: 'Lunch A',
    );
    final summaryA = await repo.fetchHomeSummary(userId: 'user-a');
    expect(summaryA.recentTransactions.length, 1);
    expect(summaryA.totalBalance, -1200);

    // Logout / wipe Account A before opening Account B
    await dbManager.wipeUser('user-a');

    final ledgersB = await repo.fetchLedgers('user-b');
    final summaryB = await repo.fetchHomeSummary(userId: 'user-b');
    expect(ledgersB, isEmpty);
    expect(summaryB.recentTransactions, isEmpty);
    expect(summaryB.totalBalance, 0);

    await dbManager.close();
  });
}
