# BeeTracker Next — Stack & Package Rationale

- **Flutter `3.50.3` / Dart `3.14.3`**: Latest stable SDK with `material_ui` (replacing deprecated `package:flutter/material.dart`).
- **Android**: AGP `9.3.1`, Gradle `9.5.0`, Kotlin `2.4.20` (built-in Kotlin), `compileSdk 36`, `targetSdk 36`, `minSdk 24`.

## Packages (`pubspec.yaml`)
- `material_ui`: Official Material 3 UI library in Flutter 3.50+ (replaces deprecated `flutter/material.dart`).
- `flutter_localizations`: Locale & date/time localization delegates.
- `flutter_riverpod` (`^3.5.0`): Code-free `NotifierProvider` / `AsyncNotifierProvider` state management with fine-grained `select` rebuilds.
- `go_router` (`^18.2.1`): Declarative routing with `refreshListenable` driven by the single auth state machine.
- `sqflite` (`^2.4.8`): Lightweight per-user SQLite storage (`beetracker_<userId>.db`) with explicit indexes and zero codegen.
- `path_provider` & `path`: App directory resolution and safe cross-platform file paths.
- `intl`: INR (`₹`) currency formatting and date/time formatting.
- `shared_preferences`: Fast synchronous-read startup cache for theme mode and active user/ledger IDs.
- `connectivity_plus`: Network reachability listener for triggering queued offline syncs.
- `supabase_flutter`: Authentication (Email + Google OAuth), PostgREST sync, and Storage.
- `http`: Lightweight REST client for `https://beetracker-api.vercel.app` (`/api/config`, `/api/health`, `/api/auth/delete-account`).
- `app_links`: Deep-link listener for `beetracker://auth-callback`.
- `local_auth`: Biometric / device credential App Lock.
- `flutter_local_notifications` & `timezone`: Local bookkeeping & bill due reminders in device/IST timezone.
- `file_picker` & `csv`: CSV/JSON backup import and export.
- `share_plus` & `gal`: System share sheet and saving summary share cards to gallery.
- `image_picker` & `flutter_image_compress`: Receipt & avatar picking with size-capped compression.
- `uuid` & `crypto`: Deterministic `sync_id` UUIDs and content hashing.
- `url_launcher`: Opening external privacy policy / reset links safely.
