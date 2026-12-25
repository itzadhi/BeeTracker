import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../../config/app_env.dart';
import '../system/logger_service.dart';

/// Typed release payload returned by `GET /v1/app/version`.
class AppVersionInfo {
  const AppVersionInfo({
    required this.latestVersion,
    required this.versionCode,
    required this.minSupportedVersionCode,
    required this.releaseNotes,
    required this.mandatory,
    required this.apkSize,
    this.publishedAt,
    this.sha256,
    this.downloadUrl,
  });

  final String latestVersion;
  final int versionCode;
  final int minSupportedVersionCode;
  final String releaseNotes;
  final String? publishedAt;
  final bool mandatory;
  final int apkSize;
  final String? sha256;
  final Uri? downloadUrl;

  bool isNewerThan(int installedVersionCode) =>
      versionCode > installedVersionCode;

  bool isBlockingFor(int installedVersionCode) =>
      isNewerThan(installedVersionCode) &&
      (mandatory || installedVersionCode < minSupportedVersionCode);

  static String get endpointUrl {
    final base = AppEnv.apiBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return '$base/v1/app/version';
  }

  static AppVersionInfo? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final latest = raw['latest_version'];
    final code = raw['version_code'];
    if (latest is! String || latest.trim().isEmpty) return null;
    if (code is! num || code.toInt() <= 0) return null;

    final minCodeRaw = raw['min_supported_version_code'];
    final minCode = minCodeRaw is num && minCodeRaw.toInt() >= 0
        ? minCodeRaw.toInt()
        : 0;
    final notesRaw = raw['release_notes'];
    final notes = notesRaw is String && notesRaw.trim().isNotEmpty
        ? notesRaw.trim()
        : 'Bug fixes and performance improvements.';
    final apkSizeRaw = raw['apk_size'];
    final apkSize =
        apkSizeRaw is num && apkSizeRaw.toInt() >= 0 ? apkSizeRaw.toInt() : 0;
    final shaRaw = raw['sha256']?.toString().trim().toLowerCase();
    final shaValid = shaRaw != null && RegExp(r'^[a-f0-9]{64}$').hasMatch(shaRaw)
        ? shaRaw
        : null;
    final dlRaw = raw['download_url']?.toString().trim();
    final dlUri = dlRaw != null && dlRaw.isNotEmpty ? Uri.tryParse(dlRaw) : null;
    final safeDlUri =
        dlUri != null && (dlUri.scheme == 'https' || dlUri.scheme == 'http')
            ? dlUri
            : null;

    return AppVersionInfo(
      latestVersion: latest.trim(),
      versionCode: code.toInt(),
      minSupportedVersionCode: minCode,
      releaseNotes: notes,
      publishedAt: raw['published_at']?.toString().trim(),
      mandatory: raw['mandatory'] == true,
      apkSize: apkSize,
      sha256: shaValid,
      downloadUrl: safeDlUri,
    );
  }

  Map<String, dynamic> toJson() => {
        'latest_version': latestVersion,
        'version_code': versionCode,
        'min_supported_version_code': minSupportedVersionCode,
        'release_notes': releaseNotes,
        if (publishedAt != null) 'published_at': publishedAt,
        'mandatory': mandatory,
        'apk_size': apkSize,
        if (sha256 != null) 'sha256': sha256,
        if (downloadUrl != null) 'download_url': downloadUrl.toString(),
      };

  static AppVersionInfo? tryDecode(String? jsonString) {
    if (jsonString == null || jsonString.isEmpty) return null;
    try {
      return tryParse(jsonDecode(jsonString));
    } catch (e) {
      logger.warning('AppUpdate', 'Failed to decode cached version info: $e');
      return null;
    }
  }
}

/// Verifies downloaded APK integrity using streaming SHA-256.
/// Deletes [file] immediately if verification fails.
class AppUpdateVerifier {
  AppUpdateVerifier._();

  static Future<String> computeSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString().toLowerCase();
  }

  static Future<bool> verifyAndCleanupIfInvalid({
    required File file,
    required String? expectedSha256,
  }) async {
    if (expectedSha256 == null ||
        !RegExp(r'^[a-fA-F0-9]{64}$').hasMatch(expectedSha256)) {
      await _safeDelete(file);
      return false;
    }
    if (!await file.exists()) return false;
    final actual = await computeSha256(file);
    final matches = actual == expectedSha256.toLowerCase();
    if (!matches) {
      logger.error(
        'AppUpdate',
        'Downloaded APK SHA-256 mismatch; deleting unverified file.',
      );
      await _safeDelete(file);
    }
    return matches;
  }

  static Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      logger.warning('AppUpdate', 'Failed to delete unverified APK: $e');
    }
  }
}

/// Human-readable file size formatter (bytes -> KB/MB).
String formatApkSize(int bytes) {
  if (bytes <= 0) return 'Unknown size';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
