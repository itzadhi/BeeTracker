import 'package:beetracker/services/cloud/sync_mode_preferences.dart';
import 'package:beetracker/services/cloud/sync_snapshot_math.dart';
import 'package:beetracker/services/statement/statement_builder.dart';
import 'package:beetracker/services/statement/statement_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SyncSnapshotMath exactness across modes', () {
    test('Everything, Recent only, and Upload only match to the paisa for every cutoff', () {
      final base = DateTime.utc(2025, 1, 1);
      final txs = <StatementTxInput>[];
      for (var i = 0; i < 500; i++) {
        final accId = i % 2 == 0 ? 1 : 2;
        final kind = switch (i % 4) {
          0 => StatementRowKind.income,
          1 => StatementRowKind.expense,
          2 => StatementRowKind.transferOut,
          _ => StatementRowKind.transferIn,
        };
        txs.add(
          StatementTxInput(
            id: i + 1,
            accountId: accId,
            accountName: accId == 1 ? 'Bank' : 'Cash',
            kind: kind,
            amountMinor: (i * 137 + 49) % 50000 + 1,
            occurredAtUtc: base.add(Duration(days: i)),
            createdAtUtc: base.add(Duration(days: i)),
            categoryName: kind == StatementRowKind.income ? 'Salary' : 'Spend',
          ),
        );
      }

      const initials = {1: 125000, 2: 34050};
      final baseline = SyncSnapshotMath.evaluateMode(
        mode: SyncHistoryMode.everything,
        initialBalancesMinor: initials,
        cloudTransactions: txs,
        windowStartUtc: null,
        uploadOnlyCutoffUtc: base,
      );

      for (final dayOffset in [0, 1, 45, 180, 365, 499, 600]) {
        final cutoff = base.add(Duration(days: dayOffset));
        final recent = SyncSnapshotMath.evaluateMode(
          mode: SyncHistoryMode.recentOnly,
          initialBalancesMinor: initials,
          cloudTransactions: txs,
          windowStartUtc: cutoff,
          uploadOnlyCutoffUtc: cutoff,
        );
        final uploadOnly = SyncSnapshotMath.evaluateMode(
          mode: SyncHistoryMode.uploadOnly,
          initialBalancesMinor: initials,
          cloudTransactions: txs,
          windowStartUtc: cutoff,
          uploadOnlyCutoffUtc: cutoff,
        );

        expect(recent.accountBalancesMinor, baseline.accountBalancesMinor);
        expect(recent.totalMoneyInMinor, baseline.totalMoneyInMinor);
        expect(recent.totalMoneyOutMinor, baseline.totalMoneyOutMinor);
        expect(recent.netBalanceMinor, baseline.netBalanceMinor);

        expect(uploadOnly.accountBalancesMinor, baseline.accountBalancesMinor);
        expect(uploadOnly.totalMoneyInMinor, baseline.totalMoneyInMinor);
        expect(uploadOnly.totalMoneyOutMinor, baseline.totalMoneyOutMinor);
        expect(uploadOnly.netBalanceMinor, baseline.netBalanceMinor);
      }
    });

    test('Statement file name uses Wave Tracker branding', () {
      final name = StatementBuilder.buildFileName(
        accountLabel: 'Main Bank',
        startIst: DateTime.utc(2026, 4, 1),
        endIst: DateTime.utc(2026, 4, 30),
      );
      expect(name, 'WaveTracker_Statement_Main_Bank_2026-04-01_to_2026-04-30.pdf');
    });

    test('5,000-record Recent only downloads strictly fewer rows with exact balance', () {
      final base = DateTime.utc(2024, 1, 1);
      final txs = List.generate(
        5000,
        (i) => StatementTxInput(
          id: i + 1,
          accountId: 1,
          accountName: 'Bank',
          kind: i.isEven ? StatementRowKind.income : StatementRowKind.expense,
          amountMinor: 10000 + (i % 7) * 25,
          occurredAtUtc: base.add(Duration(hours: i * 4)),
          createdAtUtc: base.add(Duration(hours: i * 4)),
          categoryName: 'General',
        ),
      );
      final cutoff = base.add(const Duration(hours: 4000 * 4));
      final everything = SyncSnapshotMath.evaluateMode(
        mode: SyncHistoryMode.everything,
        initialBalancesMinor: const {1: 50000},
        cloudTransactions: txs,
        windowStartUtc: null,
        uploadOnlyCutoffUtc: cutoff,
      );
      final recent = SyncSnapshotMath.evaluateMode(
        mode: SyncHistoryMode.recentOnly,
        initialBalancesMinor: const {1: 50000},
        cloudTransactions: txs,
        windowStartUtc: cutoff,
        uploadOnlyCutoffUtc: cutoff,
      );

      expect(everything.downloadedRowCount, 5000);
      expect(recent.downloadedRowCount, 1000);
      expect(recent.netBalanceMinor, everything.netBalanceMinor);
      expect(recent.totalMoneyInMinor, everything.totalMoneyInMinor);
      expect(recent.totalMoneyOutMinor, everything.totalMoneyOutMinor);
    });
  });
}
