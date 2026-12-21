import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;
import 'app_localizations_resolver.dart';
import 'notification_util.dart' as util;

/// Android 特定的通知实现
class AndroidNotificationUtil implements util.NotificationUtil {
  final FlutterLocalNotificationsPlugin _plugin;
  final MethodChannel _channel = const MethodChannel('notification_channel');
  bool _initialized = false;

  AndroidNotificationUtil(this._plugin);

  @override
  Future<void> initialize() async {
    if (_initialized) return;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    await _plugin.initialize(initSettings);

    // 初始化后立即请求权限
    await requestPermissions();

    _initialized = true;

    debugPrint('[Android] Notification service initialized');
  }

  @override
  Future<bool> requestPermissions() async {
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin == null) return false;

    // 请求基础通知权限
    final granted = await androidPlugin.requestNotificationsPermission();
    debugPrint('[Android] Base notification permission: ${granted ?? false}');

    // 请求精确闹钟权限 (Android 12+)
    try {
      await androidPlugin.requestExactAlarmsPermission();
      final canScheduleExact = await androidPlugin.canScheduleExactNotifications();
      debugPrint('[Android] Exact alarm permission: ${canScheduleExact ?? false}');
    } catch (e) {
      debugPrint('[Android] Failed to request exact alarm permission: $e');
    }

