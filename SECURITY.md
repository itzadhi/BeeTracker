# Security Policy — BeeTracker

## Reporting a Vulnerability

If you discover a security vulnerability in BeeTracker, please open a private security advisory on GitHub (`https://github.com/itzadhi/BeeTracker/security/advisories/new`) rather than disclosing it publicly.

## Security Architecture

- **Local-First Storage**: Financial records are stored locally in SQLite (Drift) with `android:allowBackup="false"` to prevent unencrypted ADB/cloud backups.
- **Transport Security**: `network_security_config.xml` enforces HTTPS (`cleartextTrafficPermitted="false"`).
- **Supabase Integration**:
  - Only the public publishable/anon key is ever passed to the Android client via compile-time `--dart-define-from-file=.env`.
  - The `service_role` key is never embedded in client code or `.env` files.
  - Row Level Security (RLS) is enabled on all PostgreSQL tables (`profiles`, `ledgers`, `ledger_members`, `accounts`, `categories`, `tags`, `transactions`, `transaction_tags`, `transaction_attachments`, `budgets`, `recurring_transactions`) and on the private `beetracker-backups` storage bucket.
  - Account deletion is executed server-side via the `delete-account` Edge Function after JWT verification.
- **Log Redaction**: `LoggerService.redactSecrets()` strips Bearer tokens, JWTs, and credential fields before persisting or exporting logs.
- **Storage Path Validation**: `SupabaseStorageService` rejects path traversal (`..`, `\`, null bytes) before constructing user-scoped storage paths.
