import 'package:beetracker/pages/auth/signup_onboarding_page.dart';
import 'package:beetracker/pages/cloud/configuration/bindings/cloud_login_controls.dart';
import 'package:beetracker/theme.dart';
import 'package:beetracker/utils/password_strength.dart';
import 'package:flutter/material.dart';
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

    final personal = PasswordStrengthEvaluator.evaluate(
      'aarav2026!',
      name: 'Aarav',
    );
    expect(personal.level, PasswordStrengthLevel.weak);
    expect(personal.isAcceptable, isFalse);

    final medium = PasswordStrengthEvaluator.evaluate('Tr4cker99');
    expect(medium.level, PasswordStrengthLevel.medium);
    expect(medium.isAcceptable, isTrue);

    final strong = PasswordStrengthEvaluator.evaluate('BeeTr4ck3r!2026');
    expect(strong.level, PasswordStrengthLevel.strong);
    expect(strong.isAcceptable, isTrue);
  });

  testWidgets('SignupOnboardingPage validates Name > Email > Password > Icon',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: BeeTheme.darkTheme(),
          home: const SignupOnboardingPage(),
        ),
      ),
    );

    expect(find.text("What's your name?"), findsOneWidget);
    expect(find.text('1/4'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('signup-name-field')), 'Aarav');
    await tester.tap(find.byKey(const ValueKey('signup-next-btn')));
    await tester.pumpAndSettle();

    expect(find.text("What's your email?"), findsOneWidget);
    expect(find.text('2/4'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('signup-email-field')), 'aarav@example.com');
    await tester.tap(find.byKey(const ValueKey('signup-next-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Create a password'), findsOneWidget);
    expect(find.text('3/4'), findsOneWidget);

    // Weak password is blocked
    await tester.enterText(
        find.byKey(const ValueKey('signup-password-field')), 'password123');
    await tester.pump();
    expect(find.text('Weak'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('signup-next-btn')));
    await tester.pump();
    expect(find.text('3/4'), findsOneWidget);

    // Strong password advances to Profile icon step
    await tester.enterText(
        find.byKey(const ValueKey('signup-password-field')), 'BeeTr4ck3r!2026');
    await tester.pump();
    expect(find.text('Strong'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('signup-next-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Choose a profile icon'), findsOneWidget);
    expect(find.text('4/4'), findsOneWidget);
    expect(find.text('Upload photo'), findsOneWidget);
    expect(find.text('Skip for now'), findsOneWidget);
  });

  testWidgets('Login flow steps Email > Password with Forgot password',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: BeeTheme.darkTheme(),
          home: const CloudLoginControls(),
        ),
      ),
    );

    expect(find.text('Sign in to BeeTracker'), findsOneWidget);
    expect(find.text('Step 1/2'), findsOneWidget);

    await tester.enterText(
        find.byKey(const ValueKey('login-email-field')), 'aarav@example.com');
    await tester.tap(find.byKey(const ValueKey('login-continue-btn')));
    await tester.pumpAndSettle();

    expect(find.text('Enter your password'), findsOneWidget);
    expect(find.text('Step 2/2'), findsOneWidget);
    expect(find.text('Forgot password?'), findsOneWidget);
  });
}
