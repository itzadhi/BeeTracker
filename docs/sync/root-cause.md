# Cloud Sync Root-Cause Analysis (Evidence)

Branch: `feat/local-first-sync-and-local-release`
Supabase project: `phwszqgtxzexwxnpaivm` (`ap-south-1`, direct PostgREST with RLS)

## Baseline Counts (Read-Only Query)
| Table | Total | Soft-deleted | Missing `sync_id` |
|---|---:|---:|---:|
| `ledgers` | 1 | 0 | 0 |
| `accounts` | 1 | 0 | 0 |
| `categories` | 72 | 0 | 0 |
| `transactions` | 340 | 0 | 0 |

User screenshot showed `Local records: 360`, `Cloud records: 340` — 20 local rows could not push.

## Verified Root Causes
1. **RLS `42501` on `public.ledgers` upsert (CRITICAL):**
   - Policy `ledgers_insert_owner` and `ledgers_update_owner` enforce `auth.uid() = owner_id`.
   - Old `SupabaseDataSyncService._pushMissingLocalRecords()` passed a stale `user.id` captured **before** `refreshSession()`, did not skip ledgers owned by another account, and had no retry on `42501` / `PGRST301`.
   - Fixed in `v1.0.9` (`2897a8e`) by passing post-refresh `expectedUserId`, skipping foreign-owned ledgers, and retrying once after `refreshSession()`.
2. **Deleted records resurrected immediately on sync (CRITICAL):**
   - `changeTracker` was `null` for `CloudBackendType.supabase`, so local deletes never wrote a tombstone.
   - `PostProcessor.sync()` pulled active rows from Supabase and re-inserted deleted records.
   - Fixed in `v1.0.7` (`a519ef4`) with Drift `sync_tombstones` table (schema v39) flushed as `is_deleted: true` before pull.
3. **No batch bisect or permanent-vs-retryable quarantine:**
   - One failing row in a 200-row upsert batch aborted the entire batch with no isolation, and permanent 4xx/RLS errors were surfaced raw (`PostgrestException(...)`).
4. **No server-assigned monotonic sequence cursor:**
   - Pulling all rows ordered by `occurred_at` downloads full soft-deleted payloads and cannot do fast incremental delta sync (`seq > cursor`).
5. **Vercel kept out of sync hot path (Architecture decision):**
   - Direct app → Supabase PostgREST/RPC avoids Vercel body size limits (413), cold starts, and timeouts. Vercel remains for `/v1/app/version`, `/v1/app/download`, `/status`, and `/docs`.
