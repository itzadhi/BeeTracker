import 'dart:async';

import 'package:beetracker_next/app/app_router.dart';
import 'package:beetracker_next/core/env/app_env.dart';
import 'package:beetracker_next/core/theme/app_theme.dart';
import 'package:beetracker_next/core/theme/theme_controller.dart';
import 'package:beetracker_next/features/auth/domain/auth_gateway.dart';
import 'package:beetracker_next/features/auth/domain/auth_state.dart';
import 'package:beetracker_next/features/auth/presentation/auth_controller.dart';
import 'package:beetracker_next/features/auth/presentation/onboarding_page.dart';
import 'package:beetracker_next/features/transactions/domain/models.dart';
import 'package:beetracker_next/features/transactions/presentation/finance_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent;

final class _FakeAuthGateway implements AuthGateway {
  final _ctrl = StreamController<AuthChangeEvent>.broadcast();
  String? _uid;
  String? _email;
  String _name = 'Test User';
  String _theme = 'dark';
  bool _onboarded = true;

  @override
  String? get currentAccessToken => _uid == null ? null : 'fake-jwt-token';

  @override
  String? get currentUserEmail => _email;

  @override
  String? get currentUserId => _uid;

  @override
  Stream<AuthChangeEvent> get onAuthEvents => _ctrl.stream;

  @override
  Future<void> deleteAccount(String accessToken) async {}

  @override
  Future<UserProfile> loadOrCreateProfile(String userId, String email) async {
    return UserProfile(
      id: userId,
      email: email,
      displayName: _name,
      avatarUrl: null,
      themeMode: _theme,
      onboardingCompleted: _onboarded,
    );
  }

  @override
  Future<void> sendPasswordReset(String email) async {}

  @override
  Future<void> signInWithEmail(String email, String password) async {
    _uid = 'uid-1';
    _email = email;
    _ctrl.add(AuthChangeEvent.signedIn);
  }

  @override
  Future<void> signInWithGoogle() async {}

  @override
  Future<void> signOutLocal() async {
    _uid = null;
    _email = null;
    _ctrl.add(AuthChangeEvent.signedOut);
  }

  @override
  Future<void> signUpWithEmail({
    required String email,
    required String password,
    required String displayName,
    String? avatarUrl,
  }) async {
    _uid = 'uid-1';
    _email = email;
    _name = displayName;
    _onboarded = true;
  }

  @override
  Future<void> updateProfile({
    required String userId,
    String? displayName,
    String? avatarUrl,
    String? themeMode,
    bool? onboardingCompleted,
  }) async {
    if (displayName != null) _name = displayName;
    if (themeMode != null) _theme = themeMode;
    if (onboardingCompleted != null) _onboarded = onboardingCompleted;
  }
}

final class _TestAuthController extends AuthController {
  @override
  AuthState build() => const AuthState.signedOut();

  @override
  Future<void> signInWithEmail(String email, String password) async {
    state = AuthState(
      phase: AuthPhase.ready,
      sessionEpoch: state.sessionEpoch + 1,
      userId: 'uid-1',
      profile: UserProfile(
        id: 'uid-1',
        email: email,
        displayName: 'Adhi',
        avatarUrl: null,
        themeMode: 'dark',
        onboardingCompleted: true,
      ),
    );
  }

  @override
  Future<void> signOut({bool forceDiscardPending = false}) async {
    state = AuthState.signedOut(sessionEpoch: state.sessionEpoch + 1);
  }
}

void main() {
  testWidgets('Login screen renders on 360dp and routes to Home on login', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({'beetracker_theme_mode': 'dark'});
    final prefs = await SharedPreferences.getInstance();
    final env = AppEnv.forTesting();
    final fakeGateway = _FakeAuthGateway();

    final container = ProviderContainer(
      overrides: [
        appEnvProvider.overrideWithValue(env),
        sharedPreferencesProvider.overrideWithValue(prefs),
        authGatewayProvider.overrideWithValue(fakeGateway),
        authControllerProvider.overrideWith(_TestAuthController.new),
        homeSummaryProvider.overrideWith(
          (ref) async => const HomeSummary.empty(),
        ),
        ledgersProvider.overrideWith((ref) async => const []),
        budgetsProvider.overrideWith((ref) async => const []),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            return MaterialApp.router(
              theme: AppTheme.light(),
              darkTheme: AppTheme.dark(),
              themeMode: ref.watch(themeModeProvider),
              routerConfig: ref.watch(appRouterProvider),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Log in to BeeTracker'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'user@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'Secret123!');
    await tester.tap(find.text('Login'));
    await tester.pumpAndSettle();

    expect(find.text('Total Balance'), findsOneWidget);
    expect(find.text('Recent Transactions'), findsOneWidget);
  });

  testWidgets(
    'Onboarding enforces password strength, has no tag chips, and shows ₹0.00',
    (tester) async {
      SharedPreferences.setMockInitialValues({'beetracker_theme_mode': 'dark'});
      final prefs = await SharedPreferences.getInstance();
      final env = AppEnv.forTesting();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appEnvProvider.overrideWithValue(env),
            sharedPreferencesProvider.overrideWithValue(prefs),
            authGatewayProvider.overrideWithValue(_FakeAuthGateway()),
            authControllerProvider.overrideWith(_TestAuthController.new),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const OnboardingPage(initialEmail: 'new@example.com'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Adhi');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // Weak password blocked
      await tester.enterText(find.byType(TextField), '12345678');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a less common password.'), findsOneWidget);

      // Strong password advances to Avatar (no ChoiceChip tags)
      await tester.enterText(find.byType(TextField), 'BeeTracker#2026');
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.text('Choose a profile icon'), findsOneWidget);

      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      expect(find.text('Starting balance: ₹0.00'), findsOneWidget);
    },
  );
}
