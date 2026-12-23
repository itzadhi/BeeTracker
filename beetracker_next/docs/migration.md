# BeeTracker Data Migration Plan (Old App -> `beetracker_next`, Old API -> `/v1`)

## 1. Compatibility & Safety Guarantees
- **Non-destructive:** Legacy SQLite files (`bee_count.db` / `beecount.db`) are never deleted or modified in-place. A timestamped `.bak` copy is created first before any migration reads.
- **Idempotent & Resumable:** Every migrated entity carries a deterministic UUID (`sync_id` if present in legacy DB, otherwise UUID v5 derived from `(<userId>:<tableName>:<legacyId>)`) so interrupted migrations resume without duplicating rows.
- **Money Precision:** Legacy `REAL` (`double`) rupee values are converted to exact integer minor units (`paise = (rupees * 100).round()`) during migration and verified by exact paise sums.
- **API Compatibility:** Legacy `/api/*` endpoints remain operational alongside `/v1/*` with `Deprecation: true` and `Link: </v1/...>; rel="successor-version"`.

## 2. Table & Column Mapping

| Legacy Drift Table | New SQLite / Supabase Table | Key Column Mapping & Type Changes |
|---|---|---|
| `ledgers` | `ledgers` | `id` (int) -> `id` (UUID via `sync_id` or UUIDv5), `name` -> `name`, `currency` -> `'INR'`, `is_shared` (bool) -> `is_shared`, `month_start_day` (int, default `1`), `created_at` -> `created_at` |
| `accounts` | `accounts` | `id` -> UUID, `ledger_id` -> mapped ledger UUID, `name`, `type`, `initial_balance` (`REAL`) -> `balance` (`paise` check), `include_in_net_worth` (default `true`), `hidden` (default `false`), `sort_order` |
| `categories` | `categories` | `id` -> UUID, `name`, `kind` (`expense`\|`income`\|`transfer`), `icon`, `sort_order` |
| `tags` | `tags` | `id` -> UUID, `name`, `color` |
| `transactions` | `transactions` | `id` -> UUID, `ledger_id` -> mapped ledger UUID, `account_id`, `to_account_id` -> `target_account_id`, `category_id`, `type`, `amount` (`REAL`) -> verified in integer `paise`, `currency` -> `'INR'`, `note`, `happened_at` -> `occurred_at` (UTC ISO8601), `exclude_from_stats`, `exclude_from_budget` |
| `budgets` | `budgets` | `id` -> UUID, `ledger_id`, `category_id`, `period` (`weekly`\|`monthly`\|`yearly`), `amount` |
| `recurring_transactions` | `recurring_transactions` | `id` -> UUID, `ledger_id`, `account_id`, `category_id`, `type`, `amount`, `note`, `frequency`/`interval` -> `rrule`, `next_run_at`, `enabled` |

## 3. Post-Migration Verification Contract
Before marking migration complete, `LegacyMigrationService` verifies:
1. Row counts per table (`ledgers`, `accounts`, `categories`, `tags`, `transactions`, `budgets`, `recurring_transactions`) match source counts (excluding rows explicitly logged as corrupted).
2. Total income (in integer paise) matches before and after.
3. Total expense (in integer paise) matches before and after.
4. On any mismatch, migration halts, rolls back the new target DB transaction/file, and leaves legacy data intact.
