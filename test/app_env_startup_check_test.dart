import 'package:beetracker/config/app_env.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppEnv startup self-check', () {
    test('apiHost resolves a non-empty HTTPS host by default', () {
      expect(AppEnv.hasApiBaseUrl, isTrue);
      expect(AppEnv.apiHost, isNotEmpty);
      expect(AppEnv.apiHost, isNot('localhost'));
      expect(AppEnv.apiHost, isNot('10.0.2.2'));
    });

    test('validateStartupConfig never leaks anon key in issue strings', () {
      final issues = AppEnv.validateStartupConfig();
      for (final issue in issues) {
        if (AppEnv.supabaseAnonKey.isNotEmpty) {
          expect(issue, isNot(contains(AppEnv.supabaseAnonKey)));
        }
        expect(issue, isNot(contains('sb_publishable_')));
        expect(issue, isNot(contains('eyJ')));
      }
    });
  });
}
