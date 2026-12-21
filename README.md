# BeeTracker

**BeeTracker** is a modern, local-first personal finance and expense tracking Android application built with Flutter, Drift (SQLite), Riverpod, and Supabase.

## Features

- **Local-First Architecture**: Fast, offline-ready SQLite storage (Drift) with zero mandatory sign-up.
- **Expense, Income & Transfers**: Multi-account, multi-ledger, multi-currency tracking with tags, categories, and receipt attachments.
- **Budgets & Recurring Transactions**: Automated recurring schedules, category budgets, and spending analytics.
- **Android Home Screen Widgets**: Overview, Net Worth, Quick Add, Budget, Recent Transactions, Dashboard, Spending Rhythm, and Bee Trail widgets.
- **Supabase Cloud Sync**: Optional end-to-end user-isolated PostgreSQL & Storage sync with Row Level Security (RLS), authentication, and server-side account deletion.
- **Material 3 & Edge-to-Edge**: Light/dark/OLED themes, predictive back navigation, and responsive layouts.

## Technology Stack

- **Framework**: Flutter 3.50+ / Dart 3.14+
- **State Management**: Riverpod (`flutter_riverpod`)
- **Local Database**: Drift (`drift`, `sqlite3_flutter_libs`)
- **Backend**: Supabase (`supabase_flutter`, PostgreSQL + RLS, Storage, Edge Functions)
- **Android Tooling**: Gradle 9.5.0, AGP 9.3.1, Kotlin 2.4.20, Java 17, compileSdk/targetSdk 36

## Environment & Supabase Setup

1. Copy `.env.example` to `.env`:
   ```bash
   cp .env.example .env
   ```
2. Fill in your Supabase project URL and **public publishable/anon key** (never embed `service_role` in the Android app):
   ```env
   APP_ENV=development
   SUPABASE_URL=https://your-project-ref.supabase.co
   SUPABASE_ANON_KEY=sb_publishable_...
   SUPABASE_STORAGE_BUCKET=beetracker-backups
   ```
3. Apply the SQL migrations in `supabase/migrations/` to your Supabase project and deploy `supabase/functions/delete-account/index.ts`.

## Building & Testing

```bash
# Install dependencies & generate localizations
flutter pub get
flutter gen-l10n

# Static analysis
flutter analyze --no-pub lib/ test/

# Run unit tests
flutter test test/security/ test/widget/widget_manager_test.dart test/widget/widget_spec_test.dart test/services/support_platform_contract_test.dart packages/flutter_cloud_sync_supabase/test/

# Build Debug APK (dev flavor)
flutter build apk --debug --flavor dev --dart-define-from-file=.env

# Build Release APK (prod flavor, arm64-v8a)
BEETRACKER_APK_ABI=arm64-v8a flutter build apk --release --flavor prod --dart-define-from-file=.env
```

## Security

See [SECURITY.md](SECURITY.md) for the security architecture, RLS design, and vulnerability reporting process.

## License & Attribution

BeeTracker is derived from [BeeCount](https://github.com/TNT-Likely/BeeCount) by `sunxiao (TNT-Likely)`.
Original copyright and license terms are preserved in [LICENSE](LICENSE), [COMMERCIAL_LICENSE.md](COMMERCIAL_LICENSE.md), and [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
