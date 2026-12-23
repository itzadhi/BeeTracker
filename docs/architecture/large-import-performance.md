# Large Ledger Import and First-Screen Performance

Pressure scenarios use 15,000 synthetic records, covering income/expense, same-currency transfers, multi-currency, subcategories, different tag counts, no accounts, zero values, large amounts, long notes, Unicode, cross-year/month, and leap days. Account types, colored tags, and custom category images must be completed via the original App workflow; fields unsupported by CSV cannot be claimed as covered using fictitious columns.

Imports must go through original file selection, field mapping, category/account currency preview, and confirmation, and cannot be replaced by direct SQL or Repository loops. The generator is `tool/v4/generate_large_import_fixture.py`, outputs are placed in the ignored directory, preserving JSONL oracle and SHA256. Do not repeatedly import the same file to expand the ledger to 30,000 records.

| Metric | Basis |
| --- | --- |
| Parsing | From system file selection completion to mapping preview availability, excluding user file searching and confirmation waiting |
| Ingestion | From final confirmation to successful completion; 15,000 records target within 30 seconds, 0 failures, 0 skipped |
| Home First Frame | Enter after the first batch of 20 transactions and their accounts, tags, attachments, original/converted currencies, and date summaries are ready; background silently loads the full set |
| First-Screen Stability | Continuous 2 seconds after the full first frame, with no field padding, row height jumping, or full-screen loading when data is unchanged |
| Cold Start & Ledger Switching | Recorded separately; compared with official 3.9.0 on the same device, same data, and same AOT mode, ledger switching has no separate fixed 2-second threshold |

Metadata reading deduplicates by ID, 400 per batch, with at most 3 batches in flight; atomic publication of the complete snapshot occurs after all relations finish. Request generation rejects expired results; refreshing the same ledger maintains the previous complete snapshot. The initial 20-item cache must not impersonate the complete summary with partial daily totals; updates occur after the real set and full relations are silently ready. Date grouping and flat indexes are cached by the published collection; theme or privacy rebuilds do not re-sort 15,000 records.

Each result must include source code, APK hash, device and mode, data scale, timing start/end and error, stable window, full table/original attachment protection, and unexecuted items. Debug timings cannot be extrapolated to Release; `am start -W` or process survival does not indicate first-screen availability.

Native operations only reuse isolated Apps with verified ownership. Privately back up databases, preferences, attachments, and custom images before installation; verify package name, Provider, signature, UID, and firstInstall. Pure local pressure tests are isolated via the original offline mode entry; switching back to cloud may upload global resources and whole ledgers, requiring compliance with the current authorization scope. Raw timings, failures, and upgrade evidence are saved in `.docs`; subsequent successes cannot overwrite failure records.
