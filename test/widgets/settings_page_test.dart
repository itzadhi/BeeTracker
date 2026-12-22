import 'package:beetracker/pages/settings/appearance_settings_page.dart';
import 'package:beetracker/providers.dart';
import 'package:beetracker/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Settings page matches reference layout and switches themes',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: Consumer(
          builder: (context, ref, _) {
            final mode = ref.watch(themeModeProvider);
            return MaterialApp(
              theme: BeeTheme.lightTheme(),
              darkTheme: BeeTheme.darkTheme(),
              themeMode: mode,
              home: const AppearanceSettingsPage(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('System'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.text('Preferences'), findsOneWidget);
    expect(find.text('Hide amounts'), findsOneWidget);
    expect(find.text('Compact numbers'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('theme-tile-dark')));
    await tester.pumpAndSettle();

    final darkCtx = tester.element(find.text('Settings'));
    expect(Theme.of(darkCtx).brightness, Brightness.dark);

    await tester.tap(find.byKey(const ValueKey('theme-tile-light')));
    await tester.pumpAndSettle();

    final lightCtx = tester.element(find.text('Settings'));
    expect(Theme.of(lightCtx).brightness, Brightness.light);

    await tester.scrollUntilVisible(find.text('Delete account'), 250);
    expect(find.text('App settings'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
    expect(find.text('Delete account'), findsOneWidget);
  });
}
