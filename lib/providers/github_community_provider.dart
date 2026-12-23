import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/github/github_community_models.dart';
import '../services/github/github_community_service.dart';
import '../services/github/github_token_store.dart';
import '../services/system/logger_service.dart';
import '../styles/header_skins.dart';
import 'theme_providers.dart';

enum GitHubCommunityErrorKind {
  none,
  invalidToken,
  rateLimited,
  network,
}

class GitHubCommunityState {
  const GitHubCommunityState({
    this.initialized = false,
    this.token,
    this.profile,
    this.loading = false,
    this.tokenInvalid = false,
    this.errorKind = GitHubCommunityErrorKind.none,
    this.errorDetail,
    this.prefs = const GitHubRewardPreferences(),
  });

  final bool initialized;
  final String? token;
  final GitHubCommunityProfile? profile;
  final bool loading;
  final bool tokenInvalid;
  final GitHubCommunityErrorKind errorKind;
  final String? errorDetail;
  final GitHubRewardPreferences prefs;

  bool get hasToken => token != null && token!.trim().isNotEmpty;
  bool get isBound => hasToken && !tokenInvalid && profile != null;

  String get maskedToken =>
      token == null ? '' : GitHubTokenStore.maskToken(token!);

  GitHubHonorTier get activeTier =>
      isBound ? profile!.primaryTier : GitHubHonorTier.none;

  Set<String> get unlockedCommunitySkinIds =>
      isBound ? profile!.unlockedCommunitySkinIds : const <String>{};

  bool isCommunitySkinUnlocked(String skinId) => true;

  GitHubCommunityState copyWith({
    bool? initialized,
    String? token,
    bool clearToken = false,
    GitHubCommunityProfile? profile,
    bool clearProfile = false,
    bool? loading,
    bool? tokenInvalid,
    GitHubCommunityErrorKind? errorKind,
    String? errorDetail,
    bool clearError = false,
    GitHubRewardPreferences? prefs,
  }) =>
      GitHubCommunityState(
        initialized: initialized ?? this.initialized,
        token: clearToken ? null : (token ?? this.token),
        profile: clearProfile ? null : (profile ?? this.profile),
        loading: loading ?? this.loading,
        tokenInvalid: tokenInvalid ?? this.tokenInvalid,
        errorKind: clearError
            ? GitHubCommunityErrorKind.none
            : (errorKind ?? this.errorKind),
        errorDetail: clearError ? null : (errorDetail ?? this.errorDetail),
        prefs: prefs ?? this.prefs,
      );
}

final githubCommunityServiceProvider =
    Provider<GitHubCommunityService>((ref) => GitHubCommunityService());

final githubCommunityProvider =
    StateNotifierProvider<GitHubCommunityNotifier, GitHubCommunityState>(
  (ref) => GitHubCommunityNotifier(ref),
);

class GitHubCommunityNotifier extends StateNotifier<GitHubCommunityState> {
  GitHubCommunityNotifier(this._ref) : super(const GitHubCommunityState()) {
    unawaited(_load());
  }

