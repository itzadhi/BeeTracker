import 'dart:async';

import '../../data/db.dart';
import '../../services/system/logger_service.dart';
import 'sync_engine.dart';

/// Reactive sync trigger: listens to unpushed rows in the `local_changes` table, and after a debounce, calls
/// [SyncEngine.triggerAutoSync] to push changes to the cloud.
///
/// Design motivation: Before introducing SyncCoordinator, the responsibility of triggering sync was scattered across 21+
/// UI call sites (`PostProcessor.sync(...)`). Missing even one would result in a bug where changes were written
/// to `local_changes` but never pushed — CSV import and "clear ledger" were typical examples
/// of this kind of failure (see plans/beecount-cloud-app-clever-crayon.md).
///
/// After moving the trigger logic to the data layer, **any code path writing to the local_changes table**
/// automatically gains sync-triggering capability, and the UI no longer needs to worry about it. Repository-level mutations
/// just need to correctly write a local_changes row and everything is good.
///
/// Dual-layer debounce protection:
/// - This class: 250ms, coalescing scenarios with high-frequency writes to `local_changes` like CSV import / batch delete / migrate
/// - [SyncEngine._scheduleAutoSync]: 2s, coalescing multiple upstream events such as WS reconnect / connectivity recovery / reactive trigger
///
/// Only enabled in BeeCount Cloud (SyncEngine) mode. Local-only / legacy providers
/// (S3 / WebDAV) use snapshot syncing and don't read the local_changes table, making this meaningless here.
class SyncCoordinator {
  final BeeDatabase db;
  final SyncEngine engine;

  StreamSubscription<List<LocalChange>>? _subscription;
  Timer? _debounce;

  SyncCoordinator({required this.db, required this.engine});

  /// Start listening. Safe for repeated calls: cancels old subscription before re-establishing.
  void start() {
    _subscription?.cancel();
    _subscription = (db.select(db.localChanges)
          ..where((c) => c.pushedAt.isNull()))
        .watch()
        .listen(_onUnpushedChanged, onError: (Object e, StackTrace st) {
      logger.warning('SyncCoordinator', 'local_changes watch failed: $e', st);
    });
    logger.info('SyncCoordinator', 'Started: listening for unpushed changes in local_changes');
  }

  void _onUnpushedChanged(List<LocalChange> rows) {
    // No unpushed changes: most likely an echo after markPushed, can be skipped.
    if (rows.isEmpty) return;

    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      logger.info('SyncCoordinator',
          'Detected ${rows.length} unpushed changes, triggering auto sync');
      engine.triggerAutoSync(reason: 'local_change_detected');
    });
  }

  /// Release resources. Used with `ref.onDispose`.
  void dispose() {
    _debounce?.cancel();
    _debounce = null;
    _subscription?.cancel();
    _subscription = null;
  }
}
