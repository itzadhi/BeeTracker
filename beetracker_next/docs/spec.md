# BeeTracker Next — Phase 0 Specification

> **Status:** Read-only specification derived from the legacy `BeeTracker` app.  
> **Scope:** Android-first, INR-only (`₹`), English-only, local-first with Supabase Cloud + Vercel API (`https://beetracker-api.vercel.app`).

---

## 1. Feature Inventory

### 1.1 Auth, Onboarding & App Lock
- **Capabilities:**
  - Email + password login (`Log in to BeeTracker`) with inline validation, password visibility toggle, and **Forgot Password** reset email flow (`beetracker://auth-callback`).
  - Email onboarding signup (`Get your free account`): Email -> Name -> Password (live Weak/Medium/Strong meter + tips, non-blocking) -> Profile Icon (upload/crop, preset, or skip) -> Home.
  - Google Sign-In OAuth (`Continue with Google`), skipping name/avatar steps when provided by Google, linking to the same user ID when email matches.
  - Single auth state machine (`signed_out -> signing_in -> loading_profile -> syncing -> ready -> signing_out`) driving all navigation, with per-user local DB/cache isolation and session-ID cancellation of stale async responses.
  - Optional local App Lock (PIN / biometric via `local_auth`) on resume/launch.
  - Account deletion (`POST /api/auth/delete-account`) with confirmation + ordered sign-out.
- **Data needed:** Supabase `auth.users`, `profiles` (`id`, `display_name`, `avatar_url`, `default_currency`, `theme_mode`, `onboarding_completed`), local secure PIN/lock preference.
- **Edge cases:** Duplicate PKCE code exchange (`flow_state_not_found`), expired session refresh before sync, offline launch with cached session, switching accounts `A -> B -> A` without leaking local SQLite rows or pending offline queue items.

### 1.2 Home Dashboard
- **Capabilities:**
  - Top bar: 40dp user avatar (opens Settings/Profile), notification bell (reminders/alerts), menu button (opens navigation drawer/sheet to all inner pages). No bottom navigation bar.
  - Summary card: Total Balance (with ledger filter dropdown), today's expense, weekly expense, percentage badges.
  - Quick action row: `Expense`, `Income`, `Search` icon button.
  - Horizontal carousel: `+` (Quick Add / New Ledger), **Cloud Sync** live heartbeat card (pinging `/api/health`, sync state, manual sync trigger, locked to default BeeTracker Cloud), **Budgets** progress card.
  - Recent Transactions list with pull-to-refresh, empty/loading/error states.
- **Data needed:** Active `ledger`, `transactions`, `categories`, `accounts`, `budgets`, heartbeat state.
- **Edge cases:** 10,000+ transaction rows (must paginate/window), zero transactions empty state, offline sync error banner without blocking local reads.

### 1.3 Transactions, Search & Analytics
- **Capabilities:**
  - Create, edit, and delete `expense`, `income`, and `transfer` transactions.
  - Amount (INR), category (2-level hierarchy), source/target account, date/time, note (with recent note picker), tags (multi-select), attachments (receipt photo/file), `excludeFromStats`, `excludeFromBudget`.
  - Transaction detail view with receipt preview.
  - Full-text & filtered search (keyword, type, category, account, tag, date range, amount range).
  - Analytics / Reports: period breakdown (week/month/year/custom), income vs expense trend chart, category ranking, calendar month view, annual report.
- **Data needed:** `transactions`, `categories`, `accounts`, `tags`, `transaction_tags`, `transaction_attachments`.
- **Edge cases:** Deleting a category/account referenced by transactions (`ON DELETE SET NULL` or migration prompt), custom `monthStartDay` (1–28) period boundaries, large dataset aggregation performance.

