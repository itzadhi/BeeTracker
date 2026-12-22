import 'dart:async';

import 'package:beetracker/main.dart';
import 'package:beetracker/pages/auth/login_page.dart';
import 'package:beetracker/pages/auth/signup_onboarding_page.dart';
import 'package:beetracker/pages/auth/splash_page.dart';
import 'package:beetracker/providers/auth_flow_provider.dart';
import 'package:beetracker/providers/database_providers.dart';
import 'package:beetracker/providers/sync_providers.dart';
import 'package:beetracker/providers/ui_state_providers.dart';
import 'package:beetracker/services/platform/app_link_service.dart';
import 'package:flutter_cloud_sync/flutter_cloud_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('auth-callback deep link parses to AppLinkAction.authCallback', () {
    final uri = Uri.parse('beetracker://auth-callback?code=pkce_123');
    expect(AppLinkService.parseAction(uri), AppLinkAction.authCallback);
  });

  testWidgets('MainApp reacts to auth stream and routes to onboarding or home',
      (tester) async {
    SharedPreferences.setMockInitialValues({'has_seen_welcome': true});
    final authStream = StreamController<CloudUser?>.broadcast();
    addTearDown(authStream.close);

    final container = ProviderContainer(
      overrides: [
        currentAuthUserProvider.overrideWith((ref) => authStream.stream),
        authProfileBootstrapProvider.overrideWith((ref) async {
          final user = await ref.watch(currentAuthUserProvider.future);
          if (user == null) return null;
          return AuthProfileStatus(
            userId: user.id,
            displayName: '',
            hasAvatar: false,
            needsName: true,
            needsAvatar: true,
          );
        }),
        welcomeCheckProvider.overrideWith((ref) async => false),
        shouldShowWelcomeProvider.overrideWith((ref) => false),
        appInitStateProvider.overrideWith((ref) => AppInitState.splash),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MainApp(),
      ),
    );
    await tester.pump();
    expect(find.byType(SplashPage), findsOneWidget);

    // Signed out -> LoginPage
    authStream.add(null);
    await tester.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);

    // Google sign-in completes with missing name -> Name onboarding step
    authStream.add(const CloudUser(id: 'u-google-1', email: 'g@example.com'));
    await tester.pumpAndSettle();
    expect(find.byType(SignupOnboardingPage), findsOneWidget);
    expect(find.text("What's your name?"), findsOneWidget);
  });
}
