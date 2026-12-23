import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/auth_state.dart';

abstract interface class AuthGateway {
  String? get currentUserId;
  String? get currentUserEmail;
  String? get currentAccessToken;
  Stream<AuthChangeEvent> get onAuthEvents;

  Future<void> signInWithEmail(String email, String password);
  Future<void> signUpWithEmail({
    required String email,
    required String password,
    required String displayName,
    String? avatarUrl,
  });
  Future<void> signInWithGoogle();
  Future<void> sendPasswordReset(String email);
  Future<void> signOutLocal();
  Future<UserProfile> loadOrCreateProfile(String userId, String email);
  Future<void> updateProfile({
    required String userId,
    String? displayName,
    String? avatarUrl,
    String? themeMode,
    bool? onboardingCompleted,
  });
  Future<void> deleteAccount(String accessToken);
}
