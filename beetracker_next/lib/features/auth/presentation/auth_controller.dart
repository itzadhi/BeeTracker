import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

import '../../../core/env/app_env.dart';
import '../../../core/storage/user_database.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/utils/app_logger.dart';
import '../../sync/data/sync_engine.dart';
import '../../sync/domain/sync_state.dart';
import '../../transactions/presentation/finance_providers.dart';
import '../data/supabase_auth_gateway.dart';
import '../domain/auth_gateway.dart';
import '../domain/auth_state.dart';

final appEnvProvider = Provider<AppEnv>((ref) => AppEnv.load());

final userDatabaseManagerProvider = Provider<UserDatabaseManager>(
  (ref) => UserDatabaseManager(),
);

final authGatewayProvider = Provider<AuthGateway>(
  (ref) =>
      SupabaseAuthGateway(Supabase.instance.client, ref.watch(appEnvProvider)),
);

final authControllerProvider = NotifierProvider<AuthController, AuthState>(
  AuthController.new,
);

final syncStateProvider = NotifierProvider<SyncController, SyncState>(
  SyncController.new,
);

final class SyncController extends Notifier<SyncState> {
  @override
  SyncState build() => const SyncState.initial();

  void setStateDirect(SyncState next) => state = next;
  void reset() => state = const SyncState.initial();
}

/// Single source of truth for authentication, user isolation, and sync.
class AuthController extends Notifier<AuthState> {
  StreamSubscription<AuthChangeEvent>? _authSub;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  String? _lastActiveUserId;
  Future<void>? _inFlightHydrate;
  String? _hydratingUserId;

  @override
  AuthState build() {
    ref.onDispose(() {
      unawaited(_authSub?.cancel());
      unawaited(_connSub?.cancel());
    });

    final gateway = ref.watch(authGatewayProvider);
    _authSub?.cancel();
    _authSub = gateway.onAuthEvents.listen((event) {
      if (event == AuthChangeEvent.signedIn ||
          event == AuthChangeEvent.tokenRefreshed ||
          event == AuthChangeEvent.userUpdated) {
        final uid = gateway.currentUserId;
        if (uid != null &&
            (state.userId != uid || state.phase == AuthPhase.signedOut)) {
          unawaited(hydrateSession());
        }
      } else if (event == AuthChangeEvent.signedOut) {
        if (state.phase != AuthPhase.signedOut &&
            state.phase != AuthPhase.signingOut) {
          unawaited(signOut(forceDiscardPending: true));
        }
      }
    });

    final uid = gateway.currentUserId;
    if (uid != null) {
      Future<void>.microtask(hydrateSession);
      return AuthState(
        phase: AuthPhase.loadingProfile,
        sessionEpoch: 1,
        userId: uid,
      );
    }

    return const AuthState.signedOut();
  }

  bool isSessionValid(int epoch, String userId) =>
      state.sessionEpoch == epoch &&
      state.userId == userId &&
      state.phase != AuthPhase.signedOut &&
      state.phase != AuthPhase.signingOut;

  SyncEngine _createSyncEngine() {
    return SyncEngine(
      client: Supabase.instance.client,
      dbManager: ref.read(userDatabaseManagerProvider),
      env: ref.read(appEnvProvider),
      isSessionValid: isSessionValid,
    );
  }

  Future<void> hydrateSession() {
    final uid = ref.read(authGatewayProvider).currentUserId;
    if (uid != null && _inFlightHydrate != null && _hydratingUserId == uid) {
      return _inFlightHydrate!;
    }
    _hydratingUserId = uid;
    final future = _hydrateSessionInternal().whenComplete(() {
      _inFlightHydrate = null;
      _hydratingUserId = null;
    });
    _inFlightHydrate = future;
    return future;
  }

