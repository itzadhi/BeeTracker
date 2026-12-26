import 'package:beetracker/services/update/app_update_verifier.dart';
import 'package:beetracker/services/update/auto_update_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('AppVersionInfo', () {
    test('parses valid pinned payload and evaluates version comparison', () {
      final info = AppVersionInfo.tryParse({
        'latest_version': '1.0.12',
        'version_code': 12,
        'min_supported_version_code': 10,
        'release_notes': 'Fixes startup flicker.',
        'mandatory': false,
        'apk_size': 49000000,
        'sha256': 'a' * 64,
        'download_url':
            'https://beetracker-api.vercel.app/v1/app/download?tag=v1.0.12',
      });
      expect(info, isNotNull);
      expect(info!.isNewerThan(11), isTrue);
      expect(info.isNewerThan(12), isFalse);
      expect(info.isBlockingFor(9), isTrue);
      expect(info.isBlockingFor(10), isFalse);
      expect(info.downloadUrl?.queryParameters['tag'], 'v1.0.12');
    });

    test('rejects invalid sha256 gracefully', () {
      final info = AppVersionInfo.tryParse({
        'latest_version': '1.0.12',
        'version_code': 12,
        'sha256': 'not-a-valid-hash',
      });
      expect(info, isNotNull);
      expect(info!.sha256, isNull);
    });
  });

  group('AutoUpdatePreferences', () {
    test('consent grant and revoke persist accurately', () async {
      final granted = await AutoUpdatePreferences.grantConsent(
        appVersion: '1.0.10+10',
      );
      expect(granted.enabled, isTrue);
      expect(granted.consentVersion, kAutoUpdateConsentVersion);
      expect(granted.consentedAppVersion, '1.0.10+10');
      expect(granted.consentedAtIso, isNotNull);

      final revoked = await AutoUpdatePreferences.revokeConsent();
      expect(revoked.enabled, isFalse);
      expect(revoked.consentVersion, isNull);
      expect(revoked.consentedAtIso, isNull);
    });

    test('recent installs history is capped at 5 unique items', () async {
      for (var i = 1; i <= 7; i++) {
        await AutoUpdatePreferences.recordInstalledVersion('1.0.$i ($i)');
      }
      final loaded = await AutoUpdatePreferences.load();
      expect(loaded.recentInstalls.length, 5);
      expect(loaded.recentInstalls.first, '1.0.7 (7)');
    });

    test('rollout cohort hash is deterministic and bounded', () {
      expect(
        AutoUpdatePreferences.isInRolloutCohort(
          userId: 'u1',
          deviceId: 'd1',
          rolloutPercent: 0,
        ),
        isFalse,
      );
      expect(
        AutoUpdatePreferences.isInRolloutCohort(
          userId: 'u1',
          deviceId: 'd1',
          rolloutPercent: 100,
        ),
        isTrue,
      );
      final first = AutoUpdatePreferences.isInRolloutCohort(
        userId: 'user-abc',
        deviceId: 'dev-xyz',
        rolloutPercent: 50,
      );
      final second = AutoUpdatePreferences.isInRolloutCohort(
        userId: 'user-abc',
        deviceId: 'dev-xyz',
        rolloutPercent: 50,
      );
      expect(first, equals(second));
    });
  });
}