### 1.4 Ledgers & Shared Ledgers
- **Capabilities:**
  - Create, rename, switch, and delete personal ledgers; configure `monthStartDay` (1–28).
  - Shared ledgers: invite members, join via invite, view member list and per-member stats, role-based access (`owner`, `editor`, `viewer`), display `createdByUserId` / `lastEditedByUserId`.
- **Data needed:** `ledgers`, `ledger_members`.
- **Edge cases:** Auto-selecting default ledger on account switch without manual tap, viewer read-only enforcement, owner-only ledger deletion.

### 1.5 Accounts & Net Worth
- **Capabilities:**
  - Manage accounts (`cash`, `bank`, `credit`, `ewallet`, `investment`, `other`), initial balance, sort order, `includeInNetWorth`, `hidden` flag (hidden from pickers while still counted in net worth).
  - Credit card fields: `creditLimit`, `billingDay`, `paymentDueDay`, `bankName`, `cardLastFour`, `note`.
  - Account detail transaction history and net worth trend page.
- **Data needed:** `accounts`, `transactions`.
- **Edge cases:** Transfer between two accounts updating both balances atomically; hidden accounts still included in net worth totals.

### 1.6 Categories, Tags, Budgets & Attachments
- **Capabilities:**
  - Categories: default seeded INR/English categories + custom expense/income categories, 2-level parent/child hierarchy, icon picker, sort order, category migration tool (move transactions from one category to another).
  - Tags: create, edit, color, delete, tag detail & transaction list.
  - Budgets: weekly/monthly/yearly overall or per-category budget limits with progress indicators.
  - Attachments: attach receipt images (camera/gallery, compressed WebP/JPEG), preview viewer, storage management & orphan file cleanup.
- **Data needed:** `categories`, `tags`, `transaction_tags`, `budgets`, `transaction_attachments`, Supabase Storage (`beetracker-backups`).

### 1.7 Recurring Bills & Reminders
- **Capabilities:**
  - Recurring transaction templates (`daily`, `weekly`, `monthly`, `yearly`, `interval`, `dayOfMonth`, `dayOfWeek`, `monthOfYear`, `startDate`, `endDate`, `enabled`), auto-generation of due transactions, and cloud recurring overview.
  - Local bookkeeping reminders and credit card payment reminders via `flutter_local_notifications` + timezone (`Asia/Kolkata` / device local).
- **Data needed:** `recurring_transactions`, local notification schedule state.
- **Edge cases:** App closed across multiple due dates (catch-up generation without duplicates), exact alarm permission denied on Android 13+.

### 1.8 Import, Export & Share Card
- **Capabilities:**
  - Import transactions from CSV / Excel / SQLite backup with column mapping preview and confirmation.
  - Export transactions / full data backup (CSV / JSON / ZIP).
  - Share Card: generate stylized summary image card of spending/report and save to gallery or share via Android share sheet.
- **Data needed:** `transactions`, `categories`, `accounts`, `tags`, `ledgers`.

### 1.9 Settings, Theme & Diagnostics
- **Capabilities:**
  - Profile card (avatar, display name, email), Log out, Delete account.
  - Appearance: `System`, `Light`, `Dark` (pure `#0B0B0B` dark surface system) tiles with instant apply, persistence, and `profiles.theme_mode` sync.
  - Font scale settings, Reminder settings, App Lock settings, Data & Storage management, Orphan cleanup, Log center (with secret redaction), Privacy Policy.

---

## 2. Data Model & Backend Contract

