import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/env/app_env.dart';
import '../../../core/utils/app_logger.dart';
import '../domain/auth_gateway.dart';
import '../domain/auth_state.dart';

final class SupabaseAuthGateway implements AuthGateway {
  SupabaseAuthGateway(this._client, this._env);

  final SupabaseClient _client;
  final AppEnv _env;

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  String? get currentUserEmail => _client.auth.currentUser?.email;

  @override
  String? get currentAccessToken => _client.auth.currentSession?.accessToken;

  @override
  Stream<AuthChangeEvent> get onAuthEvents =>
      _client.auth.onAuthStateChange.map((e) => e.event);

  @override
  Future<void> signInWithEmail(String email, String password) async {
    await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  @override
  Future<void> signUpWithEmail({
    required String email,
    required String password,
    required String displayName,
    String? avatarUrl,
  }) async {
    await _client.auth.signUp(
      email: email.trim(),
      password: password,
      emailRedirectTo: '${_env.apiBaseUrl}/api/auth/callback',
      data: <String, dynamic>{
        'display_name': displayName.trim(),
        'onboarding_completed': true,
        if (avatarUrl != null && avatarUrl.isNotEmpty) 'avatar_url': avatarUrl,
      },
    );
  }

  @override
  Future<void> signInWithGoogle() async {
    await _client.auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: 'beetracker://auth-callback',
      authScreenLaunchMode: LaunchMode.externalApplication,
    );
  }

  @override
  Future<void> sendPasswordReset(String email) async {
    await _client.auth.resetPasswordForEmail(
      email.trim(),
      redirectTo: '${_env.apiBaseUrl}/api/auth/callback',
    );
  }

  @override
  Future<void> signOutLocal() async {
    await _client.auth.signOut(scope: SignOutScope.local);
  }

  @override
  Future<UserProfile> loadOrCreateProfile(String userId, String email) async {
    final existing = await _client
        .from('profiles')
        .select(
          'id, display_name, avatar_url, default_currency, theme_mode, onboarding_completed',
        )
        .eq('id', userId)
        .maybeSingle()
        .timeout(const Duration(seconds: 6));

    if (existing != null) {
      return UserProfile(
        id: userId,
        email: email,
        displayName: (existing['display_name'] as String?) ?? '',
        avatarUrl: existing['avatar_url'] as String?,
        themeMode: (existing['theme_mode'] as String?) ?? 'system',
        onboardingCompleted:
            (existing['onboarding_completed'] as bool?) ?? false,
      );
    }

    final userMeta = _client.auth.currentUser?.userMetadata ?? const {};
    final metaName =
        (userMeta['display_name'] ??
                userMeta['full_name'] ??
                userMeta['name'] ??
                '')
            .toString()
            .trim();
    final metaAvatar = (userMeta['avatar_url'] ?? userMeta['picture'])
        ?.toString();

    await _client
        .from('profiles')
        .upsert({
          'id': userId,
          'display_name': metaName.isEmpty ? null : metaName,
          'avatar_url': metaAvatar,
          'default_currency': 'INR',
          'theme_mode': 'system',
          'onboarding_completed': metaName.isNotEmpty,
        })
        .timeout(const Duration(seconds: 6));

    return UserProfile(
      id: userId,
      email: email,
      displayName: metaName,
      avatarUrl: metaAvatar,
      themeMode: 'system',
      onboardingCompleted: metaName.isNotEmpty,
    );
  }

  @override
  Future<void> updateProfile({
    required String userId,
    String? displayName,
    String? avatarUrl,
    String? themeMode,
    bool? onboardingCompleted,
  }) async {
    final updates = <String, dynamic>{};
    if (displayName != null) updates['display_name'] = displayName.trim();
    if (avatarUrl != null) updates['avatar_url'] = avatarUrl;
    if (themeMode != null) updates['theme_mode'] = themeMode;
    if (onboardingCompleted != null) {
      updates['onboarding_completed'] = onboardingCompleted;
    }
    if (updates.isEmpty) return;

    await _client
        .from('profiles')
        .update(updates)
        .eq('id', userId)
        .timeout(const Duration(seconds: 6));
  }

  @override
  Future<void> deleteAccount(String accessToken) async {
    final uri = Uri.parse('${_env.apiBaseUrl}/api/auth/delete-account');
    final response = await http
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer $accessToken',
            'Content-Type': 'application/json',
          },
        )
        .timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      var message = 'Server error (${response.statusCode})';
      try {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> && decoded['error'] != null) {
          message = decoded['error'].toString();
        }
      } catch (e) {
        AppLogger.warning('AuthGateway', 'Failed to parse delete error: $e');
      }
      throw Exception(message);
    }
  }
}
