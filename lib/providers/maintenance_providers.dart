/// Riverpod integration for orphan data maintenance tool.
///
/// Divided into two Providers:
/// - [orphanScannerProvider] / [orphanCleanerProvider]: Singleton service, injecting db.
/// - [orphanScanReportProvider]: FutureProvider, UI uses `ref.watch` to get scan results;
///   `ref.invalidate(orphanScanReportProvider)` re-scans.
///
/// UI invalidates once after cleaner finishes running, re-scanning for the new view.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/maintenance/orphan_cleaner.dart';
import '../services/maintenance/orphan_record.dart';
import '../services/maintenance/orphan_scanner.dart';
import 'database_providers.dart';

final orphanScannerProvider = Provider<OrphanScanner>((ref) {
  final db = ref.watch(databaseProvider);
  return OrphanScanner(db: db);
});

final orphanCleanerProvider = Provider<OrphanCleaner>((ref) {
  final db = ref.watch(databaseProvider);
  return OrphanCleaner(db: db);
});

/// All results of a single scan. autoDispose: re-scan next time user enters after leaving the page.
final orphanScanReportProvider =
    FutureProvider.autoDispose<OrphanScanReport>((ref) async {
  final scanner = ref.watch(orphanScannerProvider);
  return scanner.scanAll();
});
