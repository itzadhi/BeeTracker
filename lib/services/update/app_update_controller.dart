import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../widgets/app_update_dialog.dart';
import '../system/logger_service.dart';
import 'app_update_verifier.dart';

/// Checks `/v1/app/version` once after the first frame and prompts with
/// [AppUpdateDialog] whenever the server `version_code` exceeds the installed
/// integer build number.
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
        onUpdateNow: () async {
          final uri = info.downloadUrl;
          if (uri != null) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        },
      );
    } catch (e) {
      logger.warning('AppUpdate', 'Silent update check failed: $e');
    }
  }

  static Future<AppVersionInfo?> _fetchLatest() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final res = await http
          .get(
            Uri.parse(AppVersionInfo.endpointUrl),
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