  final Ref _ref;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeSet(GitHubCommunityState next) {
    if (!_disposed) state = next;
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait<dynamic>([
        GitHubTokenStore.getToken(),
        GitHubTokenStore.getCachedProfile(),
        GitHubTokenStore.getRewardPreferences(),
        GitHubTokenStore.isTokenMarkedInvalid(),
      ]);
      final token = results[0] as String?;
      final cached = results[1] as GitHubCommunityProfile?;
      final prefs = results[2] as GitHubRewardPreferences;
      final invalid = results[3] as bool;

      _safeSet(state.copyWith(
        initialized: true,
        token: token,
        clearToken: token == null,
        profile: cached,
        clearProfile: cached == null,
        tokenInvalid: invalid,
        prefs: prefs,
      ));

      _reconcileActiveCommunitySkin();

      // Silently refresh when cache exceeds 24 hours and Token is valid
      if (token != null && !invalid) {
        final stale = cached == null ||
            DateTime.now().difference(cached.fetchedAt) >
                GitHubTokenStore.cacheTtl;
        if (stale) {
          unawaited(refresh(silent: true));
        }
      }
    } catch (e) {
      logger.warning('GitHubCommunity', 'Failed to load state: $e');
      _safeSet(state.copyWith(initialized: true));
    }
  }

  /// Verify and save user-entered GitHub PAT, then fetch full community identity and cross-project contributions on success.
  Future<bool> saveAndVerifyToken(String rawToken) async {
    final trimmed = rawToken.trim();
    if (trimmed.isEmpty) return false;
    _safeSet(state.copyWith(loading: true, clearError: true));
    try {
      final service = _ref.read(githubCommunityServiceProvider);
      final profile = await service.verifyAndFetchProfile(trimmed);
      await GitHubTokenStore.saveToken(trimmed);
      await GitHubTokenStore.saveCachedProfile(profile);
      await GitHubTokenStore.markTokenInvalid(false);
      _safeSet(state.copyWith(
        initialized: true,
        token: trimmed,
        profile: profile,
        loading: false,
        tokenInvalid: false,
        clearError: true,
      ));
      _reconcileActiveCommunitySkin();
      return true;
    } on GitHubTokenInvalidException catch (e) {
      _safeSet(state.copyWith(
        loading: false,
        errorKind: GitHubCommunityErrorKind.invalidToken,
        errorDetail: e.message,
      ));
      return false;
    } on GitHubRateLimitExceededException catch (e) {
      _safeSet(state.copyWith(
        loading: false,
        errorKind: GitHubCommunityErrorKind.rateLimited,
        errorDetail: e.message,
      ));
      return false;
    } catch (e) {
      logger.warning('GitHubCommunity', 'Verify token failed: $e');
      _safeSet(state.copyWith(
        loading: false,
        errorKind: GitHubCommunityErrorKind.network,
        errorDetail: e.toString(),
      ));
      return false;
    }
  }

  /// Re-fetch community identity, 6-repo contributions, and donation records for the currently saved Token.
  Future<bool> refresh({bool silent = false}) async {
    final token = state.token ?? await GitHubTokenStore.getToken();
    if (token == null || token.isEmpty) return false;
    if (!silent) {
      _safeSet(state.copyWith(loading: true, clearError: true));
    }
    try {
      final service = _ref.read(githubCommunityServiceProvider);
      final profile = await service.verifyAndFetchProfile(token);
      await GitHubTokenStore.saveCachedProfile(profile);
      await GitHubTokenStore.markTokenInvalid(false);
      _safeSet(state.copyWith(
        token: token,
        profile: profile,
        loading: false,
        tokenInvalid: false,
        clearError: true,
      ));
      _reconcileActiveCommunitySkin();
      return true;
    } on GitHubTokenInvalidException catch (e) {
      await GitHubTokenStore.markTokenInvalid(true);
      _safeSet(state.copyWith(
        loading: false,
        tokenInvalid: true,
        errorKind: GitHubCommunityErrorKind.invalidToken,
        errorDetail: e.message,
      ));
      _reconcileActiveCommunitySkin();
      return false;
    } on GitHubRateLimitExceededException catch (e) {
      if (!silent) {
        _safeSet(state.copyWith(
          loading: false,
          errorKind: GitHubCommunityErrorKind.rateLimited,
          errorDetail: e.message,
        ));
      }
      return false;
    } catch (e) {
      logger.warning('GitHubCommunity', 'Refresh failed: $e');
      if (!silent) {
        _safeSet(state.copyWith(
          loading: false,
          errorKind: GitHubCommunityErrorKind.network,
          errorDetail: e.toString(),
        ));
      }
      return false;
    }
  }

  /// Update rate quota in cache (for check updates and other requests to sync along).
  void updateRateLimit(GitHubRateLimit rateLimit) {
    final current = state.profile;
    if (current == null) return;
    final updated = current.copyWith(rateLimit: rateLimit);
    _safeSet(state.copyWith(profile: updated));
    unawaited(GitHubTokenStore.saveCachedProfile(updated));
  }

  /// Called when external requests (like check updates) encounter HTTP 401, marks Token as invalid and falls back community skin.
  Future<void> markTokenUnauthorized() async {
    if (!state.hasToken) return;
    await GitHubTokenStore.markTokenInvalid(true);
    _safeSet(state.copyWith(
      tokenInvalid: true,
      errorKind: GitHubCommunityErrorKind.invalidToken,
    ));
    _reconcileActiveCommunitySkin();
  }

  /// Clear saved Token and cleanly fall back all community reward decorations and community skins.
  Future<void> clearToken() async {
    await GitHubTokenStore.clearTokenAndProfile();
    _safeSet(state.copyWith(
      clearToken: true,
      clearProfile: true,
      loading: false,
      tokenInvalid: false,
      clearError: true,
    ));
    _reconcileActiveCommunitySkin();
  }

  Future<void> updatePreferences({
    bool? showHaloAndBadge,
    bool? showCustomGreeting,
    bool? showPosterStamp,
  }) async {
    final next = state.prefs.copyWith(
      showHaloAndBadge: showHaloAndBadge,
      showCustomGreeting: showCustomGreeting,
      showPosterStamp: showPosterStamp,
    );
    _safeSet(state.copyWith(prefs: next));
    await GitHubTokenStore.saveRewardPreferences(next);
  }

  /// If currently using community collection skin but unlinked/invalid, automatically fall back to solid color and restore user's custom theme color.
  void _reconcileActiveCommunitySkin() {
    try {
      final activeId = _ref.read(headerSkinProvider);
      if (kAllCommunitySkinIds.contains(activeId) &&
          !state.isCommunitySkinUnlocked(activeId)) {
        applyHeaderSkinWith(_ref.read, kHeaderSkinNone);
      }
    } catch (_) {}
  }
}
