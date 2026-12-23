import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as s;

import '../cloud/offline_sync_queue.dart';
import '../services/cloud/account_isolation_service.dart';
import '../services/system/logger_service.dart';
import 'auth_flow_provider.dart';
import 'avatar_providers.dart';
import 'database_providers.dart';
import 'home_startup_preview_provider.dart';
import 'statistics_providers.dart';
import 'sync_providers.dart';
import 'theme_providers.dart';

enum AuthPhase {
  signedOut,
  signingIn,
  loadingProfile,
  syncing,
  ready,
  signingOut,
}

class AuthSessionState {
  const AuthSessionState({
    required this.phase,
    required this.sessionId,
    this.userId,
    this.email,
    this.error,
  });

  final AuthPhase phase;
  final int sessionId;
  final String? userId;
  final String? email;
  final String? error;

  AuthSessionState copyWith({
    AuthPhase? phase,
    int? sessionId,
    String? userId,
    String? email,
    String? error,
    bool clearUser = false,
    bool clearError = false,
  }) {
    return AuthSessionState(
      phase: phase ?? this.phase,
      sessionId: sessionId ?? this.sessionId,
      userId: clearUser ? null : (userId ?? this.userId),
      email: clearUser ? null : (email ?? this.email),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class AuthSessionMachine extends StateNotifier<AuthSessionState> {
  AuthSessionMachine()
      : super(const AuthSessionState(phase: AuthPhase.signedOut, sessionId: 0));

  bool isSessionActive(int sid) =>
      state.sessionId == sid && state.phase != AuthPhase.signingOut;

  int beginSigningIn() {
    final nextId = state.sessionId + 1;
    state = AuthSessionState(
      phase: AuthPhase.signingIn,
      sessionId: nextId,
    );
    return nextId;
  }

  int onAuthenticated({required String userId, String? email}) {
    if (state.userId == userId &&
        (state.phase == AuthPhase.loadingProfile ||
            state.phase == AuthPhase.syncing ||
            state.phase == AuthPhase.ready)) {
      return state.sessionId;
    }
    final nextId = state.sessionId + 1;
    state = AuthSessionState(
      phase: AuthPhase.loadingProfile,
      sessionId: nextId,
      userId: userId,
      email: email,
    );
    return nextId;
  }

  void setSyncing(int sid) {
    if (!isSessionActive(sid)) return;
    state = state.copyWith(phase: AuthPhase.syncing, clearError: true);
  }

  void setReady(int sid) {
    if (!isSessionActive(sid)) return;
    state = state.copyWith(phase: AuthPhase.ready, clearError: true);
  }

  int beginSigningOut() {
    final nextId = state.sessionId + 1;
    state = state.copyWith(
      phase: AuthPhase.signingOut,
      sessionId: nextId,
      clearError: true,
    );
    return nextId;
  }

  void completeSignedOut() {
    final nextId = state.sessionId + 1;
    state = AuthSessionState(
      phase: AuthPhase.signedOut,
      sessionId: nextId,
    );
  }

  void setError(int sid, String message) {
    if (state.sessionId != sid) return;
    state = state.copyWith(error: message);
  }
}

final authSessionMachineProvider =
    StateNotifierProvider<AuthSessionMachine, AuthSessionState>((ref) {
  return AuthSessionMachine();
});

enum SignOutOutcome { completed, hasUnsyncedChanges }

/// Executes the ordered logout sequence:
/// 1. Cancel in-flight requests/syncs (`beginSigningOut` bumps sessionId)
/// 2. Flush or warn on pending offline changes for this user
/// 3. Clear in-memory stores & query caches
/// 4. Wipe local user SQLite data, avatar files, and user prefs
/// 5. Revoke auth session
/// 6. Reset all status flags
/// 7. Transition state machine to `signedOut`
Future<SignOutOutcome> performOrderedSignOut(
  WidgetRef ref, {
  bool forceDiscardPending = false,
}) async {
  final machine = ref.read(authSessionMachineProvider.notifier);
  final prevUserId = ref.read(authSessionMachineProvider).userId ??
      ref.read(currentAuthUserProvider).valueOrNull?.id;

  // Step 1: Enter signingOut and bump sessionId so in-flight syncs abort.
  machine.beginSigningOut();

  // Step 2: Check pending offline changes for this user.
  final pending = await OfflineSyncQueue.getPendingLedgerIds(userId: prevUserId);
  if (pending.isNotEmpty && !forceDiscardPending) {
    final syncSvc = ref.read(syncServiceProvider);
    var syncedAll = true;
    for (final ledgerId in pending) {
      try {
        await syncSvc.uploadCurrentLedger(ledgerId: ledgerId);
        await OfflineSyncQueue.remove(ledgerId, userId: prevUserId);
      } catch (e) {
        logger.warning('SignOut', 'Pending sync failed for ledger $ledgerId: $e');
        syncedAll = false;
        break;
      }
    }
    if (!syncedAll) {
      // Restore active userId so user can retry or confirm discard.
      if (prevUserId != null) {
        machine.onAuthenticated(userId: prevUserId);
      }
      return SignOutOutcome.hasUnsyncedChanges;
    }
  }

  // Step 3: Clear in-memory stores and query caches.
  ref.read(homeStartupPreviewHandoffProvider).clear();
  ref.read(syncServiceProvider).clearStatusCache();

  // Step 4: Delete user's local SQLite data, offline queue, and cached files.
  await AccountIsolationService.clearLocalUserData(
    ref.read(databaseProvider),
    previousUserId: prevUserId,
  );

  // Step 5: Revoke session.
  try {
    final auth = await ref.read(authServiceProvider.future);
    await auth.signOut();
  } catch (e) {
    logger.warning('SignOut', 'CloudAuthService.signOut warning: $e');
  }
  try {
    await s.Supabase.instance.client.auth.signOut();
  } catch (e) {
    logger.warning('SignOut', 'Supabase signOut warning: $e');
  }

  // Step 6: Reset all status flags and UI state.
  ref.read(lastSyncErrorProvider.notifier).state = null;
  ref.read(syncErrorProvider.notifier).state = null;
  ref.read(pendingSyncCountProvider.notifier).state = 0;
  ref.read(lastSyncedUserIdProvider.notifier).state = null;
  ref.read(currentLedgerIdProvider.notifier).state = 1;
  ref.read(displayNameProvider.notifier).state = '';
  ref.read(avatarRefreshProvider.notifier).state++;
  ref.read(syncStatusRefreshProvider.notifier).state++;
  ref.read(ledgerListRefreshProvider.notifier).state++;
  ref.read(statsRefreshProvider.notifier).state++;
  ref.invalidate(currentLedgerProvider);
  ref.invalidate(ledgersStreamProvider);
  ref.invalidate(authProfileBootstrapProvider);

  // Step 7: Transition to signedOut.
  machine.completeSignedOut();
  return SignOutOutcome.completed;
}