### 2.1 Existing Supabase PostgreSQL Schema (Compatible Contract)
All existing tables and RLS policies remain the source of truth:
- `public.profiles` (`id` UUID PK, `display_name` TEXT, `avatar_url` TEXT, `default_currency` TEXT `'INR'`, `theme_mode` TEXT `'system'|'light'|'dark'`, `onboarding_completed` BOOLEAN, `created_at`, `updated_at`) — RLS: own user only (`auth.uid() = id`).
- `public.ledgers` (`id` UUID PK, `owner_id` UUID, `name` TEXT, `currency` TEXT, `icon` TEXT, `is_shared` BOOLEAN, `is_deleted` BOOLEAN, `sync_id` TEXT, `created_at`, `updated_at`) — RLS: `is_ledger_member(id)` read, `owner_id = auth.uid()` write.
- `public.ledger_members` (`id` UUID PK, `ledger_id` UUID, `user_id` UUID, `role` `'owner'|'editor'|'viewer'`, `created_at`, `updated_at`).
- `public.accounts` (`id` UUID PK, `user_id` UUID, `ledger_id` UUID, `name` TEXT, `type` `'cash'|'bank'|'credit'|'ewallet'|'investment'|'other'`, `balance` NUMERIC(18,4), `currency` TEXT, `include_in_net_worth` BOOLEAN, `sort_order` INT, `is_deleted` BOOLEAN, `sync_id` TEXT, `created_at`, `updated_at`).
- `public.categories` (`id` UUID PK, `user_id` UUID, `ledger_id` UUID, `name` TEXT, `kind` `'expense'|'income'|'transfer'`, `icon` TEXT, `color` TEXT, `sort_order` INT, `is_deleted` BOOLEAN, `sync_id` TEXT, `created_at`, `updated_at`).
- `public.tags` (`id` UUID PK, `user_id` UUID, `ledger_id` UUID, `name` TEXT, `color` TEXT, `is_deleted` BOOLEAN, `created_at`, `updated_at`).
- `public.transactions` (`id` UUID PK, `user_id` UUID, `ledger_id` UUID, `account_id` UUID, `target_account_id` UUID, `category_id` UUID, `type` `'expense'|'income'|'transfer'`, `amount` NUMERIC(18,4), `currency` TEXT, `note` TEXT, `occurred_at` TIMESTAMPTZ, `is_deleted` BOOLEAN, `sync_id` TEXT, `created_at`, `updated_at`).
- `public.transaction_tags` (`transaction_id` UUID, `tag_id` UUID, `created_at`, PK `(transaction_id, tag_id)`).
- `public.transaction_attachments` (`id` UUID PK, `user_id` UUID, `transaction_id` UUID, `storage_path` TEXT, `mime_type` TEXT, `byte_size` BIGINT, `created_at`, `updated_at`).
- `public.budgets` (`id` UUID PK, `user_id` UUID, `ledger_id` UUID, `category_id` UUID, `period` `'weekly'|'monthly'|'yearly'`, `amount` NUMERIC(18,4), `is_deleted` BOOLEAN, `created_at`, `updated_at`).
- `public.recurring_transactions` (`id` UUID PK, `user_id` UUID, `ledger_id` UUID, `account_id` UUID, `category_id` UUID, `type` `'expense'|'income'|'transfer'`, `amount` NUMERIC(18,4), `note` TEXT, `rrule` TEXT, `next_run_at` TIMESTAMPTZ, `enabled` BOOLEAN, `is_deleted` BOOLEAN, `created_at`, `updated_at`).
- **Storage:** Private bucket `beetracker-backups`, path prefix `users/{userId}/...` protected by `beetracker_storage_*_own` RLS policies.

### 2.2 Vercel API Endpoints (`https://beetracker-api.vercel.app`)
- `GET /` & `GET /status` (`?format=json`): Public system status page & health JSON.
- `GET /health` & `GET /api/health`: Fast Edge liveness JSON (`{ status, uptime, version, time }`).
- `GET /api/config`: Public client config (`supabaseUrl`, `supabaseAnonKey`, `storageBucket`, `defaultCurrency: 'INR'`, `apiVersion`).
- `GET /api/sync/status`: Authenticated (`Bearer <jwt>`) ledger & transaction counts.
- `POST|DELETE /api/auth/delete-account`: Authenticated (`Bearer <jwt>`) storage cleanup + `admin.deleteUser`.
- `GET /api/auth/callback`: Deep-link redirect page to `beetracker://auth-callback`.
- `GET /api/cron/keepalive`: Daily Supabase keepalive ping.

