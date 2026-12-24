# Changelog

## 1.0.0
- Initial clean-room Android-first rebuild of BeeTracker in `beetracker_next/`.
- Per-user SHA-256 SQLite database isolation with monotonic `sessionEpoch` guards.
- Integer minor-unit (`paise`) `Money` & `InrFormat` formatter preventing `-₹0`.
- Email + Supabase Google OAuth authentication with 5-step onboarding and draft persistence.
- Home dashboard with live Cloud Sync heartbeat, Bill details + receipt PNG share, Annual Report share poster, Calculator Transaction Editor, Accounts & Net Worth, Categories management & migration, Tags management, Calendar view, Budgets, Recurring Bills, CSV Import/Export, Data Management, App Lock, Reminders, Diagnostics Logs, and Privacy Policy.
- Non-destructive legacy Drift SQLite migrator with backup, 500-row batching, and exact paise verification.
- Strict English-only enforcement script (`scripts/check_english.py`) and GitHub Actions CI.