  Future<void> _hydrateSessionInternal() async {
    final gateway = ref.read(authGatewayProvider);
    final userId = gateway.currentUserId;
    final email = gateway.currentUserEmail ?? '';
    if (userId == null) {
      state = AuthState.signedOut(sessionEpoch: state.sessionEpoch + 1);
      return;
    }

    final dbManager = ref.read(userDatabaseManagerProvider);
    if (_lastActiveUserId != null && _lastActiveUserId != userId) {
      AppLogger.info(
        'Auth',
        'Account switched; wiping previous local cache before opening new user.',
      );
      await dbManager.wipeUser(_lastActiveUserId!);
    }
    _lastActiveUserId = userId;

    final epoch = state.sessionEpoch + 1;
    state = AuthState(
      phase: AuthPhase.loadingProfile,
      sessionEpoch: epoch,
      userId: userId,
    );

    try {
      await dbManager.openForUser(userId);
      final profile = await gateway.loadOrCreateProfile(userId, email);
      if (state.sessionEpoch != epoch) return;

      await ref
          .read(themeModeProvider.notifier)
          .setMode(ThemeModeController.fromStorage(profile.themeMode));

      state = state.copyWith(
        phase: AuthPhase.syncing,
        profile: profile,
        clearError: true,
      );

      await runSync();
      if (state.sessionEpoch != epoch) return;

      await _connSub?.cancel();
      _connSub = Connectivity().onConnectivityChanged.listen((results) {
        final online = results.any((r) => r != ConnectivityResult.none);
        if (online && isSessionValid(epoch, userId)) {
          unawaited(runSync());
        }
      });

      state = state.copyWith(phase: AuthPhase.ready);
    } catch (e) {
      AppLogger.error('Auth', 'Session hydration failed', e);
      if (state.sessionEpoch != epoch) return;
      state = state.copyWith(
        phase: AuthPhase.ready,
        errorMessage: 'Loaded offline data. Cloud sync will retry shortly.',
      );
    }
  }

  Future<void> runSync() async {
    final userId = state.userId;
    final epoch = state.sessionEpoch;
    if (userId == null || !isSessionValid(epoch, userId)) return;

    final syncCtrl = ref.read(syncStateProvider.notifier);
    final currentSync = ref.read(syncStateProvider);
    syncCtrl.setStateDirect(
      currentSync.copyWith(status: SyncStatus.syncing, clearError: true),
    );

    final engine = _createSyncEngine();
    try {
      await engine.syncAll(userId: userId, sessionEpoch: epoch);
      if (!isSessionValid(epoch, userId)) return;

      final pending = await engine.pendingQueueCount(userId);
      final latency = await engine.checkHeartbeatLatencyMs();
      if (!isSessionValid(epoch, userId)) return;

      ref.invalidate(ledgersProvider);
      ref.invalidate(categoriesProvider);
      ref.invalidate(homeSummaryProvider);
      ref.invalidate(budgetsProvider);
      ref.invalidate(recurringProvider);

      syncCtrl.setStateDirect(
        SyncState(
          status: SyncStatus.synced,
          pendingCount: pending,
          lastSyncedAt: DateTime.now(),
          heartbeatLatencyMs: latency,
          heartbeatOnline: latency != null,
        ),
      );
    } catch (e) {
      AppLogger.warning('Sync', 'Sync failed: $e');
      if (!isSessionValid(epoch, userId)) return;
      final isOffline = SyncEngine.isOfflineError(e);
      syncCtrl.setStateDirect(
        ref
            .read(syncStateProvider)
            .copyWith(
              status: isOffline ? SyncStatus.offline : SyncStatus.error,
              errorMessage: isOffline
                  ? 'Offline. Saved locally; tap Retry when online.'
                  : 'Sync failed. Saved locally; tap Retry.',
            ),
      );
    }
  }

  Future<void> signInWithEmail(String email, String password) async {
    final nextEpoch = state.sessionEpoch + 1;
    state = AuthState(phase: AuthPhase.signingIn, sessionEpoch: nextEpoch);
    try {
      await ref.read(authGatewayProvider).signInWithEmail(email, password);
      await hydrateSession();
    } catch (e) {
      state = AuthState.signedOut(
        sessionEpoch: nextEpoch + 1,
        errorMessage: _friendlyAuthError(e),
      );
      rethrow;
    }
  }

