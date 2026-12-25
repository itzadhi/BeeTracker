import 'package:beetracker/providers/theme_providers.dart';
import 'package:beetracker/widgets/brand_background.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('bokehThemeProvider defaults to false (separate from Dark and Light)', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(bokehThemeProvider), isFalse);
    container.read(bokehThemeProvider.notifier).state = true;
    expect(container.read(bokehThemeProvider), isTrue);
  });

  testWidgets('BeeBrandBackground renders pure dark when useBokeh is false',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const BeeBrandBackground(
          useBokeh: false,
          child: Text('Body'),
        ),
      ),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.text('Body'), findsOneWidget);
  });

  testWidgets('BeeBrandBackground renders bokeh image only in dark + useBokeh',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: const BeeBrandBackground(
          useBokeh: true,
          child: Text('Bokeh'),
        ),
      ),
    );
    expect(find.byType(Image), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('light-app'),
        theme: ThemeData.light(),
        home: const BeeBrandBackground(
          useBokeh: true,
          child: Text('Light'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
  });
}
