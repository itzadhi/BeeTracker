import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../data/db.dart';
import '../../../../data/repositories/base_repository.dart';
import '../../../../providers/auth_flow_provider.dart';
import '../../../../providers/auth_state_machine.dart';
import '../../../../providers/database_providers.dart';
import '../../../../providers/home_startup_preview_provider.dart';
import '../../../../providers/statistics_providers.dart';
import '../../../../providers/sync_providers.dart';
import '../../../../services/cloud/account_isolation_service.dart';
import '../../../../services/cloud/supabase_data_sync_service.dart';
import '../../../../services/system/logger_service.dart';
import '../../../../theme.dart';
import '../../../auth/splash_page.dart';

/// Enter Home only after profile & initial cloud sync (or local fallback on
/// network failure) and a complete snapshot. Shows a fast skeleton while
/// syncing so Home never flashes empty or partial data.
class HomeStartupGate extends ConsumerStatefulWidget {
  const HomeStartupGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<HomeStartupGate> createState() => _HomeStartupGateState();
}

class _HomeStartupGateState extends ConsumerState<HomeStartupGate> {
  BaseRepository? _repository;
  int? _ledger;
  int _generation = 0;
  bool _ready = false;
  bool _entered = false;
  bool _syncing = false;
  Object? _error;

  void _bind(BaseRepository repository, int ledger) {
    _repository = repository;
    _ledger = ledger;
    _error = null;
    final handoff = ref.read(homeStartupPreviewHandoffProvider);
    final currentUserId = _currentSupabaseUserId();
    final lastSynced = ref.read(lastSyncedUserIdProvider);
    final needsInitialSync =
        currentUserId != null && lastSynced != currentUserId;
    _ready = !needsInitialSync && handoff.peek(repository, ledger) != null;
    _syncing = needsInitialSync;
    final generation = ++_generation;
    if (!_ready) {
      _prepare(repository, ledger, generation, runCloudSync: needsInitialSync);
    }
  }

  String? _currentSupabaseUserId() {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  Future<void> _prepare(
    BaseRepository repository,
    int ledger,
    int generation, {
    required bool runCloudSync,
  }) async {
    // Defer state/provider mutations until after the current build frame.
    await Future<void>.microtask(() {});
    if (!mounted || generation != _generation) return;

    var activeLedgerId = ledger;
    try {
      if (runCloudSync) {
        if (mounted) setState(() => _syncing = true);
        final uid = _currentSupabaseUserId();
        final machine = ref.read(authSessionMachineProvider.notifier);
        final sid = ref.read(authSessionMachineProvider).sessionId;
        machine.setSyncing(sid);
        if (uid != null) {
          try {
            final db = ref.read(databaseProvider);
            await AccountIsolationService.ensureIsolatedForUser(db, uid);
            if (!machine.isSessionActive(sid)) return;
            final syncSvc = SupabaseDataSyncService(
              db: db,
              client: Supabase.instance.client,
            );
            final result = await syncSvc
                .syncAll(isCancelled: () => !machine.isSessionActive(sid))
                .timeout(const Duration(seconds: 12));
            if (!mounted || generation != _generation || !machine.isSessionActive(sid)) {
              return;
            }
            activeLedgerId = await _ensureValidActiveLedger(db, activeLedgerId);
            _ledger = activeLedgerId;
            ref.read(lastSyncedUserIdProvider.notifier).state = uid;
            ref.read(lastSyncErrorProvider.notifier).state = null;
            machine.setReady(sid);
            if (result.totalPulled > 0) {
              ref.read(syncGenerationProvider.notifier).state++;
              ref.read(ledgerListRefreshProvider.notifier).state++;
              ref.read(statsRefreshProvider.notifier).state++;
            }
          } catch (e, st) {
            if (!mounted || !machine.isSessionActive(sid)) return;
            logger.error('HomeStartupGate', 'Initial cloud sync failed', e, st);
            ref.read(lastSyncErrorProvider.notifier).state =
                'Could not sync latest cloud data. Showing local records.';
            ref.read(lastSyncedUserIdProvider.notifier).state = uid;
            machine.setReady(sid);
          }
        }
      } else {
        activeLedgerId = await _ensureValidActiveLedger(
          ref.read(databaseProvider),
          activeLedgerId,
        );
        _ledger = activeLedgerId;
      }

      final handoff = ref.read(homeStartupPreviewHandoffProvider);
      var attempts = 0;
      while (mounted && generation == _generation && attempts < 3) {
        attempts++;
        await handoff.prepare(
          repository,
          activeLedgerId,
          ref.read(databaseProvider),
        );
        if (!mounted || generation != _generation) return;
        if (handoff.peek(repository, activeLedgerId) != null) break;
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _syncing = false;
        _ledger = activeLedgerId;
        _ready = true;
      });
      return;
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _syncing = false;
        _error = error;
      });
    }
  }

  /// Automatically selects a valid local ledger if [currentId] does not exist
  /// (e.g., after switching accounts when SQLite autoincrement assigns a new ID).
  Future<int> _ensureValidActiveLedger(BeeDatabase db, int currentId) async {
    final ledgers = await db.select(db.ledgers).get();
    if (ledgers.isEmpty) return currentId;
    final exists = ledgers.any((l) => l.id == currentId);
    if (exists) return currentId;
    final targetId = ledgers.first.id;
    logger.info(
      'HomeStartupGate',
      'Auto-selecting ledger $targetId (previous $currentId not found)',
    );
    if (mounted) {
      ref.read(currentLedgerIdProvider.notifier).state = targetId;
      ref.invalidate(currentLedgerProvider);
      ref.invalidate(ledgersStreamProvider);
    }
    return targetId;
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_entered) return widget.child;
    final repository = ref.watch(repositoryProvider);
    final ledger = ref.watch(currentLedgerIdProvider);
    if (!identical(repository, _repository) || ledger != _ledger) {
      _bind(repository, ledger);
    }
    if (_ready) {
      _entered = true;
      return widget.child;
    }
    if (_error != null) {
      return SplashPage(
        loadError: true,
        onRetry: () => setState(() => _bind(repository, ledger)),
      );
    }
    if (_syncing) {
      return const _HomeLoadingSkeleton();
    }
    return SplashPage(
      loadError: false,
      onRetry: () => setState(() => _bind(repository, ledger)),
    );
  }
}

class _HomeLoadingSkeleton extends StatelessWidget {
  const _HomeLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    final t = BeeTheme.tokensOf(context);
    Widget box({double? width, required double height, double radius = 16}) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: t.card,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
    }

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  box(width: 40, height: 40, radius: 20),
                  const Spacer(),
                  box(width: 40, height: 40, radius: 20),
                  const SizedBox(width: 10),
                  box(width: 40, height: 40, radius: 20),
                ],
              ),
              const SizedBox(height: 16),
              box(height: 210, radius: 20),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: box(height: 42, radius: 21)),
                  const SizedBox(width: 10),
                  Expanded(child: box(height: 42, radius: 21)),
                  const SizedBox(width: 10),
                  box(width: 40, height: 40, radius: 20),
                ],
              ),
              const SizedBox(height: 16),
              box(width: 160, height: 18, radius: 6),
              const SizedBox(height: 12),
              box(height: 74),
              const SizedBox(height: 10),
              box(height: 74),
              const SizedBox(height: 10),
              box(height: 74),
            ],
          ),
        ),
      ),
    );
  }
}