  Future<void> signUpWithEmail({
    required String email,
    required String password,
    required String displayName,
    String? avatarUrl,
  }) async {
    final nextEpoch = state.sessionEpoch + 1;
    state = AuthState(phase: AuthPhase.signingIn, sessionEpoch: nextEpoch);
    try {
      await ref
          .read(authGatewayProvider)
          .signUpWithEmail(
            email: email,
            password: password,
            displayName: displayName,
            avatarUrl: avatarUrl,
          );
      if (ref.read(authGatewayProvider).currentUserId != null) {
        await hydrateSession();
      } else {
        state = AuthState.signedOut(sessionEpoch: nextEpoch + 1);
      }
    } catch (e) {
      state = AuthState.signedOut(
        sessionEpoch: nextEpoch + 1,
        errorMessage: _friendlyAuthError(e),
      );
      rethrow;
    }
  }

  Future<void> signInWithGoogle() async {
    final nextEpoch = state.sessionEpoch + 1;
    state = AuthState(phase: AuthPhase.signingIn, sessionEpoch: nextEpoch);
    try {
      await ref.read(authGatewayProvider).signInWithGoogle();
    } catch (e) {
      state = AuthState.signedOut(
        sessionEpoch: nextEpoch + 1,
        errorMessage: _friendlyAuthError(e),
      );
      rethrow;
    }
  }

  Future<void> completeOnboarding({
    required String displayName,
    String? avatarUrl,
  }) async {
    final userId = state.userId;
    final profile = state.profile;
    if (userId == null || profile == null) return;
    await ref
        .read(authGatewayProvider)
        .updateProfile(
          userId: userId,
          displayName: displayName,
          avatarUrl: avatarUrl,
          onboardingCompleted: true,
        );
    state = state.copyWith(
      profile: profile.copyWith(
        displayName: displayName.trim(),
        avatarUrl: avatarUrl,
        onboardingCompleted: true,
      ),
    );
    unawaited(runSync());
  }

  Future<void> updateThemeAndSync(ThemeMode mode) async {
    await ref.read(themeModeProvider.notifier).setMode(mode);
    final userId = state.userId;
    final profile = state.profile;
    if (userId != null && profile != null) {
      final modeStr = ThemeModeController.toStorage(mode);
      state = state.copyWith(profile: profile.copyWith(themeMode: modeStr));
      try {
        await ref
            .read(authGatewayProvider)
            .updateProfile(userId: userId, themeMode: modeStr);
      } catch (e) {
        AppLogger.warning('Theme', 'Failed to sync theme to profile: $e');
      }
    }
  }

  Future<void> signOut({bool forceDiscardPending = false}) async {
    final prevUserId = state.userId;
    final nextEpoch = state.sessionEpoch + 1;
    unawaited(_connSub?.cancel());
    _connSub = null;
    state = AuthState(
      phase: AuthPhase.signingOut,
      sessionEpoch: nextEpoch,
      userId: prevUserId,
    );

    final dbManager = ref.read(userDatabaseManagerProvider);
    if (prevUserId != null && !forceDiscardPending && dbManager.isOpen) {
      try {
        await _createSyncEngine().syncAll(
          userId: prevUserId,
          sessionEpoch: nextEpoch,
        );
      } catch (e) {
        AppLogger.warning('Auth', 'Pre-logout sync skipped: $e');
      }
    }

    if (prevUserId != null) {
      await dbManager.wipeUser(prevUserId);
    } else {
      await dbManager.close();
    }

    _lastActiveUserId = null;
    ref.read(syncStateProvider.notifier).reset();
    try {
      await ref.read(authGatewayProvider).signOutLocal();
    } catch (e) {
      AppLogger.warning('Auth', 'signOutLocal warning: $e');
    }
    state = AuthState.signedOut(sessionEpoch: nextEpoch + 1);
  }

  Future<void> deleteAccount() async {
    final token = ref.read(authGatewayProvider).currentAccessToken;
    if (token == null || token.isEmpty) {
      throw StateError('Please sign in again before deleting your account.');
    }
    await ref.read(authGatewayProvider).deleteAccount(token);
    await signOut(forceDiscardPending: true);
  }

  static String _friendlyAuthError(Object error) {
    final msg = error.toString().toLowerCase();
    if (msg.contains('invalid login credentials')) {
      return 'Incorrect email or password.';
    }
    if (msg.contains('user already registered')) {
      return 'An account with this email already exists.';
    }
    if (msg.contains('network') || msg.contains('socket')) {
      return 'No internet connection. Please check your network.';
    }
    return 'Authentication failed. Please try again.';
  }
}
