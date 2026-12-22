import 'package:flutter_cloud_sync/flutter_cloud_sync.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as s;

/// Supabase implementation of CloudAuthService
class SupabaseAuthService implements CloudAuthService {
  final s.SupabaseClient client;

  SupabaseAuthService(this.client);

  @override
  Stream<CloudUser?> get authStateChanges {
    return client.auth.onAuthStateChange.map((event) {
      final u = event.session?.user;
      return u != null ? CloudUser(id: u.id, email: u.email) : null;
    });
  }

  @override
  Future<CloudUser?> get currentUser async {
    final u = client.auth.currentUser;
    if (u == null) return null;
    return CloudUser(id: u.id, email: u.email);
  }

  @override
  Future<void> signOut() => client.auth.signOut();

  @override
  Future<CloudUser> signInWithEmail({
    required String email,
    required String password,
  }) async {
    final res = await client.auth.signInWithPassword(
      email: email,
      password: password,
    );
    final u = res.user!;
    return CloudUser(id: u.id, email: u.email);
  }

  static const String mobileAuthRedirectUrl =
      'https://beetracker-api.vercel.app/api/auth/callback';

  static const String mobileOAuthDeepLink = 'beetracker://auth-callback';

  /// Launches Google OAuth via Supabase Auth and returns to [mobileOAuthDeepLink].
  Future<bool> signInWithGoogle() {
    return client.auth.signInWithOAuth(
      s.OAuthProvider.google,
      redirectTo: mobileOAuthDeepLink,
      authScreenLaunchMode: s.LaunchMode.externalApplication,
    );
  }

  @override
  Future<CloudUser> signUpWithEmail({
    required String email,
    required String password,
  }) async {
    final res = await client.auth.signUp(
      email: email,
      password: password,
      emailRedirectTo: mobileAuthRedirectUrl,
    );
    final u = res.user!;
    return CloudUser(id: u.id, email: u.email);
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    await client.auth.resetPasswordForEmail(
      email,
      redirectTo: mobileAuthRedirectUrl,
    );
  }

  @override
  Future<void> resendEmailVerification({required String email}) async {
    await client.auth.resend(
      type: s.OtpType.signup,
      email: email,
      emailRedirectTo: mobileAuthRedirectUrl,
    );
  }

  /// Updates the current authenticated user's password.
  Future<void> updatePassword({required String newPassword}) async {
    await client.auth.updateUser(s.UserAttributes(password: newPassword));
  }

  /// Refreshes the active session if a refresh token is present.
  Future<CloudUser?> refreshSession() async {
    final res = await client.auth.refreshSession();
    final u = res.user;
    return u != null ? CloudUser(id: u.id, email: u.email) : null;
  }

  /// Deletes the authenticated user's cloud data and account via the
  /// server-side `delete-account` Edge Function, then signs out locally.
  Future<void> deleteAccount() async {
    final session = client.auth.currentSession;
    if (session == null) {
      throw CloudNotAuthenticatedException('User not authenticated');
    }
    final response = await client.functions.invoke('delete-account');
    if (response.status >= 400) {
      throw CloudStorageException(
        'Account deletion failed (${response.status})',
      );
    }
    await client.auth.signOut();
  }
}
