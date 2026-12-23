import 'package:flutter/foundation.dart';

enum AuthPhase {
  signedOut,
  signingIn,
  loadingProfile,
  syncing,
  ready,
  signingOut,
}

@immutable
final class UserProfile {
  const UserProfile({
    required this.id,
    required this.email,
    required this.displayName,
    required this.avatarUrl,
    required this.themeMode,
    required this.onboardingCompleted,
  });

  final String id;
  final String email;
  final String displayName;
  final String? avatarUrl;
  final String themeMode;
  final bool onboardingCompleted;

  bool get needsOnboarding =>
      !onboardingCompleted || displayName.trim().isEmpty;

  String get initials {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) {
      return email.isNotEmpty ? email[0].toUpperCase() : 'B';
    }
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length >= 2 && parts[1].isNotEmpty) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return trimmed[0].toUpperCase();
  }

  UserProfile copyWith({
    String? displayName,
    String? avatarUrl,
    String? themeMode,
    bool? onboardingCompleted,
  }) {
    return UserProfile(
      id: id,
      email: email,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      themeMode: themeMode ?? this.themeMode,
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
    );
  }
}

@immutable
final class AuthState {
  const AuthState({
    required this.phase,
    required this.sessionEpoch,
    this.userId,
    this.profile,
    this.errorMessage,
  });

  const AuthState.signedOut({int sessionEpoch = 0, String? errorMessage})
    : this(
        phase: AuthPhase.signedOut,
        sessionEpoch: sessionEpoch,
        errorMessage: errorMessage,
      );

  final AuthPhase phase;
  final int sessionEpoch;
  final String? userId;
  final UserProfile? profile;
  final String? errorMessage;

  bool get isAuthenticated =>
      phase == AuthPhase.loadingProfile ||
      phase == AuthPhase.syncing ||
      phase == AuthPhase.ready;

  bool get isBusy =>
      phase == AuthPhase.signingIn ||
      phase == AuthPhase.loadingProfile ||
      phase == AuthPhase.signingOut;

  AuthState copyWith({
    AuthPhase? phase,
    int? sessionEpoch,
    String? userId,
    UserProfile? profile,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AuthState(
      phase: phase ?? this.phase,
      sessionEpoch: sessionEpoch ?? this.sessionEpoch,
      userId: userId ?? this.userId,
      profile: profile ?? this.profile,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
