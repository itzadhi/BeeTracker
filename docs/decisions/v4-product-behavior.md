# V4 Confirmed Behaviors and Compatibility Boundaries

This file stores decisions that continuously affect products and data. Successive implementation statuses, todos, and QA runs remain in local `.docs/development/v4-migration-questions.md`, and this table does not replace a full-page QA report.

| Original Issue | Confirmed Behavior |
| --- | --- |
| Q01 | Clicking a transaction row directly edits it, with a separate details entry; category icons still enter category details |
| Q04 | New transfers only allow same-currency accounts; history cross-currency account pairs retain snapshots on edit, and duplication as new records follows new addition rules |
| Q05 | More categories only display the current income/expense type, retaining search, sub-category icons, custom images, and selection drafts |
| Q06 | Allow selecting the same foreign currency account pair in other base-currency ledgers, e.g., RMB ledger USD→USD; exchange rate deficits block submission |
| Q07 | Retain category priority defaults and existing title preferences. When notes have a value, do not repeat an extra line of category name; standard defaults to two lines, complex to at most three |
| Q08 | This round does not add batch undo after success; retain pre-operation confirmation and failed transaction rollback |
| Q09 | Transfer account pairs and amounts are entered on the same screen, reusing amount, meta info, keyboard, and saving flows |
| Q10 | Category details default to all-time; period passed via entry and parent-child range inheritance are maintained. When all-time is selected, duplicate time filters are no longer displayed |
| Q11/Q23 | Category/tag cross-ledger aggregation is unified to the current ledger currency: first retain each source ledger's historical native amount, then project by exchange rate at query time; do not write back to bills, and clearly prompt for rate deficits |
| Q15 | Skin selection page thumbnails continuously play; full-page skin backgrounds follow original global animation settings |
| Q16 | Attachment archiving only supports TAR.GZ, removing unavailable raw TAR entries; overwrite/skip semantics are maintained |
| Q18 | Existing budgets keep their original categories, only editing amount, historical start date, and enabled status; no new budget migration or merging |
| Q19 | Shares without year/month retain original user profiles and application templates, without adding a total ledger overview template |
| Q20 | Current month/year averages are calculated based on elapsed days/months up to today; ended periods use full periods. Amounts are displayed only and not written back to transactions |
| Q22 | AI chat retains text input, original tool authorization, always-allow, stop, and post-success edit/undo; no new voice or unified pre-save preview |

## Continuously Valid UI Conventions

- Form notes are edited in place; attachments are in the top right; meta info and numeric keyboards retain spacing. Long-screen categories use remaining space, while short-screen ones can collapse notes and compress amounts.
- Sub-categories default to a 4-cell grid, with long names adapting to take 2 cells, maintaining order.
- Transaction row exclusion flags use "Exclude from Income/Expense / Exclude from Budget" text, and ledger names use tags. Full notes, tags, and amounts remain accessible from the field layer.
- Top tabs are compact with no overflow ripple effects; bottom navigation maintains original skin support. Account icons use original colors, and avatars are circular.
- Skins adopt the top extension of approved B, retaining original gradients and dynamic rendering; skin contents do not push the page down. The first-anniversary inscription can be moved to the top empty space.
- Category sorting provides a clear handle, avoiding making regular long-press the sole entry point. Short flows that were originally dialogs retain their dialogs.

## Retained Technical Boundaries

These are independent follow-up items that are not automatically solved by page repainting, nor can they be claimed as passed in reports.

| Original Issue | Boundary |
| --- | --- |
| Q02 | PIN, biometrics, and failure policies follow original implementations; specific device capabilities are verified separately |
| Q03 | Models, vision/voice, and different Cloud channels are accepted separately based on actual requests; credentials do not enter the repository |
| Q12 | BeeCount Cloud/SyncEngine remote-only ledger deletion still lacks legacy menu adaptation bridges, and local deletion cannot replace cloud cascading deletion |
| Q13 | Shared negative synthetic tag directory writes still require permissions and remote write bridges; local zero-row operations cannot represent remote success |
| Q14 | Platform notes on the original reminder page are retained and need to be checked separately against actual system behavior later |
| Q17 | Shared category batch migration still lacks dedicated resource scope adaptation; retain local migration and negative identity non-migratable feedback |
| Q21 | Existing original currency/historical conversion snapshots cannot be arbitrarily restored or rewritten based on current rates; user manual calculations are recorded based on actual authorization |
| Q24 | App Drift time is currently stored as Unix seconds; millisecond cross-platform persistence ranges require a separate decision tied to historical migration |
| Q25 | Initial fullPush ledger creation must pass the original monthStartDay, preventing the default 1 from overwriting legitimate original accounting periods |
| Q26 | Initial join/recovery only hydrates the new target ledger, protecting other synchronized data and unpushed changes; regular incremental cursor rules are maintained |
| Q27 | Existing annual trend full-month aggregation and summary cutoff dates may differ; this round retains the original query; moving averages clarify the numerator and elapsed month denominator |
| Q28 | Old initial recovery resource arrival order/cursor advancement has association loss risks; protocol-level out-of-order and historical broken database repairs require special handling, and database re-seeding cannot be used as a substitute solution |