    return granted ?? false;
  }

  /// 确保渠道存在并刷新本地化名字/描述。
  ///
  /// 不用 AndroidNotificationDetails 的 channelAction: update——插件对
  /// 「渠道不存在 + update」直接跳过创建,通知发到不存在的渠道被系统静默
  /// 丢弃(全新安装的首条通知会丢)。createNotificationChannel 无条件执行
  /// setup:缺失时创建,已存在时刷新名字/描述(Android 创建后仅这两项可由
  /// 应用更新),升级用户的旧渠道名由此随应用内语言刷新(#576)。
  Future<void> _ensureChannel(
    String id,
    String name,
    String description, {
    Importance importance = Importance.max,
  }) async {
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (androidPlugin == null) return;
    try {
      await androidPlugin.createNotificationChannel(AndroidNotificationChannel(
        id,
        name,
        description: description,
        importance: importance,
        playSound: true,
        enableVibration: true,
        enableLights: true,
      ));
    } catch (e) {
      debugPrint('[Android] Failed to create notification channel: $e');
    }
  }

  @override
  Future<void> scheduleDailyReminder({
    required int id,
    required String title,
    required String body,
    required int hour,
    required int minute,
  }) async {
    if (!_initialized) await initialize();

    final scheduledDate = util.calculateNextReminderTime(hour, minute);
    final tzScheduledDate = util.convertToTZDateTime(scheduledDate);

    final l10n = resolveAppLocalizations(null);
    await _ensureChannel(
      'accounting_reminder',
      l10n.reminderTitle,
      l10n.reminderDailyTitle,
    );
    final androidDetails = AndroidNotificationDetails(
      'accounting_reminder',
      l10n.reminderTitle,
      channelDescription: l10n.reminderDailyTitle,
      importance: Importance.max,
      priority: Priority.max,
      ticker: l10n.reminderTitle,
      icon: '@mipmap/ic_launcher',
      enableVibration: true,
      playSound: true,
      enableLights: true,
      fullScreenIntent: true,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
      autoCancel: true,
      ongoing: false,
      showWhen: true,
    );

    final notificationDetails = NotificationDetails(android: androidDetails);

    try {
      // 使用 exactAllowWhileIdle 确保休眠时也能触发
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        tzScheduledDate,
        notificationDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time, // 每天重复
      );

      debugPrint('[Android] Daily reminder scheduled: $hour:$minute');
      debugPrint('[Android] Next reminder time: $scheduledDate');
      debugPrint('[Android] Schedule mode: exactAllowWhileIdle');
      debugPrint('[Android] Daily repeat: ${DateTimeComponents.time}');

      // 设置7天备用提醒（防止系统清理定时任务）
      debugPrint('[Android] Scheduling 7-day backup reminders...');
      await _scheduleBackupReminders(id, title, body, hour, minute);

      // 设置 AlarmManager 备用
      await _scheduleAlarmManagerBackup(id, title, body, scheduledDate);
    } catch (e) {
      debugPrint('[Android] Flutter notification scheduling failed: $e');
      // 降级到 AlarmManager
      await _scheduleAlarmManagerBackup(id, title, body, scheduledDate);
    }
  }

  @override
  Future<void> scheduleOnceReminder({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDate,
  }) async {
    if (!_initialized) await initialize();

    final tzScheduledDate = util.convertToTZDateTime(scheduledDate);

    final l10n = resolveAppLocalizations(null);
    await _ensureChannel(
      'accounting_reminder',
      l10n.reminderTitle,
      l10n.reminderDailyTitle,
    );
    final androidDetails = AndroidNotificationDetails(
      'accounting_reminder',
      l10n.reminderTitle,
      channelDescription: l10n.reminderDailyTitle,
      importance: Importance.max,
      priority: Priority.max,
      ticker: l10n.reminderTitle,
      icon: '@mipmap/ic_launcher',
      enableVibration: true,
      playSound: true,
      enableLights: true,
      fullScreenIntent: true,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
    );

    final notificationDetails = NotificationDetails(android: androidDetails);

    await _plugin.zonedSchedule(
      id,
      title,
      body,
      tzScheduledDate,
      notificationDetails,
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );

    debugPrint('[Android] One-time reminder scheduled: $scheduledDate');
  }

  @override
  Future<void> cancelNotification(int id) async {
    if (!_initialized) await initialize();

    debugPrint('[Android] Cancelling all reminders...');

    // 取消主要提醒
    await _plugin.cancel(id);
    debugPrint('[Android] Cancelled primary reminder (ID: $id)');

    // 取消所有7天备用提醒
    debugPrint('[Android] Cancelled backup reminders (ID: ${id + 1} - ${id + 7})');
    for (int i = 1; i <= 7; i++) {
      await _plugin.cancel(id + i);
    }

    // 同时取消 AlarmManager 备用
    try {
      debugPrint('[Android] Cancelled AlarmManager backup reminder (ID: ${id + 100})');
      await _channel.invokeMethod('cancelNotification', {
        'notificationId': id + 100,
      });
    } catch (e) {
      debugPrint('[Android] Failed to cancel AlarmManager backup: $e');
    }

    debugPrint('[Android] All reminders cancelled (including backups)');
  }

  @override
  Future<void> cancelAllNotifications() async {
    if (!_initialized) await initialize();
    await _plugin.cancelAll();
    debugPrint('[Android] All notifications cancelled');
  }

  @override
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!_initialized) await initialize();

    final l10n = resolveAppLocalizations(null);
    await _ensureChannel(
      'accounting_reminder',
      l10n.reminderTitle,
      l10n.reminderDailyTitle,
    );
    final androidDetails = AndroidNotificationDetails(
      'accounting_reminder',
      l10n.reminderTitle,
      channelDescription: l10n.reminderDailyTitle,
      importance: Importance.max,
      priority: Priority.max,
      ticker: l10n.reminderTitle,
      icon: '@mipmap/ic_launcher',
      enableVibration: true,
      playSound: true,
      enableLights: true,
    );

    final notificationDetails = NotificationDetails(android: androidDetails);

    await _plugin.show(id, title, body, notificationDetails);
    debugPrint('[Android] Instant notification displayed: $title');
  }

  @override
  Future<List<PendingNotificationRequest>> getPendingNotifications() async {
    if (!_initialized) await initialize();
    return await _plugin.pendingNotificationRequests();
  }

  @override
  Future<bool> checkPermissionStatus() async {
    final androidPlugin = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

    if (androidPlugin == null) return false;

    final enabled = await androidPlugin.areNotificationsEnabled();
    return enabled ?? false;
  }

  /// 调度7天备用提醒（防止系统清理定时任务）
  Future<void> _scheduleBackupReminders(
    int id,
    String title,
    String body,
    int hour,
    int minute,
  ) async {
    try {
      final now = DateTime.now();

      // 调度未来7天的单独提醒作为备用
      for (int i = 1; i <= 7; i++) {
        final backupDate = DateTime(now.year, now.month, now.day + i, hour, minute);
        final tzBackupDate = tz.TZDateTime.from(backupDate, tz.local);
        final backupId = id + i;

        debugPrint('[Android] Scheduled backup reminder $i/7 (ID: $backupId): $backupDate');

        final l10n = resolveAppLocalizations(null);
        await _ensureChannel(
          'accounting_reminder_backup',
          l10n.reminderBackupChannelName,
          l10n.reminderBackupChannelDescription,
        );
        final androidDetails = AndroidNotificationDetails(
          'accounting_reminder_backup',
          l10n.reminderBackupChannelName,
          channelDescription: l10n.reminderBackupChannelDescription,
          importance: Importance.max,
          priority: Priority.max,
          ticker: l10n.reminderTitle,
          icon: '@mipmap/ic_launcher',
          enableVibration: true,
          playSound: true,
          enableLights: true,
          category: AndroidNotificationCategory.reminder,
          visibility: NotificationVisibility.public,
        );

        final notificationDetails = NotificationDetails(android: androidDetails);

        await _plugin.zonedSchedule(
          backupId,
          title,
          body,
          tzBackupDate,
          notificationDetails,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
      }
      debugPrint('[Android] All 7-day backup reminders scheduled');
    } catch (e) {
      debugPrint('[Android] Failed to schedule backup reminders: $e');
    }
  }

  /// 使用 AlarmManager 作为备用调度（Android 特有）
  Future<void> _scheduleAlarmManagerBackup(
    int id,
    String title,
    String body,
    DateTime scheduledDate,
  ) async {
    try {
      await _channel.invokeMethod('scheduleNotification', {
        'title': title,
        'body': body,
        'scheduledTimeMillis': scheduledDate.millisecondsSinceEpoch,
        'notificationId': id + 100, // Use a distinct ID to avoid conflicts
      });

      debugPrint('[Android] AlarmManager backup scheduled');
    } catch (e) {
      debugPrint('[Android] AlarmManager backup scheduling failed: $e');
    }
  }

  /// 检查电池优化状态（Android 特有）
  Future<bool> isIgnoringBatteryOptimizations() async {
    try {
      final result = await _channel.invokeMethod('isIgnoringBatteryOptimizations');
      return result ?? false;
    } catch (e) {
      debugPrint('[Android] Failed to check battery optimization status: $e');
      return false;
    }
  }

  /// 请求忽略电池优化（Android 特有）
  Future<bool> requestIgnoreBatteryOptimizations() async {
    try {
      final result = await _channel.invokeMethod('requestIgnoreBatteryOptimizations');
      return result ?? false;
    } catch (e) {
      debugPrint('[Android] Failed to request ignoring battery optimizations: $e');
      return false;
    }
  }

  /// 打开应用设置（Android 特有）
  Future<void> openAppSettings() async {
    try {
      await _channel.invokeMethod('openAppSettings');
    } catch (e) {
      debugPrint('[Android] Failed to open app settings: $e');
    }
  }

  /// 打开通知渠道设置（Android 特有）
  Future<void> openNotificationChannelSettings() async {
    try {
      await _channel.invokeMethod('openNotificationChannelSettings');
    } catch (e) {
      debugPrint('[Android] Failed to open notification channel settings: $e');
    }
  }

  /// 获取电池优化详细信息（Android 特有）
  Future<Map<String, dynamic>> getBatteryOptimizationInfo() async {
    try {
      final result = await _channel.invokeMethod('getBatteryOptimizationInfo');
      return Map<String, dynamic>.from(result ?? {});
    } catch (e) {
      debugPrint('[Android] Failed to get battery optimization info: $e');
      return {
        'isIgnoring': false,
        'canRequest': false,
        'manufacturer': 'Unknown',
        'model': 'Unknown',
        'androidVersion': 'Unknown',
      };
    }
  }

  /// 获取通知渠道详细信息（Android 特有）
  Future<Map<String, dynamic>> getNotificationChannelInfo() async {
    try {
      final result = await _channel.invokeMethod('getNotificationChannelInfo');
      return Map<String, dynamic>.from(result ?? {});
    } catch (e) {
      debugPrint('[Android] Failed to get notification channel info: $e');
      return {
        'isEnabled': false,
        'importance': 'unknown',
        'sound': false,
        'vibration': false,
      };
    }
  }
}
