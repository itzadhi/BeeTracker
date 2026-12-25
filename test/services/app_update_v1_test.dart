import 'dart:io';

import 'package:beetracker/services/update/app_update_verifier.dart';
import 'package:beetracker/widgets/app_update_dialog.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('AppVersionInfo parses valid payload and compares integer codes', () {
    final info = AppVersionInfo.tryParse({
      'latest_version': '1.2.0',
      'version_code': 120,
      'min_supported_version_code': 100,
      'release_notes': 'Security and sync improvements.',
      'mandatory': false,
      'apk_size': 19922944,
      'sha256': 'a' * 64,
      'download_url': 'https://beetracker-api.vercel.app/v1/app/download',
    });

    expect(info, isNotNull);
    expect(info!.isNewerThan(119), isTrue);
    expect(info.isNewerThan(120), isFalse);
    expect(info.isNewerThan(121), isFalse);
    expect(info.isBlockingFor(99), isTrue);
    expect(info.isBlockingFor(100), isFalse);
    expect(formatApkSize(info.apkSize), '19.0 MB');
  });

  test('AppVersionInfo rejects malformed payloads', () {
    expect(AppVersionInfo.tryParse(null), isNull);
    expect(AppVersionInfo.tryParse({'latest_version': '1.0.0'}), isNull);
    expect(
      AppVersionInfo.tryParse({'latest_version': '', 'version_code': 10}),
      isNull,
    );
  });

  test('AppUpdateVerifier deletes file when sha256 mismatches', () async {
    final dir = await Directory.systemTemp.createTemp('bt_update_test');
    final file = File('${dir.path}/test.apk');
    await file.writeAsBytes(const [1, 2, 3, 4, 5]);
    final realHash = sha256.convert(const [1, 2, 3, 4, 5]).toString();

    final badOk = await AppUpdateVerifier.verifyAndCleanupIfInvalid(
      file: file,
      expectedSha256: '0' * 64,
    );
    expect(badOk, isFalse);
    expect(await file.exists(), isFalse);

    await file.writeAsBytes(const [1, 2, 3, 4, 5]);
    final goodOk = await AppUpdateVerifier.verifyAndCleanupIfInvalid(
      file: file,
      expectedSha256: realHash,
    );
    expect(goodOk, isTrue);
    expect(await file.exists(), isTrue);

    await dir.delete(recursive: true);
  });

  testWidgets('AppUpdateDialog shows Later when optional and hides when blocking',
      (tester) async {
    const info = AppVersionInfo(
      latestVersion: '1.3.0',
      versionCode: 130,
      minSupportedVersionCode: 120,
      releaseNotes: 'Performance fixes.',
      mandatory: true,
      apkSize: 20 * 1024 * 1024,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppUpdateDialog(
            info: info,
            blocking: true,
            onUpdateNow: () {},
          ),
        ),
      ),
    );
    expect(find.text('Update required'), findsOneWidget);
    expect(find.text('Update now'), findsOneWidget);
    expect(find.text('Later'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppUpdateDialog(
            info: info,
            blocking: false,
            onUpdateNow: () {},
          ),
        ),
      ),
    );
    expect(find.text('Update available'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('Update now'), findsOneWidget);
  });
}
