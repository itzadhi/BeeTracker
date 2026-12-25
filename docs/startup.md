# BeeTracker Startup & Preloading Audit (`docs/startup.md`)

## Measured Blocking Work Found Before `runApp()` (`lib/main.dart`)
1. `NotificationFactory.initializeTimeZone()` (synchronous init before first frame)
2. `await notificationUtil.initialize()` (plugin channel round-trip blocking first frame)
3. `await _restoreUserReminder()` (SQLite/SharedPreferences read blocking first frame)
4. `ReminderMonitorService().startMonitoring()` (lifecycle observer before first frame)

## Recommended Preload Order
1. **Before first frame (synchronous/fast only):** `WidgetsFlutterBinding.ensureInitialized()`, `SystemChrome.setEnabledSystemUIMode(edgeToEdge)`, read theme mode & `active_local_user_id` from SharedPreferences so zero white/wrong-theme flash occurs.
2. **First frame:** Render Android 12+ native splash seamlessly into the matching dark/light `BeeTheme` skeleton.
3. **Post-first-frame (`addPostFrameCallback`):** Initialize notifications, reminders, timezone, update check (`/v1/app/version`), and background cloud sync (`SupabaseDataSyncService.syncAll()`).
4. **Home preload (user-scoped, parallel):** Current user profile, cached balance summary row, recent transactions (paginated 25 rows), accounts, categories, and settings. Wipe immediately on logout/user switch.

## Baseline Metrics (Measured on `bee_test` Emulator)
- **AVD:** `bee_test` (`system-images/android-35/google_apis_playstore/x86_64`, 2 GB RAM, 4 cores, pixel_6)
- **Cold boot time:** `55s` (`BOOT_COMPLETED`)
- **Installed package:** `com.beetracker.app.dev.debug/com.beetracker.app.MainActivity`
- **Debug memory (`dumpsys meminfo`):** `TOTAL PSS: 347,906 KB (~339.8 MB)`, `TOTAL RSS: 438,372 KB`
- **Screenshot:** `docs/emulator-tests/01_app_home.png` (BeeTracker splash screen rendered cleanly)
- Note: Use a release/profile build on a real device via wireless ADB for final production frame/cold-start budgets.
