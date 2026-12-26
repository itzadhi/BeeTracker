# Wave Tracker Local-First Sync v2 Design

1. **Local-first outbox:** every mutation writes to the local Drift table and a per-user/per-device outbox in one SQLite transaction; the UI never blocks on the network.
2. **Stable IDs & idempotency:** records use client-generated UUIDs (`sync_id`); every operation has a unique `op_id`. Re-sending the same batch produces the exact same state.
3. **Server ordering authority:** Postgres assigns a monotonically increasing per-user `seq` inside the transaction via `public.sync_changes` (never trusting device clocks).
4. **Cursor pull:** `sync_pull(p_cursor bigint, p_limit int, p_window_start timestamptz)` returns rows with `seq > p_cursor` in strict `seq` order.
5. **Tombstone deletes:** deletes emit a minimal marker (`entity_type`, `entity_sync_id`, `deleted_at`, `seq`) — never full payloads. Tombstones for unknown local rows are ignored cleanly.
6. **Conflicts:** per-record last-writer-wins by server `seq`; delete wins over stale edits.
7. **Failure isolation:** `SyncErrorClassifier` separates retryable (`network`, `timeout`, `429`, `5xx`) from permanent (`42501`, `23505`, `22P02`, validation). Failing batches bisect recursively down to the single poison operation, which is quarantined without blocking valid rows.
8. **Near-real-time wake-up:** Supabase Realtime on `public.sync_changes` (owner RLS) triggers a debounced incremental pull; correctness never depends on Realtime alone.
9. **Direct Supabase path:** Vercel is excluded from the sync hot path.
10. **Modes preserved:** `Everything`, `Recent only`, and `Upload only` remain per-user/per-device; deleted records are never forced to download in any mode.
