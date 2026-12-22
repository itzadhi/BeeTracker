import 'package:beetracker/pages/auth/signup_onboarding_page.dart';
import 'package:beetracker/pages/cloud/configuration/bindings/cloud_login_controls.dart';
import 'package:beetracker/theme.dart';
import 'package:beetracker/utils/password_strength.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PasswordStrengthEvaluator blocks weak/common and scores strong', () {
    final short = PasswordStrengthEvaluator.evaluate('abc123');
    expect(short.level, PasswordStrengthLevel.weak);
    expect(short.isAcceptable, isFalse);

    final common = PasswordStrengthEvaluator.evaluate('password123');
    expect(common.level, PasswordStrengthLevel.weak);
    expect(common.isAcceptable, isFalse);

    final strong = PasswordStrengthEvaluator.evaluate('BeeTr4ck3r!2026');
    expect(strong.level, PasswordStrengthLevel.strong);
    expect(strong.isAcceptable, isTrue);
  });

  testWidgets('Login screen matches reference on 360dp dark and light themes',
      (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    for (final mode in [ThemeMode.dark, ThemeMode.light]) {
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('login-scope-$mode'),
          child: MaterialApp(
            theme: BeeTheme.lightTheme(),
            darkTheme: BeeTheme.darkTheme(),
            themeMode: mode,
            home: const CloudLoginControls(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Log in to BeeTracker'), findsOneWidget);
      expect(find.text('Email'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Forgot Password?'), findsOneWidget);
      expect(find.text('Login'), findsOneWidget);
      expect(find.text('OR'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.textContaining('Apple'), findsNothing);
      expect(find.textContaining('cookies'), findsNothing);

      // Empty submit shows inline errors
      final loginBtn = find.widgetWithText(FilledButton, 'Login');
      await tester.ensureVisible(loginBtn);
      await tester.tap(loginBtn);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('login-email-field')));
      expect(find.text('Please enter your email.'), findsOneWidget);
      expect(find.text('Please enter your password.'), findsOneWidget);

      // Invalid email shows inline error
      await tester.enterText(
          find.byKey(const ValueKey('login-email-field')), 'bad-email');
      await tester.ensureVisible(loginBtn);
      await tester.tap(loginBtn);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('login-email-field')));
      expect(find.text('Please enter a valid email address.'), findsOneWidget);
    }
  });

  testWidgets('Signup screen and Email onboarding flow work on 360dp',
      (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: BeeTheme.lightTheme(),
          darkTheme: BeeTheme.darkTheme(),
          themeMode: ThemeMode.dark,
          home: const SignupOnboardingPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Get your free account'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Email'), findsOneWidget);
    expect(find.textContaining('Apple'), findsNothing);
    expect(find.text('Login'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('signup-email-field')), 'aarav@example.com');
    await tester.tap(find.byKey(const ValueKey('signup-next-btn')));
    await tester.pumpAndSettle();

    // Step 1: Name
    expect(find.text("What's your name?"), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('signup-name-field')), 'Aarav');
    await tester.tap(find.byKey(const ValueKey('signup-continue-step-btn')));
    await tester.pumpAndSettle();

    // Step 2: Password (strength meter is advisory; only <6 chars is blocked)
    expect(find.text('Create a password'), findsOneWidget);
    expect(find.text('2/3'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('signup-password-field')), '123');
    await tester.pump();
    expect(find.text('Weak'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('signup-continue-step-btn')));
    await tester.pump();
    expect(find.text('2/3'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('signup-password-field')), 'password123');
    await tester.pump();
    expect(find.text('Weak'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('signup-continue-step-btn')));
    await tester.pumpAndSettle();
    expect(find.text('3/3'), findsOneWidget);

    // Go back and verify Strong meter also renders
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('signup-password-field')), 'BeeTr4ck3r!2026');
    await tester.pump();
    expect(find.text('Strong'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('signup-continue-step-btn')));
    await tester.pumpAndSettle();

    // Step 3: Profile icon
    expect(find.text('Choose a profile icon'), findsOneWidget);
    expect(find.text('3/3'), findsOneWidget);
    expect(find.text('Upload photo'), findsOneWidget);
    expect(find.text('Skip for now'), findsOneWidget);
  });
}
