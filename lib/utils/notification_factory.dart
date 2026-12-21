import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'notification_util.dart';
import 'notification_android.dart';
import 'notification_ios.dart';

/// Notification factory - creates the platform-specific notification implementation
class NotificationFactory {
  static NotificationUtil? _instance;
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  /// Returns the platform-specific notification helper instance
  static NotificationUtil getInstance() {
    if (_instance != null) return _instance!;

    if (Platform.isAndroid) {
      _instance = AndroidNotificationUtil(_plugin);
    } else if (Platform.isIOS) {
      _instance = IOSNotificationUtil(_plugin);
    } else {
      throw UnsupportedError('Unsupported platform: ${Platform.operatingSystem}');
    }

    return _instance!;
  }

  /// Initializes timezone data (must be called before using notification services)
  static void initializeTimeZone() {
    try {
      tz.initializeTimeZones();

      // Try Asia/Kolkata as default regional fallback
      try {
        tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
        debugPrint('[Timezone] Set to: Asia/Kolkata');
      } catch (e) {
        // Fall back to system timezone
        debugPrint('[Timezone] Using system timezone: ${tz.local.name}');
      }

      debugPrint('[Timezone] Timezone initialization complete');
    } catch (e) {
      debugPrint('[Timezone] Timezone initialization failed: $e');
    }
  }

  /// Resets the cached instance (for testing)
  static void reset() {
    _instance = null;
  }
}
