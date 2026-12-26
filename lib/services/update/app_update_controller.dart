import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../widgets/app_update_dialog.dart';
import '../system/logger_service.dart';
import 'app_update_verifier.dart';
import 'update_installer.dart';

/// Checks `/v1/app/version` once after the first frame and prompts with
/// [AppUpdateDialog]. Tapping "Update now" downloads, verifies SHA-256, and
/// launches Android's package installer automatically.
class AppUpdateController {
  AppUpdateController._();

  static const String _snoozeKey = 'v1_update_snooze_code_until';
  static const String _cachedKey = 'v1_update_last_payload';
  static bool _checkedThisSession = false;

  static Future<void> checkAfterFirstFrame(BuildContext context) async {
    if (_checkedThisSession) return;
    _checkedThisSession = true;

    try {
      final info = await _fetchLatest();
      if (info == null || !context.mounted) return;

      final pkg = await PackageInfo.fromPlatform();
      final installedCode = int.tryParse(pkg.buildNumber) ?? 0;
      if (!info.isNewerThan(installedCode)) return;

      final blocking = info.isBlockingFor(installedCode);
      final prefs = await SharedPreferences.getInstance();
      if (!blocking && _isSnoozed(prefs, info.versionCode)) return;

      if (!context.mounted) return;
      await AppUpdateDialog.show(
        context,
        info: info,
        blocking: blocking,
        onLater: blocking
            ? null
            : () {
                final untilMs = DateTime.now()
                    .add(const Duration(hours: 24))
                    .millisecondsSinceEpoch;
                prefs.setString(
                  _snoozeKey,
                  jsonEncode({'code': info.versionCode, 'until': untilMs}),
                );
              },
        onDownloadAndInstall: (onProgress, onStatus) =>
            _downloadVerifyAndInstall(info, onProgress, onStatus),
      );
    } catch (e) {
      logger.warning('AppUpdate', 'Silent update check failed: $e');
    }
  }

  static Future<String?> _downloadVerifyAndInstall(
    AppVersionInfo info,
    void Function(double? progress, int received, int total) onProgress,
    void Function(String status) onStatus,
  ) async {
    final uri = info.downloadUrl;
    if (uri == null) {
      return 'Update download link is unavailable.';
    }

    final tempDir = await getTemporaryDirectory();
    final apkFile = File('${tempDir.path}/wave-tracker-update.apk');
    final client = http.Client();
    IOSink? sink;

    try {
      onStatus('Downloading update...');
      onProgress(null, 0, info.apkSize);

      final request = http.Request('GET', uri);
      final response =
          await client.send(request).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200 && response.statusCode != 206) {
        return 'Download failed (HTTP ${response.statusCode}). Please try again.';
      }

      final total = response.contentLength ?? info.apkSize;
      if (await apkFile.exists()) {
        await apkFile.delete();
      }
      sink = apkFile.openWrite();
      var received = 0;

      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        final ratio = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
        onProgress(ratio, received, total);
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (info.sha256 != null) {
        onStatus('Verifying package...');
        onProgress(1.0, received, total);
        final ok = await AppUpdateVerifier.verifyAndCleanupIfInvalid(
          file: apkFile,
          expectedSha256: info.sha256,
        );
        if (!ok) {
          logger.warning(
            'AppUpdate',
            'Integrity check failed for v${info.latestVersion}; refreshing metadata and retrying once.',
          );
          final fresh = await _fetchLatest(bustCache: true);
          if (fresh != null &&
              fresh.downloadUrl != null &&
              (fresh.versionCode != info.versionCode ||
                  fresh.sha256 != info.sha256)) {
            await sink?.close();
            sink = null;
            client.close();
            return await _downloadVerifyAndInstall(fresh, onProgress, onStatus);
          }
          return 'Downloaded file failed integrity check. Please retry.';
        }
      }

      onStatus('Starting installer...');
      final launched = await UpdateInstaller.installApk(apkFile.path);
      if (!launched) {
        return 'Could not open installer. Please allow "Install unknown apps" and retry.';
      }
      return null;
    } catch (e, st) {
      logger.error('AppUpdate', 'Auto-update failed', e, st);
      return 'Update failed. Check your connection and try again.';
    } finally {
      await sink?.close();
      client.close();
    }
  }

  static Future<AppVersionInfo?> _fetchLatest({bool bustCache = false}) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final baseUri = Uri.parse(AppVersionInfo.endpointUrl);
      final uri = bustCache
          ? baseUri.replace(queryParameters: {
              ...baseUri.queryParameters,
              'ts': DateTime.now().millisecondsSinceEpoch.toString(),
            })
          : baseUri;
      final res = await http
          .get(
            uri,
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        final parsed = AppVersionInfo.tryParse(decoded);
        if (parsed != null) {
          await prefs.setString(_cachedKey, jsonEncode(parsed.toJson()));
          return parsed;
        }
      }
    } catch (e) {
      logger.warning('AppUpdate', 'Offline or API unavailable: $e');
    }
    return AppVersionInfo.tryDecode(prefs.getString(_cachedKey));
  }

  static bool _isSnoozed(SharedPreferences prefs, int versionCode) {
    final raw = prefs.getString(_snoozeKey);
    if (raw == null || raw.isEmpty) return false;
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['code'] != versionCode) return false;
      final until = (data['until'] as num?)?.toInt() ?? 0;
      return DateTime.now().millisecondsSinceEpoch < until;
    } catch (_) {
      return false;
    }
  }
}
