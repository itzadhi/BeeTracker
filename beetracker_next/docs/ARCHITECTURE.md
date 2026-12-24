# BeeTracker Next — Architecture

## Structure
```text
beetracker_next/lib/
  app/                          Bootstrap, GoRouter, root BeeApp & deep links
  core/
    env/                        Typed, fail-fast compile-time AppEnv
    storage/                    UserDatabaseManager (per-user SHA-256 SQLite files)
    theme/                      Design tokens (AppTokens, BeeColors) & ThemeModeController
    utils/                      Money (integer paise), InrFormat, secret-redacting AppLogger
  features/
    analytics/                  Monthly breakdown & swipeable Annual Report poster
    accounts/                   Accounts & net worth management
    auth/                       Single AuthController state machine, Login, Signup, Onboarding
    budgets/                    Period budgets with progress tracking
    calendar/                   Monthly transaction calendar view
    categories/                 Category management & transaction migration
    home/                       Reference Home dashboard with live Cloud Sync heartbeat
    import_export/              CSV import & export
    ledgers/                    Personal & shared ledger switcher
    migration/                  Non-destructive legacy Drift SQLite migrator
    recurring/                  Recurring bill schedules
    settings/                   Settings, Data Management, App Lock, Reminders, Logs, Privacy
    sync/                       Paginated, batched, LWW offline-first SyncEngine
    tags/                       User-created tag management
    transactions/               Models, FinanceRepository, Editor (calculator), Bill details, Search
  shared/widgets/               BeePulseLoader & BeeSkeletonBox
```

## Key Invariants
1. **User Isolation:** Every user gets their own SQLite file (`beetracker_<sha256_prefix>.db`). Sign-out wipes the database file and resets all Riverpod state. A monotonic `sessionEpoch` discards late async responses from prior sessions.
2. **Money Integrity:** `Money` and `InrFormat` operate on integer minor units (`paise`). Rounding occurs before sign selection so zero never renders as `-₹0`.
3. **Offline-First Sync:** Reads always serve local SQLite immediately. Mutations write to SQLite and `sync_queue` in a single transaction, then `SyncEngine` flushes in dependency order with exponential backoff and LWW conflict protection.
4. **Zero Secrets in APK:** Only public configuration (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `API_BASE_URL`) is injected via `--dart-define-from-file`. Service-role keys live strictly in Vercel Production.
