# BeeTracker Isolation Report (`docs/security/isolation-report.md`)

**Date:** 2026-12-25  
**Branch:** `feat/releases-security-rust`

## 1. Server Data Isolation (Supabase + API)
- **RLS policies:** `supabase/migrations/*.sql` contains **53** `ENABLE ROW LEVEL SECURITY` / `CREATE POLICY` statements across the 11 user tables (`profiles`, `ledgers`, `ledger_members`, `accounts`, `categories`, `tags`, `transactions`, `transaction_tags`, `transaction_attachments`, `budgets`, `recurring_transactions`).
- **API auth enforcement:** Verified live via `api-backend/tests/isolation.test.mjs`:
  - `GET /v1/sync/status` without token -> `401 UNAUTHORIZED`
  - `GET /v1/sync/status` with tampered token -> `401`
  - `POST /v1/auth/delete-account` without/tampered token -> `401`
  - `GET /v1/config` -> exposes no `service_role`, `github_pat_`, or `GITHUB_TOKEN`
  - `GET /status.json` -> exposes no secrets, emails, or stack traces
- **Service-role boundary:** `SUPABASE_SERVICE_ROLE_KEY` is restricted exclusively to server-side account deletion (`api/auth/delete-account.ts`) and never returned to clients.

## 2. Local App Isolation
- **Single auth state machine:** `lib/providers/auth_state_machine.dart` tracks `signedOut -> signingIn -> loadingProfile -> syncing -> ready -> signingOut` with monotonic `sessionId`. Late responses from a previous session are discarded.
- **Ordered sign-out & wipe:** `AccountIsolationService.clearLocalUserData()` stops connectivity listeners, clears user-scoped offline queues, deletes all user Drift tables in a transaction, clears cached avatars and `PaintingBinding.instance.imageCache`, and resets prefs (`displayName`, `active_local_user_id`, `current_ledger_id`, `note_history`).
- **Account switch check:** `AccountIsolationService.ensureIsolatedForUser()` wipes local data automatically whenever the authenticated `userId` differs from `active_local_user_id`.

## 3. Android App Isolation (`android/app/src/main/AndroidManifest.xml`)
- **Backup disabled:** `android:allowBackup="false"`.
- **Network security:** `android:networkSecurityConfig="@xml/network_security_config"`.
- **Exported components:** Only `.MainActivity` is `android:exported="true"`. `FileProvider`, `NotificationReceiver`, and `NotificationClickReceiver` are `android:exported="false"`.
- **Release hardening:** Production builds require `key.properties` / CI secrets when `BEETRACKER_REQUIRE_PRODUCTION_SIGNING=true`.

## 4. Update Path Isolation
- **Private repo protection:** When `GITHUB_REPO_PRIVATE=true`, `/v1/app/version` returns `/v1/app/download` and never exposes `GITHUB_TOKEN` or GitHub asset URLs.
- **Integrity verification:** `AppUpdateVerifier.verifyAndCleanupIfInvalid()` computes streaming SHA-256 and deletes any unverified APK immediately.
- **Pending enhancement:** Add native Android PackageManager signing-certificate comparison before launching `PackageInstaller` (requires Kotlin channel update + device verification).

## 5. Gaps / Needs Approval or Live Test
- Full authenticated User A vs User B live cross-user CRUD test requires two disposable test accounts/JWTs in CI secrets.
- `FLAG_SECURE` screenshot blocking on sensitive screens awaits user approval.
