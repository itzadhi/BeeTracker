import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_env.dart';
import 'app_update_manifest.dart';

/// 拉取官网的版本清单。请求不带任何用户或设备标识，版本比对全部在本地完成。
class AppUpdateClient {
  AppUpdateClient({
    Dio? dio,
    String? manifestUrl,
    this.trustDownloadHost = AppUpdateManifest.trustDownloadHost,
  })  : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
              sendTimeout: const Duration(seconds: 6),
            )),
        manifestUrl = manifestUrl ?? AppUpdateClient.defaultManifestUrl;

  /// API release endpoint; override with `--dart-define=APP_LATEST_URL` for QA.
  static String get defaultManifestUrl {
    const override = String.fromEnvironment('APP_LATEST_URL');
    if (override.isNotEmpty) return override;
    final base = AppEnv.apiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return '$base/v1/app/version';
  }

  final Dio _dio;
  final String manifestUrl;
  final bool trustDownloadHost;

  /// 清单不可用时抛出异常，由调用方静默处理。
  Future<AppUpdateManifest?> fetch() async {
    final response = await _dio.getUri<Object>(
      Uri.parse(manifestUrl),
      options: Options(
        headers: const {
          'Accept': 'application/json',
          'Cache-Control': 'no-cache',
        },
        responseType: ResponseType.json,
      ),
    );
    if (response.statusCode != 200) {
      throw DioException(
        requestOptions: response.requestOptions,
        response: response,
        message: 'Unexpected app-latest status: ${response.statusCode}',
      );
    }
    final data = response.data is String
        ? jsonDecode(response.data as String)
        : response.data;
    return AppUpdateManifest.tryParse(
      data,
      trustDownloadHost: trustDownloadHost,
    );
  }
}

/// 已发现的新版本、检查节流与「稍后提醒」的本地持久状态。
class AppUpdateStore {
  AppUpdateStore(this.prefs);

  final SharedPreferences prefs;

  static const String availableKey = 'app_update_available_v1';
  static const String lastCheckKey = 'app_update_last_check_ms_v1';
  static const String snoozeKey = 'app_update_snoozed_v1';

  /// Minimum interval between silent background checks.
  static const Duration checkInterval = Duration(hours: 4);

  /// Dismissing an optional update snoozes it for 24 hours per version.
  static const Duration snoozeFor = Duration(hours: 24);

  AppUpdateManifest? readAvailable() {
    final raw = prefs.getString(availableKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return AppUpdateManifest.tryParse(
        jsonDecode(raw),
        trustDownloadHost: AppUpdateManifest.trustDownloadHost,
      );
    } catch (e) {
      return null;
    }
  }

  Future<void> writeAvailable(AppUpdateManifest manifest) =>
      prefs.setString(availableKey, jsonEncode(manifest.toJson()));

  Future<void> clearAvailable() => prefs.remove(availableKey);

  bool shouldCheck(DateTime now) {
    final last = readLastCheckAt();
    return last == null || now.difference(last) >= checkInterval;
  }

  DateTime? readLastCheckAt() {
    final ms = prefs.getInt(lastCheckKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> recordCheck(DateTime now) =>
      prefs.setInt(lastCheckKey, now.millisecondsSinceEpoch);

  /// 仅当前可用版本的稍后提醒生效，旧版本遗留的记录视为已过期。
  DateTime? readSnoozedUntil(String version) {
    final raw = prefs.getString(snoozeKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final data = jsonDecode(raw);
      if (data is! Map || data['version'] != version) return null;
      final ms = data['until'];
      return ms is num ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()) : null;
    } catch (e) {
      return null;
    }
  }

  Future<void> writeSnooze(String version, DateTime until) => prefs.setString(
        snoozeKey,
        jsonEncode({
          'version': version,
          'until': until.millisecondsSinceEpoch,
        }),
      );
}
