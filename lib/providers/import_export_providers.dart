import 'package:flutter_riverpod/flutter_riverpod.dart';

// Import task progress: used to display "background importing" status and progress
class ImportProgress {
  final bool running;
  final int total;
  final int done;
  final int ok;
  final int fail;
  final int? ledgerId; // Associated ledger ID, used to trigger refresh after import completion
  final int skipped; // Number of skipped records
  final Map<String, int> skippedTypes; // Skipped types and quantities

  const ImportProgress({
    required this.running,
    required this.total,
    required this.done,
    required this.ok,
    required this.fail,
    this.ledgerId,
    this.skipped = 0,
    this.skippedTypes = const {},
  });

  ImportProgress copyWith({
    bool? running,
    int? total,
    int? done,
    int? ok,
    int? fail,
    int? ledgerId,
    int? skipped,
    Map<String, int>? skippedTypes,
  }) =>
      ImportProgress(
        running: running ?? this.running,
        total: total ?? this.total,
        done: done ?? this.done,
        ok: ok ?? this.ok,
        fail: fail ?? this.fail,
        ledgerId: ledgerId ?? this.ledgerId,
        skipped: skipped ?? this.skipped,
        skippedTypes: skippedTypes ?? this.skippedTypes,
      );

  /// Determine if import has just completed (changed from running to completed state)
  bool get isJustCompleted => !running && total > 0;

  static const empty =
      ImportProgress(running: false, total: 0, done: 0, ok: 0, fail: 0);
}

final importProgressProvider =
    StateProvider<ImportProgress>((ref) => ImportProgress.empty);

// Cloud restore progress (one-click restore after login)
class CloudRestoreProgress {
  final bool running;
  final int totalLedgers;
  final int currentIndex; // 1-based
  final String? currentLedgerName;
  final int currentTotal; // Total records of current ledger
  final int currentDone; // Processed count of current ledger
  const CloudRestoreProgress({
    required this.running,
    required this.totalLedgers,
    required this.currentIndex,
    required this.currentLedgerName,
    required this.currentTotal,
    required this.currentDone,
  });
  CloudRestoreProgress copyWith({
    bool? running,
    int? totalLedgers,
    int? currentIndex,
    String? currentLedgerName,
    int? currentTotal,
    int? currentDone,
  }) =>
      CloudRestoreProgress(
        running: running ?? this.running,
        totalLedgers: totalLedgers ?? this.totalLedgers,
        currentIndex: currentIndex ?? this.currentIndex,
        currentLedgerName: currentLedgerName ?? this.currentLedgerName,
        currentTotal: currentTotal ?? this.currentTotal,
        currentDone: currentDone ?? this.currentDone,
      );
  static const empty = CloudRestoreProgress(
      running: false,
      totalLedgers: 0,
      currentIndex: 0,
      currentLedgerName: null,
      currentTotal: 0,
      currentDone: 0);
}

final cloudRestoreProgressProvider =
    StateProvider<CloudRestoreProgress>((ref) => CloudRestoreProgress.empty);

// Cloud restore completion summary
class CloudRestoreSummary {
  final int totalLedgers;
  final int successLedgers;
  final int failedLedgers;
  final int totalImported; // Cumulative imported (including skipped)
  final List<String> failedDetails; // Reason summary for each failed ledger
  const CloudRestoreSummary({
    required this.totalLedgers,
    required this.successLedgers,
    required this.failedLedgers,
    required this.totalImported,
    required this.failedDetails,
  });
}

final cloudRestoreSummaryProvider =
    StateProvider<CloudRestoreSummary?>((ref) => null);

// Cloud restore log (UI display purpose only, keeps recent lines)
final cloudRestoreLogProvider =
    StateProvider<List<String>>((ref) => const <String>[]);