import 'package:beetracker_next/core/theme/app_theme.dart';
import 'package:beetracker_next/core/theme/theme_controller.dart';
import 'package:beetracker_next/core/utils/money.dart';
import 'package:beetracker_next/features/accounts/presentation/accounts_page.dart';
import 'package:beetracker_next/features/categories/presentation/categories_page.dart';
import 'package:beetracker_next/features/settings/presentation/log_center_page.dart';
import 'package:beetracker_next/features/settings/presentation/privacy_policy_page.dart';
import 'package:beetracker_next/features/settings/presentation/reminders_page.dart';
import 'package:beetracker_next/features/tags/presentation/tags_page.dart';
import 'package:beetracker_next/features/transactions/domain/models.dart';
import 'package:beetracker_next/features/transactions/presentation/finance_providers.dart';
import 'package:beetracker_next/shared/widgets/bee_pulse_loader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Money arithmetic is exact in integer paise', () {
    final a = Money.fromRupees(0.10);
    final b = Money.fromRupees(0.20);
    final c = Money.fromRupees(0.30);
    expect(a + b - c, Money.zero);
    expect((a + b - c).format(), '₹0');
    expect(
      const Money.fromPaise(-125050).format(forceDecimals: true),
      '-₹1,250.50',
    );
  });

  testWidgets('AccountsPage computes net worth cleanly', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountsProvider.overrideWith(
            (ref) async => const [
              AccountModel(
                id: 'a1',
                ledgerId: 'l1',
                name: 'HDFC Bank',
                type: 'bank',
                balance: 25000,
              ),
              AccountModel(
                id: 'a2',
                ledgerId: 'l1',
                name: 'Cash',
                type: 'cash',
                balance: 1500,
              ),
            ],
          ),
        ],
        child: MaterialApp(theme: AppTheme.dark(), home: const AccountsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('₹26,500.00'), findsOneWidget);
    expect(find.text('HDFC Bank'), findsOneWidget);
  });

  testWidgets('CategoriesPage renders populated state', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          categoriesProvider.overrideWith(
            (ref) async => const [
              CategoryModel(id: 'c1', name: 'Groceries', kind: TxType.expense),
            ],
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const CategoriesPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Groceries'), findsOneWidget);
  });

  testWidgets('TagsPage renders empty state', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [tagsProvider.overrideWith((ref) async => const [])],
        child: MaterialApp(theme: AppTheme.dark(), home: const TagsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No tags created yet. Tap + to add one.'), findsOneWidget);
  });

  testWidgets(
    'RemindersPage, LogCenterPage, PrivacyPolicyPage, BeePulseLoader',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const RemindersPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Daily bookkeeping reminder'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.dark(), home: const LogCenterPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Diagnostics Logs'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.dark(), home: const PrivacyPolicyPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Your data stays private'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: const Scaffold(body: BeePulseLoader(label: 'Loading...')),
        ),
      );
      expect(find.text('Loading...'), findsOneWidget);
    },
  );
}
