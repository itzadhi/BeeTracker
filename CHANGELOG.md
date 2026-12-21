# Changelog

## 1.0.0 — BeeTracker Initial Release

### Migration & Rebranding
- Migrated and rebranded to **BeeTracker** (`com.beetracker.app`, `beetracker://` deep links).
- Converted application resources, UI strings, and documentation to English.
- Removed Apple/iOS-only components (`ios/`, `flutter_cloud_sync_icloud`, `in_app_purchase_storekit`, `webview_flutter_wkwebview`).

### Android & Framework Modernization
- Upgraded to Flutter 3.50.3 / Dart 3.14.3 compatibility (`intl: ^0.20.3`, `CardThemeData`, `l10n.yaml` cleanup).
- Upgraded Gradle wrapper to `9.5.0`, Android Gradle Plugin to `9.3.1`, and Kotlin Gradle Plugin to `2.4.20`.
- Enabled Predictive Back (`android:enableOnBackInvokedCallback="true"`) and edge-to-edge system bar styling.

### Supabase & Security Hardening
- Added normalized PostgreSQL schema, indexes, and strict Row Level Security (RLS) migrations (`supabase/migrations/`).
- Added private `beetracker-backups` Storage bucket policies and `delete-account` Edge Function.
- Added `.env.example` and `AppEnv` compile-time configuration (`--dart-define-from-file=.env`).
- Hardened `AndroidManifest.xml` (`allowBackup="false"`, `network_security_config.xml`, removed `requestLegacyExternalStorage`).
- Added `LoggerService.redactSecrets()` and storage path traversal validation.
