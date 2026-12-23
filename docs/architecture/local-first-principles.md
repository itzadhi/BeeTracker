# BeeCount Local-First Engineering Baseline Principles

BeeCount's core premise is **Local-First**: The App always treats local SQLite (Drift) and local persistent state as the primary source of truth, with **UI reading and writing locally**; changes in remote cloud state are asynchronously delivered to the local database via the sync engine (`SyncEngine` / WebSocket / background silent refresh), which then drives interface updates reactively.

Any new feature, page modification, cloud capability integration, and Code Review must strictly adhere to the following baseline principles.

---

## 1. Data Reading: Always Local-First (Cache-First / Local-First)

- **Prohibit Network-First Blocking the First Screen**: When entering business pages (bills, recurring transactions, categories, accounts, budgets, tags, calendar, statistics, exchange rates, shared ledgers, etc.), it is **strictly prohibited** to initiate network requests first and block display with a full-screen `CircularProgressIndicator`.
- **Degradation Specification for Server-Dominated Resources (SWR / Stale-While-Revalidate)**: For cloud objects executed primarily by the server (such as BeeCount Cloud recurring rules), local persistent caches or sync mirrors must be read and rendered immediately, followed by a silent background fetch of the latest snapshot with seamless updates; lightweight placeholders are permitted **only on the absolute first time when no local cache has ever been generated**, and once cached, poor network or offline conditions must continue to present the local cache rather than a full-screen error.
- **Sync Engine Preheats Cache on the Fly**: Remote changes are written to the local database (tables or persistent cache) in the background by `SyncEngine` during sync/real-time event chains, ensuring local data is already warm before users click into feature pages.
- **Local Persistence of Capability Detection**: Server versions and capability flags (such as `recurring_rules_v1`, `transaction_move_v1`) uniformly reuse `/version` results and persist them to local `SharedPreferences`, prohibiting synchronous blocking HTTP probes during splash screens, page route entries, or within SQLite transaction locks.

## 2. Data Writing: Write Local First, Async Sync

- **Write Operations Take Effect Locally Instantly**: Routine business writes (recording, editing, deleting, category/account/tag/budget/preference changes) must be written locally first and refresh the UI instantly; sync work is pushed asynchronously via a persistent outbox (`local_changes`) or non-blocking background tasks (`unawaited`), preventing users from waiting for remote HTTP completion.
- **Prohibit Network Calls in Local Write Paths**: Auxiliary steps such as author tagging (`TxAuthorService`) and statistics refreshing are restricted to reading local sync/cache state (e.g., `currentUserId`), and triggering token refresh or silent login requests within the local save chain is strictly forbidden.
- **Prohibit Holding SQLite Write Locks for Network I/O**: Inside `db.transaction(() async { ... })`, only pure local database operations are permitted; any network judgment or remote call must be completely moved outside of database transactions.

## 3. Authentication and Network Robustness Red Lines

- **Separating "Reading Local Login State" and "Network Renewal"**:
  - UI initialization, page routing, and local write paths must uniformly use synchronous local state (`BeeCountCloudAuthService.cachedCurrentUser` / `currentUserId`) without triggering network requests.
  - Cold start `initialize()` emits local state immediately after restoring local persistent sessions, and silent token refresh via `unawaited` occurs in the background only if expired.
- **Disconnection / Poor Network Must Never Erase Local Login State**: `refreshSession` clears local sessions only when the server explicitly returns an authentication rejection (`401 / 403`); encountering temporary errors like `SocketException`, `TimeoutException`, `ClientException`, or `5xx` must fully preserve the local session.
- **All HTTP Requests Must Have Explicit Timeouts**: Underlying network clients are prohibited from hanging without timeouts (default uniform protection timeout upper limits, and UI paths are prohibited from serially waiting on multi-source long timeout chains).

## 4. Riverpod and UI Zero-Flash Screen Specifications

- **Prohibit Abuse of `.autoDispose` on High-Frequency Local Core Data, Avoid Permanent Streams on Heavy Transaction Statistics Streams**: High-frequency core local entity providers (ledgers, recurring rules, calendar, transaction category grid, attachment directory, etc.) must retain memory state (without `.autoDispose` or explicit `keepAlive`) and bind to corresponding data source invalidation dependencies; heavy management page streams listening to full `transactions` aggregation (such as `categoriesWithCountProvider`) retain `.autoDispose`, implementing zero-spinner secondary entry and zero background SQL on exit at the page layer via `repo`-weak-reference snapshots.
- **Same-Scope Refresh Retains Old Data (`skipLoadingOnReload: true`), Cross-Scope Switching Strictly Prohibits Mixing**:
  - `skipLoadingOnReload: true` is enabled only when responding to refresh ticks (`syncGenerationProvider`, `statsRefreshProvider`, `sharedResourceRefreshProvider`, `budgetRefreshProvider`, `rateRefreshTickProvider`, etc.) within the same data scope (same ledger, same base currency, same account); mixing old base currency exchange rates or old ledger tags into new scopes or allowing write submissions during the loading window is prohibited.
  - **High-Risk Red Line**: Form-level pages (especially recording/transfer/recurring rule editors) are strictly prohibited from unmounting subtrees due to background sync or capability detection refreshes, which would cause user drafts to be lost.
- **Prohibit Repeatedly Creating `Future` inside `build()`**: One-time results such as custom icon path resolution and local directory retrieval must be synchronized with memory caching; popups/sub-views with existing memory data (such as ledger selectors with passed `candidates`, subcategory popups with passed `categoriesWithCount`) must render synchronously, prohibiting meaningless `Future.value` + `FutureBuilder` wrappers.
- **Local Auxiliary Network Areas Do Not Preempt Main Lists**: Ledger page remote recovery areas, sync status bars, etc., render on demand only when clear results or errors exist, prohibiting large-area spinners that cause UI jumps after every local write.

## 5. SQLite Indexing and Local Query Red Lines

- **High-Frequency Filtering and JOIN Columns Must Have Non-Unique Indexes Built**: When adding new tables or frequent foreign-key/condition queries, idempotently complete indexes in `BeeDatabase._ensureQueryIndexes()` and add `EXPLAIN QUERY PLAN` regression tests (see [database-query-indexes.md](database-query-indexes.md)).
- **Prohibit N+1 Loops and Full-Table Memory Aggregation**:
  - Prohibit querying category/account/transaction/budget statistics one by one inside `for` loops;
  - Counts and summaries should prioritize SQL `COUNT` / `SUM` / `GROUP BY` or single-query `Map` construction for O(N) aggregation.

## 6. Pre-Change / PR Self-Inspection Checklist

1. Can new or modified pages open instantly and show complete local content under **complete airplane mode (offline)**?
2. When leaving and re-entering pages, switching tabs / filtering cycles, does a full-page `CircularProgressIndicator` flash?
3. When background sync pushes a remote change (`syncGenerationProvider++`), does the currently stayed page remain stable and are editing form drafts intact?
4. Are all new or modified HTTP calls configured with timeouts? Will offline failures mistakenly clear local states or block local writes?
5. Do all new SQLite queries hit indexes without N+1 query loops?
