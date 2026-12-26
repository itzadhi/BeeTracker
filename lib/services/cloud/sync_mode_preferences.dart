import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

/// How much cloud history a user downloads onto this device.
/// Uploading local changes is always enabled across all modes.
enum SyncHistoryMode {
  everything,
  recentOnly,
  uploadOnly,
}

enum AttachmentDownloadMode {
  never,
  wifiOnly,
  always,
}

class SyncDeviceSettings {
  const SyncDeviceSettings({
    this.mode = SyncHistoryMode.everything,
    this.windowStartUtc,
    this.wifiOnly = false,
    this.attachments = AttachmentDownloadMode.wifiOnly,
    this.setupCompleted = false,
  });

  final SyncHistoryMode mode;
  final DateTime? windowStartUtc;
  final bool wifiOnly;
  final AttachmentDownloadMode attachments;
  final bool setupCompleted;

  SyncDeviceSettings copyWith({
    SyncHistoryMode? mode,
    DateTime? windowStartUtc,
    bool clearWindowStart = false,
    bool? wifiOnly,
    AttachmentDownloadMode? attachments,
    bool? setupCompleted,
  }) =>
      SyncDeviceSettings(
        mode: mode ?? this.mode,
        windowStartUtc:
            clearWindowStart ? null : (windowStartUtc ?? this.windowStartUtc),
        wifiOnly: wifiOnly ?? this.wifiOnly,
        attachments: attachments ?? this.attachments,
        setupCompleted: setupCompleted ?? this.setupCompleted,
      );

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        if (windowStartUtc != null)
          'windowStartUtc': windowStartUtc!.toUtc().toIso8601String(),
        'wifiOnly': wifiOnly,
        'attachments': attachments.name,
        'setupCompleted': setupCompleted,
      };

  static SyncDeviceSettings fromJson(Map<String, dynamic> json) {
    final modeName = json['mode']?.toString();
    final mode = SyncHistoryMode.values.firstWhere(
      (m) => m.name == modeName,
      orElse: () => SyncHistoryMode.everything,
    );
    final attName = json['attachments']?.toString();
    final attachments = AttachmentDownloadMode.values.firstWhere(
      (a) => a.name == attName,
      orElse: () => AttachmentDownloadMode.wifiOnly,
    );
    final startRaw = json['windowStartUtc']?.toString();
    return SyncDeviceSettings(
      mode: mode,
      windowStartUtc: startRaw != null ? DateTime.tryParse(startRaw)?.toUtc() : null,
      wifiOnly: json['wifiOnly'] == true,
      attachments: attachments,
      setupCompleted: json['setupCompleted'] == true,
    );
  }
}

/// Per-user, per-device storage for sync history preferences.
class SyncModePreferences {
  SyncModePreferences._();

  static String _keyFor(String userId) => 'wt_sync_mode_${userId.trim()}';

  static Future<SyncDeviceSettings> load(String userId) async {
    if (userId.trim().isEmpty) return const SyncDeviceSettings();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyFor(userId));
    if (raw == null || raw.isEmpty) return const SyncDeviceSettings();
    try {
      return SyncDeviceSettings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const SyncDeviceSettings();
    }
  }

  static Future<void> save(String userId, SyncDeviceSettings settings) async {
    if (userId.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyFor(userId), jsonEncode(settings.toJson()));
  }

  /// Wipes this user's sync preferences on logout / account switch.
  static Future<void> clearForUser(String userId) async {
    if (userId.trim().isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_keyFor(userId));
  }
}
