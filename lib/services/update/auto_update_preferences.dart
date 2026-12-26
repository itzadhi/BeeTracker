import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Current plain-English consent text version shown before enabling auto-update.
const String kAutoUpdateConsentVersion = '1.0';

/// Persistent opt-in consent, schedule options, and diagnostics for auto-update.
class AutoUpdateSettings {
  const AutoUpdateSettings({
    this.enabled = false,
    this.wifiOnly = true,
    this.chargingOnly = false,
    this.notifyAfterUpdate = true,
    this.consentVersion,
    this.consentedAtIso,
    this.consentedAppVersion,
    this.deviceId = '',
    this.lastAutoCheckIso,
    this.lastAutoResult,
    this.recentInstalls = const <String>[],
  });

  final bool enabled;
  final bool wifiOnly;
  final bool chargingOnly;
  final bool notifyAfterUpdate;
  final String? consentVersion;
  final String? consentedAtIso;
  final String? consentedAppVersion;
  final String deviceId;
  final String? lastAutoCheckIso;
  final String? lastAutoResult;
  final List<String> recentInstalls;

  AutoUpdateSettings copyWith({
    bool? enabled,
    bool? wifiOnly,
    bool? chargingOnly,
    bool? notifyAfterUpdate,
    String? consentVersion,
    String? consentedAtIso,
    String? consentedAppVersion,
    String? deviceId,
    String? lastAutoCheckIso,
    String? lastAutoResult,
    List<String>? recentInstalls,
    bool clearConsent = false,
  }) {
    return AutoUpdateSettings(
      enabled: enabled ?? this.enabled,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      chargingOnly: chargingOnly ?? this.chargingOnly,
      notifyAfterUpdate: notifyAfterUpdate ?? this.notifyAfterUpdate,
      consentVersion:
          clearConsent ? null : (consentVersion ?? this.consentVersion),
      consentedAtIso:
          clearConsent ? null : (consentedAtIso ?? this.consentedAtIso),
      consentedAppVersion: clearConsent
          ? null
          : (consentedAppVersion ?? this.consentedAppVersion),
      deviceId: deviceId ?? this.deviceId,
      lastAutoCheckIso: lastAutoCheckIso ?? this.lastAutoCheckIso,
      lastAutoResult: lastAutoResult ?? this.lastAutoResult,
      recentInstalls: recentInstalls ?? this.recentInstalls,
    );
  }
}

class AutoUpdatePreferences {
  AutoUpdatePreferences._();

  static const String _kEnabled = 'auto_update_enabled';
  static const String _kWifiOnly = 'auto_update_wifi_only';
  static const String _kChargingOnly = 'auto_update_charging_only';
  static const String _kNotify = 'auto_update_notify_after';
  static const String _kConsentVer = 'auto_update_consent_version';
  static const String _kConsentedAt = 'auto_update_consented_at';
  static const String _kConsentedApp = 'auto_update_consented_app_version';
  static const String _kDeviceId = 'auto_update_device_id';
  static const String _kLastCheck = 'auto_update_last_check';
  static const String _kLastResult = 'auto_update_last_result';
  static const String _kHistory = 'auto_update_recent_installs';

  static Future<AutoUpdateSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    var deviceId = prefs.getString(_kDeviceId) ?? '';
    if (deviceId.isEmpty) {
      deviceId = sha256
          .convert(utf8.encode(DateTime.now().microsecondsSinceEpoch.toString()))
          .toString()
          .substring(0, 16);
      await prefs.setString(_kDeviceId, deviceId);
    }
    return AutoUpdateSettings(
      enabled: prefs.getBool(_kEnabled) ?? false,
      wifiOnly: prefs.getBool(_kWifiOnly) ?? true,
      chargingOnly: prefs.getBool(_kChargingOnly) ?? false,
      notifyAfterUpdate: prefs.getBool(_kNotify) ?? true,
      consentVersion: prefs.getString(_kConsentVer),
      consentedAtIso: prefs.getString(_kConsentedAt),
      consentedAppVersion: prefs.getString(_kConsentedApp),
      deviceId: deviceId,
      lastAutoCheckIso: prefs.getString(_kLastCheck),
      lastAutoResult: prefs.getString(_kLastResult),
      recentInstalls: prefs.getStringList(_kHistory) ?? const <String>[],
    );
  }

  static Future<AutoUpdateSettings> grantConsent({
    required String appVersion,
  }) async {
    final current = await load();
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final updated = current.copyWith(
      enabled: true,
      consentVersion: kAutoUpdateConsentVersion,
      consentedAtIso: nowIso,
      consentedAppVersion: appVersion,
      lastAutoResult: 'Auto-update enabled',
    );
    await save(updated);
    return updated;
  }

  static Future<AutoUpdateSettings> revokeConsent() async {
    final current = await load();
    final updated = current.copyWith(
      enabled: false,
      clearConsent: true,
      lastAutoResult: 'Auto-update turned off',
    );
    await save(updated);
    return updated;
  }

  static Future<void> save(AutoUpdateSettings s) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, s.enabled);
    await prefs.setBool(_kWifiOnly, s.wifiOnly);
    await prefs.setBool(_kChargingOnly, s.chargingOnly);
    await prefs.setBool(_kNotify, s.notifyAfterUpdate);
    await prefs.setString(_kDeviceId, s.deviceId);
    if (s.consentVersion != null) {
      await prefs.setString(_kConsentVer, s.consentVersion!);
    } else {
      await prefs.remove(_kConsentVer);
    }
    if (s.consentedAtIso != null) {
      await prefs.setString(_kConsentedAt, s.consentedAtIso!);
    } else {
      await prefs.remove(_kConsentedAt);
    }
    if (s.consentedAppVersion != null) {
      await prefs.setString(_kConsentedApp, s.consentedAppVersion!);
    } else {
      await prefs.remove(_kConsentedApp);
    }
    if (s.lastAutoCheckIso != null) {
      await prefs.setString(_kLastCheck, s.lastAutoCheckIso!);
    }
    if (s.lastAutoResult != null) {
      await prefs.setString(_kLastResult, s.lastAutoResult!);
    }
    await prefs.setStringList(_kHistory, s.recentInstalls.take(5).toList());
  }

  static Future<AutoUpdateSettings> recordInstalledVersion(String label) async {
    final current = await load();
    final next = <String>[
      label,
      ...current.recentInstalls.where((e) => e != label),
    ].take(5).toList();
    final updated = current.copyWith(recentInstalls: next);
    await save(updated);
    return updated;
  }

  /// Deterministic staged-rollout cohort check (0–99 bucket).
  static bool isInRolloutCohort({
    required String userId,
    required String deviceId,
    required int rolloutPercent,
  }) {
    if (rolloutPercent <= 0) return false;
    if (rolloutPercent >= 100) return true;
    final digest = sha256.convert(utf8.encode('$userId::$deviceId')).bytes;
    final bucket = ((digest[0] << 8) | digest[1]) % 100;
    return bucket < rolloutPercent;
  }
}
