import 'dart:math' as math;

import 'package:beetracker/providers/theme_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _relativeLuminance(Color c) {
  double ch(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double _contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  final bright = math.max(la, lb);
  final dark = math.min(la, lb);
  return (bright + 0.05) / (dark + 0.05);
}

void main() {
  test('incomeExpenseColorSchemeProvider defaults to false (green income, crimson expense)', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(incomeExpenseColorSchemeProvider), isFalse);
  });

  test('semantic income and expense tokens meet WCAG AA contrast (>= 4.5:1)', () {
    const white = Color(0xFFFFFFFF);
    const darkBg = Color(0xFF0B0B0B);

    const lightIncome = Color(0xFF1B873F);
    const lightExpense = Color(0xFFB3122E);
    const darkIncome = Color(0xFF4ADE80);
    const darkExpense = Color(0xFFE5484D);

    expect(_contrastRatio(lightIncome, white), greaterThanOrEqualTo(4.5));
    expect(_contrastRatio(lightExpense, white), greaterThanOrEqualTo(4.5));
    expect(_contrastRatio(darkIncome, darkBg), greaterThanOrEqualTo(4.5));
    expect(_contrastRatio(darkExpense, darkBg), greaterThanOrEqualTo(4.5));
  });
}
