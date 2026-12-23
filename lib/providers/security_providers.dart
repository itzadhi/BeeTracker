import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/security/app_lock_service.dart';

// Whether the app is in locked state
final isAppLockedProvider = StateProvider<bool>((ref) => false);

// Whether privacy blur screen is displayed (during multi-task switching)
final showPrivacyScreenProvider = StateProvider<bool>((ref) => false);

// Whether app lock is enabled
final appLockEnabledProvider = StateProvider<bool>((ref) => false);

// Whether biometric recognition is enabled
final appLockBiometricEnabledProvider = StateProvider<bool>((ref) => false);

// Timeout (seconds): 0=immediately, 60=1 minute, 300=5 minutes, 900=15 minutes
final appLockTimeoutProvider = StateProvider<int>((ref) => 0);

// Initialize security-related Providers (called during splash phase)
final securityInitProvider = FutureProvider<void>((ref) async {
  final prefs = await SharedPreferences.getInstance();

  // Read app lock state
  final enabled = prefs.getBool('app_lock_enabled') ?? false;
  final biometric = prefs.getBool('app_lock_biometric_enabled') ?? false;
  final timeout = prefs.getInt('app_lock_timeout_seconds') ?? 0;

  ref.read(appLockEnabledProvider.notifier).state = enabled;
  ref.read(appLockBiometricEnabledProvider.notifier).state = biometric;
  ref.read(appLockTimeoutProvider.notifier).state = timeout;

  // Security check: lock enabled but no PIN, automatically disable
  if (enabled && !(await AppLockService.hasPin())) {
    ref.read(appLockEnabledProvider.notifier).state = false;
    await prefs.setBool('app_lock_enabled', false);
    return;
  }

  // If lock is enabled at startup, set to locked state
  if (enabled) {
    ref.read(isAppLockedProvider.notifier).state = true;
  }

  // Listen to Provider changes and persist
  ref.listen<bool>(appLockEnabledProvider, (prev, next) async {
    await prefs.setBool('app_lock_enabled', next);
  });
  ref.listen<bool>(appLockBiometricEnabledProvider, (prev, next) async {
    await prefs.setBool('app_lock_biometric_enabled', next);
  });
  ref.listen<int>(appLockTimeoutProvider, (prev, next) async {
    await prefs.setInt('app_lock_timeout_seconds', next);
  });
});
