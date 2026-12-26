# Wave Tracker Sync Architecture & Modes

## Sync History Modes (Per User, Per Device)
1. **Everything (default for existing users):** downloads all records and syncs both ways.
2. **Recent only:** downloads records from a chosen cutoff date (`Last 3 mo`, `Last 6 mo`, `Last 12 mo`, or custom date). Older records stay in the cloud; account balances remain exact to the paisa via `AccountBalanceSnapshot`.
3. **Upload only:** does not download historical records; uploads local records and syncs new changes both ways from that point forward.

Structural data (profile, accounts, categories, tags, budgets, goals, recurring rules, reminders, settings) always syncs in every mode.

## Deletion & Conflict Rules
- **Tombstones (`sync_tombstones`):** deleting a record writes a persistent tombstone locally. On sync, tombstones flush to Supabase (`is_deleted = true`) **before** pulling remote rows, so deleted records are never resurrected.
- **Conflicts:** server-side tombstone wins for deletes; edits follow last-write-wins using stable `sync_id` keys (idempotent upserts, zero duplicates).
- **Wording:** shrinking the local window only performs **"Remove from this device"**, never **"Delete everywhere"**.
- **Isolation:** `AccountIsolationService` wipes `sync_tombstones`, local tables, and `SyncModePreferences` on logout/account switch.

## Balance Snapshot Guarantee
`SyncSnapshotMath.evaluateMode()` computes every account's balance as:
`openingMinor(as_of = cutoffUtc) + sum(signed in-window rows)`
Verified by property tests in `test/sync_mode_snapshot_test.dart` to match `Everything` mode exactly to the paisa across all modes and cutoffs.

## API Contract (Incremental / Future Server Rollout)
- Existing sync uses Supabase PostgREST with JWT + RLS directly (`SupabaseDataSyncService`).
- Compatible versioned endpoints planned for large-history estimates & snapshots:
  - `GET /v1/sync/summary` — counts & sizes per month/account
  - `GET /v1/sync/changes?cursor=&from=&to=` — paginated delta sync inside window
  - `GET /v1/accounts/balances?as_of=` — versioned per-account snapshots + monthly aggregates
  - `POST /v1/sync/push` — batched idempotent upload
