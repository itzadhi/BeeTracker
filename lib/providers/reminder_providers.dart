import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/app_localizations.dart';
import '../utils/app_localizations_resolver.dart';
import '../utils/notification_factory.dart';
import '../utils/notification_util.dart';
import 'language_provider.dart';

/// OS boundary only; preference storage and reminder state remain real.
final reminderNotificationsProvider =
    Provider<NotificationUtil>((ref) => NotificationFactory.getInstance());

/// 记账提醒设置
class ReminderSettings {
  final bool isEnabled;
  final int hour; // 0-23
  final int minute; // 0-59

  const ReminderSettings({
    required this.isEnabled,
    required this.hour,
    required this.minute,
  });

  factory ReminderSettings.defaultSettings() {
    return const ReminderSettings(
      isEnabled: false,
      hour: 21, // Default 9 PM
      minute: 0,
    );
  }

  ReminderSettings copyWith({
    bool? isEnabled,
    int? hour,
    int? minute,
  }) {
    return ReminderSettings(
      isEnabled: isEnabled ?? this.isEnabled,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
    );
  }

  String get timeString {
    final h = hour.toString().padLeft(2, '0');
    final m = minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReminderSettings &&
          runtimeType == other.runtimeType &&
          isEnabled == other.isEnabled &&
          hour == other.hour &&
          minute == other.minute;

  @override
  int get hashCode => isEnabled.hashCode ^ hour.hashCode ^ minute.hashCode;
}

/// 记账提醒设置的StateNotifier
class ReminderSettingsNotifier extends StateNotifier<ReminderSettings> {
  ReminderSettingsNotifier(this._ref)
      : super(ReminderSettings.defaultSettings()) {
    _loadSettings();
  }

  final Ref _ref;

  /// Notification copy is fetched according to in-app language settings (ref injected by provider); see resolveAppLocalizations.
  AppLocalizations get _l10n =>
      resolveAppLocalizations(_ref.read(languageProvider));

  static const String _keyEnabled = 'reminder_enabled';
  static const String _keyHour = 'reminder_hour';
  static const String _keyMinute = 'reminder_minute';

  /// Load settings
  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isEnabled = prefs.getBool(_keyEnabled) ?? false;
      final hour = prefs.getInt(_keyHour) ?? 21;
      final minute = prefs.getInt(_keyMinute) ?? 0;

      state = ReminderSettings(
        isEnabled: isEnabled,
        hour: hour,
        minute: minute,
      );
    } catch (e) {
      // Keep default settings
    }
  }

  /// Save settings
  Future<void> _saveSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyEnabled, state.isEnabled);
      await prefs.setInt(_keyHour, state.hour);
      await prefs.setInt(_keyMinute, state.minute);
    } catch (e) {
      // Ignore save error
    }
  }

  /// Update enabled state
  Future<void> updateEnabled(bool enabled) async {
    state = state.copyWith(isEnabled: enabled);
    await _saveSettings();

    final notificationUtil = _ref.read(reminderNotificationsProvider);
    if (enabled) {
      await notificationUtil.scheduleDailyReminder(
        id: 1001,
        title: _l10n.reminderTitle,
        body: _l10n.reminderDailyBody,
        hour: state.hour,
        minute: state.minute,
      );
    } else {
      await notificationUtil.cancelNotification(1001);
    }
  }

  /// Update reminder time
  Future<void> updateTime(int hour, int minute) async {
    state = state.copyWith(hour: hour, minute: minute);
    await _saveSettings();

    // If reminders are enabled, reset notifications
    if (state.isEnabled) {
      final notificationUtil = _ref.read(reminderNotificationsProvider);
      await notificationUtil.scheduleDailyReminder(
        id: 1001,
        title: _l10n.reminderTitle,
        body: _l10n.reminderDailyBody,
        hour: hour,
        minute: minute,
      );
    }
  }

  /// Update full settings
  Future<void> updateSettings(ReminderSettings settings) async {
    state = settings;
    await _saveSettings();

    final notificationUtil = _ref.read(reminderNotificationsProvider);
    if (settings.isEnabled) {
      await notificationUtil.scheduleDailyReminder(
        id: 1001,
        title: _l10n.reminderTitle,
        body: _l10n.reminderDailyBody,
        hour: settings.hour,
        minute: settings.minute,
      );
    } else {
      await notificationUtil.cancelNotification(1001);
    }
  }
}

/// 记账提醒设置Provider
final reminderSettingsProvider =
    StateNotifierProvider<ReminderSettingsNotifier, ReminderSettings>((ref) {
  return ReminderSettingsNotifier(ref);
});
