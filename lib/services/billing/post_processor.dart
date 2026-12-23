import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../cloud/offline_sync_queue.dart';
import '../../providers.dart';
import '../../providers/auth_state_machine.dart';
import '../../cloud/sync/sync_engine.dart';
import '../attachment_service.dart';
import '../system/logger_service.dart';

/// Unified post-processing service after data changes
///
/// Two types of methods:
/// - `run` series: used after transaction creation, refreshes stats + optional refresh tags/attachments + syncs
/// - `sync` series: used after other data changes (categories, accounts, etc.), syncs only
class PostProcessor {
  // ============ Complete processing after transaction ============

  /// Used by UI layer (WidgetRef)
  static Future<void> run(
    WidgetRef ref, {
    required int ledgerId,
    bool tags = false,
    bool attachments = false,
  }) async {
    ref.read(statsRefreshProvider.notifier).state++;
    if (tags) ref.read(tagListRefreshProvider.notifier).state++;
    if (attachments) ref.read(attachmentListRefreshProvider.notifier).state++;
    await _doSync(ref, ledgerId);
  }

  /// Used by background services (ProviderContainer)
  static Future<void> runC(
    ProviderContainer c, {
    required int ledgerId,
    bool tags = false,
    bool attachments = false,
  }) async {
    c.read(statsRefreshProvider.notifier).state++;
    if (tags) c.read(tagListRefreshProvider.notifier).state++;
    if (attachments) c.read(attachmentListRefreshProvider.notifier).state++;
    await _doSyncC(c, ledgerId);
  }

  /// Used inside Provider (Ref)
  static Future<void> runR(
    Ref ref, {
    required int ledgerId,
    bool tags = false,
    bool attachments = false,
  }) async {
    ref.read(statsRefreshProvider.notifier).state++;
    if (tags) ref.read(tagListRefreshProvider.notifier).state++;
    if (attachments) ref.read(attachmentListRefreshProvider.notifier).state++;
    await _doSyncR(ref, ledgerId);
  }

  // ============ Sync only ============

  /// UI 层使用（WidgetRef）
  static Future<void> sync(WidgetRef ref, {required int ledgerId}) =>
      _doSync(ref, ledgerId);

  /// Used by background services (ProviderContainer)
  static Future<void> syncC(ProviderContainer c, {required int ledgerId}) =>
      _doSyncC(c, ledgerId);

  /// Used inside Provider (Ref)
  static Future<void> syncR(Ref ref, {required int ledgerId}) =>
      _doSyncR(ref, ledgerId);

  // ============ Post-processing after cloud download (refresh only, does not trigger sync) ============

  /// Processing after cloud download: refresh stats and UI state, but do not trigger sync upload
  /// UI layer usage (WidgetRef)
  static void runAfterDownload(WidgetRef ref) {
    ref.read(statsRefreshProvider.notifier).state++;
    ref.read(syncStatusRefreshProvider.notifier).state++;
    ref.read(ledgerListRefreshProvider.notifier).state++;
    ref.read(categoryListRefreshProvider.notifier).state++;
    ref.read(tagListRefreshProvider.notifier).state++;
    ref.read(attachmentListRefreshProvider.notifier).state++;
    logger.info('PostProcessor', 'Refresh completed after cloud download');
  }

  /// Processing after cloud download: refresh stats and UI state, but do not trigger sync upload
  /// Used by background services (ProviderContainer)
  static void runAfterDownloadC(ProviderContainer c) {
    c.read(statsRefreshProvider.notifier).state++;
    c.read(syncStatusRefreshProvider.notifier).state++;
    c.read(ledgerListRefreshProvider.notifier).state++;
    c.read(categoryListRefreshProvider.notifier).state++;
    c.read(tagListRefreshProvider.notifier).state++;
    c.read(attachmentListRefreshProvider.notifier).state++;
    logger.info('PostProcessor', 'Refresh completed after cloud download');
  }

  // ============ Internal sync implementation ============

  static Future<void> _syncCloud(
      SyncEngine sync, int ledgerId, void Function() refresh) async {
    try {
      final result = await sync.sync(ledgerId: ledgerId.toString());
      if (result.hasError) {
        logger.error('PostProcessor', 'BeeCount Cloud automatic sync failed', result.error);
      } else {
        logger.info('PostProcessor', 'BeeCount Cloud automatic sync completed',
            'ledgerId=$ledgerId, pushed=${result.pushed}, pulled=${result.pulled}');
      }
      refresh();
    } catch (e, st) {
      logger.error('PostProcessor', 'BeeCount Cloud automatic sync failed', e, st);
    }
  }

