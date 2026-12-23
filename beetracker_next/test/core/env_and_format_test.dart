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
    test('formats Indian Rupee grouping cleanly', () {
      expect(InrFormat.format(74348), '₹ 74,348');
      expect(InrFormat.format(-1247), '- ₹ 1,247');
      expect(InrFormat.compact(150000), '₹ 1.50 L');
    });
  });
}
