import 'package:beetracker/pages/main/home/widgets/home_reference_parts.dart';
import 'package:beetracker/providers/theme_providers.dart';
import 'package:beetracker/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parseThemeMode and serializeThemeMode round-trip all modes', () {
    expect(parseThemeMode('system'), ThemeMode.system);
    expect(parseThemeMode('light'), ThemeMode.light);
    expect(parseThemeMode('dark'), ThemeMode.dark);
    expect(parseThemeMode(null), ThemeMode.system);

    expect(serializeThemeMode(ThemeMode.system), 'system');
    expect(serializeThemeMode(ThemeMode.light), 'light');
    expect(serializeThemeMode(ThemeMode.dark), 'dark');
  });

  test('BeeTheme provides central light and dark BeeThemeTokens with #5B3DF5',
      () {
    final light = BeeTheme.lightTheme();
    final dark = BeeTheme.darkTheme();

    final lightTokens = light.extension<BeeThemeTokens>()!;
    final darkTokens = dark.extension<BeeThemeTokens>()!;

    expect(lightTokens.accent, const Color(0xFF5B3DF5));
    expect(darkTokens.accent, const Color(0xFF5B3DF5));
    expect(lightTokens.bg, isNot(equals(darkTokens.bg)));
    expect(lightTokens.card, isNot(equals(darkTokens.card)));
    expect(lightTokens.textPrimary, isNot(equals(darkTokens.textPrimary)));
  });

  testWidgets('Home widgets adapt to Light and Dark theme tokens',
      (tester) async {
    Widget buildFor(ThemeMode mode) => MaterialApp(
          theme: BeeTheme.lightTheme(),
          darkTheme: BeeTheme.darkTheme(),
          themeMode: mode,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                final t = BeeTheme.tokensOf(context);
                return ColoredBox(
                  key: ValueKey('bg-$mode'),
                  color: t.bg,
                  child: RefSummaryCard(
                    totalBalance: 1000,
                    balanceDeltaPct: 2.0,
                    todayExpense: 100,
                    todayDeltaPct: 1.0,
                    weeklyExpense: 500,
                    weeklyDeltaPct: 1.5,
                    selectedAccountLabel: 'All account',
                    onAccountTap: () {},
                  ),
                );
              },
            ),
          ),
        );

    await tester.pumpWidget(buildFor(ThemeMode.light));
    final lightBox = tester.widget<ColoredBox>(
      find.byKey(const ValueKey('bg-ThemeMode.light')),
    );
    expect(lightBox.color, BeeThemeTokens.light.bg);

    await tester.pumpWidget(buildFor(ThemeMode.dark));
    await tester.pumpAndSettle();
    final darkBox = tester.widget<ColoredBox>(
      find.byKey(const ValueKey('bg-ThemeMode.dark')),
    );
    expect(darkBox.color, BeeThemeTokens.dark.bg);
  });
}
