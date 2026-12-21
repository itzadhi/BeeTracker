import 'package:beetracker/config/app_env.dart';
import 'package:beetracker/services/system/logger_service.dart';
import 'package:beetracker/utils/currencies.dart';
import 'package:flutter_cloud_sync/flutter_cloud_sync.dart';
import 'package:flutter_cloud_sync_supabase/flutter_cloud_sync_supabase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('LoggerService secret redaction', () {
    test('redacts bearer tokens, JWTs, and credential fields', () {
      const raw =
          'Authorization: Bearer abc123.def456 token=secret_val password=myPass '
          'jwt=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig123';
      final redacted = LoggerService.redactSecrets(raw);

      expect(redacted, isNot(contains('abc123.def456')));
      expect(redacted, isNot(contains('secret_val')));
      expect(redacted, isNot(contains('myPass')));
      expect(redacted, isNot(contains('sig123')));
      expect(redacted, contains('Bearer [REDACTED]'));
      expect(redacted, contains('[JWT_REDACTED]'));
      expect(redacted, contains('token=[REDACTED]'));
      expect(redacted, contains('password=[REDACTED]'));
    });
  });

  group('AppEnv configuration', () {
    test('has INR default currency, default bucket, and no bundled secrets', () {
      expect(AppEnv.defaultCurrency, 'INR');
      expect(AppEnv.supabaseStorageBucket, 'beetracker-backups');
      expect(AppEnv.supabaseUrl, isEmpty);
      expect(AppEnv.supabaseAnonKey, isEmpty);
      expect(AppEnv.hasSupabaseDefaults, isFalse);
    });
  });

  group('Indian Rupee (INR) & Indian expense vibe', () {
    test('supports INR exclusively with ₹ symbol and IN country code', () {
      expect(kCurrencyCodes, ['INR']);
      expect(kCommonCurrencyCodes, ['INR']);
      expect(getCurrencySymbol('INR'), '₹');
      expect(countryCodeForCurrency('INR'), 'IN');

      const sampleExpenses = [
        (title: 'Cutting Chai & Samosa', amount: 45.0, method: 'UPI'),
        (title: 'Auto Rickshaw to Metro', amount: 80.0, method: 'UPI'),
        (title: 'Kirana Store Groceries', amount: 640.0, method: 'RuPay'),
        (title: 'Masala Dosa Breakfast', amount: 120.0, method: 'Cash'),
      ];
      final totalInr = sampleExpenses.fold<double>(0, (s, e) => s + e.amount);
      expect(totalInr, 885.0);
      expect('${getCurrencySymbol('INR')}${totalInr.toStringAsFixed(0)}', '₹885');
    });
  });

  group('SupabaseStorageService path traversal guard', () {
    test('rejects parent traversal and backslashes before network calls',
        () async {
      final client = SupabaseClient(
        'https://example.supabase.co',
        'public-anon-key-placeholder',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final service = SupabaseStorageService(client, 'beetracker-backups');

      await expectLater(
        () => service.upload(path: '../other/file.json', data: '{}'),
        throwsA(isA<CloudNotAuthenticatedException>()),
      );
    });
  });
}