  static Future<void> _doSync(WidgetRef ref, int ledgerId) async {
    final sync = ref.read(syncServiceProvider);
    try {
      sync.markLocalChanged(ledgerId: ledgerId);
    } catch (_) {}

    ref.read(syncStatusRefreshProvider.notifier).state++;
    ref.read(ledgerListRefreshProvider.notifier).state++;

    // BeeCount Cloud：始终自动双向同步
    if (sync is SyncEngine) {
      final refresh = ref.read(syncStatusRefreshProvider.notifier);
      Future(() => _syncCloud(sync, ledgerId, () => refresh.state++));
      return;
    }

    // Default to background cloud sync with offline queue & retry
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('auto_sync') ?? true) {
      final refresh = ref.read(syncStatusRefreshProvider.notifier);
      final errNotifier = ref.read(syncErrorProvider.notifier);
      final countNotifier = ref.read(pendingSyncCountProvider.notifier);
      final machine = ref.read(authSessionMachineProvider.notifier);
      final sid = ref.read(authSessionMachineProvider).sessionId;
      final uid = ref.read(authSessionMachineProvider).userId ??
          ref.read(currentAuthUserProvider).valueOrNull?.id;
      OfflineSyncQueue.ensureConnectivityListener(
        onOnline: () => OfflineSyncQueue.flush(
          userId: uid,
          isCancelled: () => !machine.isSessionActive(sid),
          uploadFn: (id) => sync.uploadCurrentLedger(ledgerId: id),
          onCountChanged: (c) => countNotifier.state = c,
          onErrorChanged: (e) => errNotifier.state = e,
        ),
      );
      Future(() async {
        if (!machine.isSessionActive(sid)) return;
        await OfflineSyncQueue.enqueue(
          ledgerId,
          userId: uid,
          onCountChanged: (c) => countNotifier.state = c,
        );
        await OfflineSyncQueue.flush(
          userId: uid,
          isCancelled: () => !machine.isSessionActive(sid),
          uploadFn: (id) => sync.uploadCurrentLedger(ledgerId: id),
          onCountChanged: (c) => countNotifier.state = c,
          onErrorChanged: (e) => errNotifier.state = e,
        );
        refresh.state++;
      });
    }
  }

  static Future<void> _doSyncC(ProviderContainer c, int ledgerId) async {
    final sync = c.read(syncServiceProvider);
    try {
      sync.markLocalChanged(ledgerId: ledgerId);
    } catch (_) {}

    c.read(syncStatusRefreshProvider.notifier).state++;
    c.read(ledgerListRefreshProvider.notifier).state++;

    // BeeCount Cloud：始终自动双向同步
    if (sync is SyncEngine) {
      final refresh = c.read(syncStatusRefreshProvider.notifier);
      Future(() => _syncCloud(sync, ledgerId, () => refresh.state++));
      return;
    }

    // Default to background cloud sync with offline queue & retry
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('auto_sync') ?? true) {
      final refresh = c.read(syncStatusRefreshProvider.notifier);
      final errNotifier = c.read(syncErrorProvider.notifier);
      final countNotifier = c.read(pendingSyncCountProvider.notifier);
      final machine = c.read(authSessionMachineProvider.notifier);
      final sid = c.read(authSessionMachineProvider).sessionId;
      final uid = c.read(authSessionMachineProvider).userId ??
          c.read(currentAuthUserProvider).valueOrNull?.id;
      Future(() async {
        if (!machine.isSessionActive(sid)) return;
        await OfflineSyncQueue.enqueue(
          ledgerId,
          userId: uid,
          onCountChanged: (count) => countNotifier.state = count,
        );
        await OfflineSyncQueue.flush(
          userId: uid,
          isCancelled: () => !machine.isSessionActive(sid),
          uploadFn: (id) => sync.uploadCurrentLedger(ledgerId: id),
          onCountChanged: (count) => countNotifier.state = count,
          onErrorChanged: (e) => errNotifier.state = e,
        );
        refresh.state++;
      });
    }
  }

  static Future<void> _doSyncR(Ref ref, int ledgerId) async {
    final sync = ref.read(syncServiceProvider);
    try {
      sync.markLocalChanged(ledgerId: ledgerId);
    } catch (_) {}

    ref.read(syncStatusRefreshProvider.notifier).state++;
    ref.read(ledgerListRefreshProvider.notifier).state++;

    // BeeCount Cloud：始终自动双向同步
    if (sync is SyncEngine) {
      final refresh = ref.read(syncStatusRefreshProvider.notifier);
      Future(() => _syncCloud(sync, ledgerId, () => refresh.state++));
      return;
    }

    // Default to background cloud sync with offline queue & retry
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('auto_sync') ?? true) {
      final refresh = ref.read(syncStatusRefreshProvider.notifier);
      final errNotifier = ref.read(syncErrorProvider.notifier);
      final countNotifier = ref.read(pendingSyncCountProvider.notifier);
      final machine = ref.read(authSessionMachineProvider.notifier);
      final sid = ref.read(authSessionMachineProvider).sessionId;
      final uid = ref.read(authSessionMachineProvider).userId ??
          ref.read(currentAuthUserProvider).valueOrNull?.id;
      OfflineSyncQueue.ensureConnectivityListener(
        onOnline: () => OfflineSyncQueue.flush(
          userId: uid,
          isCancelled: () => !machine.isSessionActive(sid),
          uploadFn: (id) => sync.uploadCurrentLedger(ledgerId: id),
          onCountChanged: (c) => countNotifier.state = c,
          onErrorChanged: (e) => errNotifier.state = e,
        ),
      );
      Future(() async {
        if (!machine.isSessionActive(sid)) return;
        await OfflineSyncQueue.enqueue(
          ledgerId,
          userId: uid,
          onCountChanged: (c) => countNotifier.state = c,
        );
        await OfflineSyncQueue.flush(
          userId: uid,
          isCancelled: () => !machine.isSessionActive(sid),
          uploadFn: (id) => sync.uploadCurrentLedger(ledgerId: id),
          onCountChanged: (c) => countNotifier.state = c,
          onErrorChanged: (e) => errNotifier.state = e,
        );
        refresh.state++;
      });
    }
  }
}
