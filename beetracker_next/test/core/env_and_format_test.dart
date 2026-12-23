import 'package:beetracker_next/core/env/app_env.dart';
import 'package:beetracker_next/core/utils/inr_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppEnv', () {
    test('load fails fast when required variables are absent', () {
      expect(AppEnv.load, throwsA(isA<StateError>()));
    });

    test('forTesting creates valid INR environment', () {
      final env = AppEnv.forTesting();
      expect(env.defaultCurrency, 'INR');
      expect(env.isDev, isTrue);
    });
  });

  group('InrFormat', () {
    test(
      'never displays a negative sign for zero or values rounding to zero',
      () {
        expect(InrFormat.format(0), '₹0');
        expect(InrFormat.format(-0.0), '₹0');
        expect(InrFormat.format(0.001), '₹0');
        expect(InrFormat.format(-0.001), '₹0');
        expect(InrFormat.format(-0.004), '₹0');
        expect(InrFormat.formatExpense(0), '₹0');
        expect(InrFormat.formatExpense(-0.0), '₹0');
        expect(InrFormat.formatExpense(0.004), '₹0');
        expect(InrFormat.format(0, forceDecimals: true), '₹0.00');
      },
    );

    test('rounds before sign decision and formats Indian grouping', () {
      expect(InrFormat.format(0.005), '₹0.01');
      expect(InrFormat.format(1), '₹1');
      expect(InrFormat.format(-1), '-₹1');
      expect(InrFormat.format(74348), '₹74,348');
      expect(InrFormat.format(-1247), '-₹1,247');
      expect(InrFormat.format(1e9), '₹1,00,00,00,000');
      expect(InrFormat.format(-1e9), '-₹1,00,00,00,000');
      expect(InrFormat.format(123.456789), '₹123.46');
      expect(InrFormat.compact(150000), '₹1.50 L');
    });

    test('integer paise sums of offsetting income and expense equal zero', () {
      final incomes = <double>[0.1, 0.2, 99.70];
      final expenses = <double>[0.3, 99.70];
      final netPaise =
          incomes.fold<int>(0, (s, v) => s + InrFormat.toPaise(v)) -
          expenses.fold<int>(0, (s, v) => s + InrFormat.toPaise(v));
      expect(netPaise, 0);
      expect(InrFormat.formatPaise(netPaise), '₹0');
      expect(InrFormat.formatPaise(netPaise, forceDecimals: true), '₹0.00');
    });
  });
}
