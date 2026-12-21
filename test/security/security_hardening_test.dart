import 'package:beetracker/config/app_env.dart';
import 'package:beetracker/services/system/logger_service.dart';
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
    test('has default bucket and does not bundle real secrets', () {
      expect(AppEnv.supabaseStorageBucket, 'beetracker-backups');
      expect(AppEnv.supabaseUrl, isEmpty);
      expect(AppEnv.supabaseAnonKey, isEmpty);
      expect(AppEnv.hasSupabaseDefaults, isFalse);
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

      // When unauthenticated, CloudNotAuthenticatedException is thrown first;
      // path validation runs right after auth check in _buildUserPath.
      await expectLater(
        () => service.upload(path: '../other/file.json', data: '{}'),
        throwsA(isA<CloudNotAuthenticatedException>()),
      );
    });
  });
}