### 2.3 Proposed Non-Destructive Schema Additions (Waiting Approval)
Currently, `accounts` in Supabase lacks `credit_limit`, `billing_day`, `payment_due_day`, `hidden` (they only exist in local Drift), and `tags`/`budgets`/`recurring_transactions` lack `sync_id` unique indexes for idempotent multi-device sync, while `ledgers` lacks `month_start_day`.
- **Proposal (additive only, nullable/defaulted, non-destructive):**
  1. `ALTER TABLE public.ledgers ADD COLUMN IF NOT EXISTS month_start_day INTEGER NOT NULL DEFAULT 1 CHECK (month_start_day BETWEEN 1 AND 28);`
  2. `ALTER TABLE public.accounts ADD COLUMN IF NOT EXISTS hidden BOOLEAN NOT NULL DEFAULT FALSE, ADD COLUMN IF NOT EXISTS credit_limit NUMERIC(18,4), ADD COLUMN IF NOT EXISTS billing_day INTEGER, ADD COLUMN IF NOT EXISTS payment_due_day INTEGER;`
  3. `ALTER TABLE public.transactions ADD COLUMN IF NOT EXISTS exclude_from_stats BOOLEAN NOT NULL DEFAULT FALSE, ADD COLUMN IF NOT EXISTS exclude_from_budget BOOLEAN NOT NULL DEFAULT FALSE;`
  4. `ALTER TABLE public.tags / budgets / recurring_transactions ADD COLUMN IF NOT EXISTS sync_id TEXT;` + unique `(user_id, sync_id)` indexes.
  *(If you prefer zero backend migrations right now, `beetracker_next` can keep those extra flags local-only while syncing core columns cleanly.)*

---

## 3. Proposed DROP List (Waiting Approval)
To keep `beetracker_next` small, fast, English-only, and Android-only, the following legacy components will **not** be ported:
1. **Local wrapper & abandoned/unused `packages/`:** `flutter_ai_kit`, `flutter_ai_kit_openai`, `flutter_ai_kit_zhipu`, `agentcore`, `flutter_agent_ui`, `flutter_cloud_sync_webdav`, `flutter_cloud_sync_s3`, `beecount_ui`, `beecount_business_ui`, `flutter_cloud_sync*` (replaced by clean repository/sync services inside `beetracker_next/lib/features/sync/`).
2. **AI & Smart/Voice/Photo Billing:** All AI chat, Smart Billing, Voice Billing, Photo/Screenshot auto-billing, `record` audio plugin, `ios_auto_billing_page.dart`, and `AppIntents` method/event channels.
3. **Removed/Social/Skins/Donation Features:** Header skins & community skins (`assets/header_skins/`, `assets/community_skins/`), Dev V4 gallery & startup preview (`assets/v4_gallery/`, `home_startup_preview_provider.dart`), GitHub community/star/mirror update checker (`github_community_provider.dart`, `github_star_provider.dart`, `github_mirror_service.dart`), `poll_webview_page.dart` (`webview_flutter`), Donation/Tipping IAP, About & Help Center pages.
4. **Legacy Bottom Tab Bar:** Replaced by Home header menu & back navigation as already designed.
5. **Non-INR Multi-Currency & Exchange Rate Tables:** `ExchangeRates`, `ExchangeRateOverrides`, `country_flags` — app is INR-only (`₹`).
6. **Chinese Locale & CJK Assets:** All `zh` `.arb`/strings, NotoSansSC references, and Chinese comments/identifiers.
7. **Other Unused/Heavy Packages:** `jovial_svg`, `flutter_markdown_plus`, `yaml`, `reorderable_grid_view`, `visibility_detector`, `flutter_list_view` (use native Flutter `ListView.builder` with `itemExtent`/`SliverFixedExtentList`).
