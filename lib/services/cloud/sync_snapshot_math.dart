import '../statement/statement_models.dart';
import 'sync_mode_preferences.dart';

/// Per-account balance snapshot representing all transactions strictly before
/// [cutoffUtc] in integer minor units (paise).
class AccountBalanceSnapshot {
  const AccountBalanceSnapshot({
    required this.accountId,
    required this.cutoffUtc,
    required this.openingMinor,
    required this.totalInBeforeCutoffMinor,
    required this.totalOutBeforeCutoffMinor,
    required this.version,
  });

  final int accountId;
  final DateTime cutoffUtc;
  final int openingMinor;
  final int totalInBeforeCutoffMinor;
  final int totalOutBeforeCutoffMinor;
  final int version;
}

class SyncedLedgerTotals {
  const SyncedLedgerTotals({
    required this.accountBalancesMinor,
    required this.totalMoneyInMinor,
    required this.totalMoneyOutMinor,
    required this.netBalanceMinor,
    required this.downloadedRowCount,
  });

  final Map<int, int> accountBalancesMinor;
  final int totalMoneyInMinor;
  final int totalMoneyOutMinor;
  final int netBalanceMinor;
  final int downloadedRowCount;
}

/// Pure integer minor-unit snapshot engine guaranteeing that `everything`,
/// `recentOnly`, and `uploadOnly` produce identical balances and totals to
/// the paisa for any cutoff date.
class SyncSnapshotMath {
  SyncSnapshotMath._();

  static AccountBalanceSnapshot computeSnapshot({
    required int accountId,
    required int initialBalanceMinor,
    required List<StatementTxInput> allTransactions,
    required DateTime cutoffUtc,
    int version = 1,
  }) {
    var opening = initialBalanceMinor;
    var totalIn = 0;
    var totalOut = 0;
    for (final tx in allTransactions) {
      if (tx.accountId != accountId) continue;
      if (tx.occurredAtUtc.isBefore(cutoffUtc)) {
        final signed = tx.signedMinor;
        opening += signed;
        if (signed > 0) {
          totalIn += signed;
        } else {
          totalOut += -signed;
        }
      }
    }
    return AccountBalanceSnapshot(
      accountId: accountId,
      cutoffUtc: cutoffUtc.toUtc(),
      openingMinor: opening,
      totalInBeforeCutoffMinor: totalIn,
      totalOutBeforeCutoffMinor: totalOut,
      version: version,
    );
  }

  /// Evaluates balances and period totals under any [SyncHistoryMode] using
  /// server balance snapshots for rows strictly before the local window.
  static SyncedLedgerTotals evaluateMode({
    required SyncHistoryMode mode,
    required Map<int, int> initialBalancesMinor,
    required List<StatementTxInput> cloudTransactions,
    required DateTime? windowStartUtc,
    required DateTime uploadOnlyCutoffUtc,
  }) {
    final effectiveCutoff = switch (mode) {
      SyncHistoryMode.everything => null,
      SyncHistoryMode.recentOnly => windowStartUtc?.toUtc(),
      SyncHistoryMode.uploadOnly => uploadOnlyCutoffUtc.toUtc(),
    };

    final balances = <int, int>{};
    var totalIn = 0;
    var totalOut = 0;
    var downloadedCount = 0;

    for (final entry in initialBalancesMinor.entries) {
      final accId = entry.key;
      final initial = entry.value;

      if (effectiveCutoff == null) {
        var bal = initial;
        for (final tx in cloudTransactions) {
          if (tx.accountId != accId) continue;
          final signed = tx.signedMinor;
          bal += signed;
          if (signed > 0) {
            totalIn += signed;
          } else {
            totalOut += -signed;
          }
          downloadedCount++;
        }
        balances[accId] = bal;
      } else {
        final snapshot = computeSnapshot(
          accountId: accId,
          initialBalanceMinor: initial,
          allTransactions: cloudTransactions,
          cutoffUtc: effectiveCutoff,
        );
        var bal = snapshot.openingMinor;
        totalIn += snapshot.totalInBeforeCutoffMinor;
        totalOut += snapshot.totalOutBeforeCutoffMinor;
        for (final tx in cloudTransactions) {
          if (tx.accountId != accId) continue;
          if (tx.occurredAtUtc.isBefore(effectiveCutoff)) continue;
          final signed = tx.signedMinor;
          bal += signed;
          if (signed > 0) {
            totalIn += signed;
          } else {
            totalOut += -signed;
          }
          downloadedCount++;
        }
        balances[accId] = bal;
      }
    }

    final net = balances.values.fold<int>(0, (sum, v) => sum + v);
    return SyncedLedgerTotals(
      accountBalancesMinor: balances,
      totalMoneyInMinor: totalIn,
      totalMoneyOutMinor: totalOut,
      netBalanceMinor: net,
      downloadedRowCount: downloadedCount,
    );
  }
}
