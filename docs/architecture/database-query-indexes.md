# V4 Large Data List: Completing Database Opening Performance Indexes

## Scope and Compatibility

Historical performance indexes only existed in older version `onUpgrade` branches. Newly created databases using `createAll` do not execute these branches, potentially missing indexes for transactions, tag relations, and attachments. Indexes are idempotently completed upon database opening, applicable to new, upgraded, and existing databases.

## Fixes

`BeeDatabase.beforeOpen` idempotently creates the following non-unique indexes, covering new, upgraded, and existing v33 database openings. It does not modify schema version, row data, uniqueness constraints, foreign exchange, or statistics rules.

| Table | Index Columns | Source |
| --- | --- | --- |
| transaction_tags | transaction_id, tag_id, one each | Restore two historical migrations |
| transaction_attachments | transaction_id, file_name, one each | Restore historical migration + attachment deduplication / duplicate cleanup check |
| transactions | sync_id | Restore historical migration |
| accounts, categories, tags, ledgers | sync_id for each table | Restore four historical migrations |
| budgets | sync_id, ledger_id, category_id, (ledger_id, type) | Restore four historical migrations |
| transactions | (ledger_id, happened_at DESC) | Home screen filtering and sorting |
| transactions | category_id, account_id, to_account_id, recurring_id, category_sync_id_override | Eliminate full-table scans for category management, account balance, recurring, and shared ledgers |
| categories | parent_id | Subcategory queries and hierarchical aggregation |
| local_changes | (pushed_at, ledger_id) | Unpushed change queries and sync status statistics |
| messages | (conversation_id, created_at) | Ordered reading of AI conversation messages by time |
| conversations | ledger_id | Query recent AI conversations by ledger |
| recurring_transactions | ledger_id | Recurring rules page and sync queries by ledger |
| transaction_tag_overrides | tag_sync_id | Reverse lookup transactions by shared ledger tag |

A total of 25 new schema object whitelist items are added, indexes only. Existing indexes with the same name are preserved via `IF NOT EXISTS`; no new pagination is added, nor are daily summaries or full record ranges reduced to avoid loading.

## Regression Requirements

Verify real database openings for new v33, existing v33 missing indexes, and v32→v33; check preservation of all original row values, relations, and continuous re-opens. Query plans should hit indexes, and the home screen requires no extra sorting tree. Indexes only change query plans, without altering schema version, financial caliber, row data, or sync identity.

Single-machine timings, database snapshots, and per-round QA evidence are saved locally in `.docs` and are not included in production source code.
