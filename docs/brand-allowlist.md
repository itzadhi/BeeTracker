# Wave Tracker Brand Allowlist

These legacy internal identifiers intentionally keep their original spelling so
existing installs, databases, deep links, cloud storage, and auto-updates do
not break. Do NOT rename them without an explicit migration plan and approval.

| Category | Identifier | Reason to KEEP |
|---|---|---|
| Android package / `applicationId` | `com.beetracker.app` (dev: `.dev.debug`) | Changing breaks in-place updates and creates a second app icon |
| Kotlin/Java namespace | `com.beetracker.app` | Coupled to AndroidManifest & MethodChannels |
| Deep link scheme | `beetracker://` | Registered in Supabase Auth redirect allowlist & installed devices |
| Storage bucket | `beetracker-backups` | Existing Supabase Storage objects live in this bucket |
| Local SQLite / SharedPrefs keys | `cloud_active_type`, `beecount_*` | Renaming would orphan existing local data/settings |
| Database tables & columns | `ledgers`, `accounts`, `categories`, `transactions`, `sync_tombstones` | Brand-neutral already; legacy fields preserved |
| API base URL & domain | `https://beetracker-api.vercel.app` | Installed APKs hardcode/default to this URL; add alias before switching |
| Environment variable names | `API_BASE_URL`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_STORAGE_BUCKET`, `GITHUB_REPO` | CI & Vercel secrets reference these exact names |
| Internal Dart package name | `package:beetracker/...`, `beecount_ui`, `beecount_business_ui` | Renaming breaks imports across all tests and packages |
| Legacy release asset fallback | `app-prod-release.apk` | Allows updater to serve already-published releases (`v1.0.1`–`v1.0.7`) alongside `WaveTracker-<version>.apk` |
| Signing keystore alias | `wavetracker` | Already Wave Tracker |
