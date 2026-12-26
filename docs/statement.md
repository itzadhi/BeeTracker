# Statement of Accounts PDF

## Engine & Font Decisions
- **PDF Engine:** `pdf` (`3.12.0`) + `printing` (`5.14.3`) — pure on-device generation, searchable vector text, zero server upload of financial data, built-in preview/print/share sheet.
- **Fonts:** Static OFL-1.1 `NotoSans-Regular.ttf` (569 KB) and `NotoSans-Bold.ttf` (575 KB) bundled in `assets/fonts/`. Both support Latin text and the Indian Rupee symbol (`₹`, `U+20B9`).
- **Non-Latin scripts (Tamil, Hindi, etc.):** `StatementBuilder.sanitizeForPdfFont()` detects characters outside the embedded font's Latin + `₹` coverage and marks them explicitly (`[non-Latin text omitted]`) so empty tofu boxes (`□`) never appear. Optional bundled Tamil/Devanagari fallback fonts can be added if requested (adds ~100–300 KB per script).

## Math & Verification Guarantees
- All amounts are computed as **integer minor units (paise)** in `lib/services/statement/statement_builder.dart`.
- **Period boundaries:** IST (`UTC+05:30`), start of day inclusive through end of day inclusive; financial year runs 1 April – 31 March.
- **Deterministic sorting:** `occurredAtUtc` → `createdAtUtc` → `id`.
- **Pre-render self-check:** `StatementBuilder.verifyOrThrow()` asserts row Money In = summary Money In, row Money Out = summary Money Out, closing = opening + in − out, and row count matches the period query. Any mismatch throws `StatementVerificationException` and refuses to render.
- **Checksum Statement ID:** first 12 hex characters (uppercase) of SHA-256 over user ID, period, accounts, row count, and summary totals.
- **File hygiene:** written to `temp/statements/<userId>/BeeTracker_Statement_<account>_<start>_to_<end>.pdf` (ASCII-only), purged after 24 hours, and wipeable on logout (`StatementFileStore.wipeForUser`).

## Layout
- A4 portrait, 16–18 mm margins, white background.
- Top-right: BeeTracker logo, brand name, holder name, email.
- Title block right-aligned: **Statement of Accounts**, underline rules, `DD/MM/YYYY to DD/MM/YYYY`.
- Left **"To"** block + right **"Account Summary"** box (separate Income/Transfers In/Expense/Transfers Out lines when transfers exist).
- Dark-header zebra table (`Date | Type | Details | Money In | Money Out | Balance`) with repeating header, Opening Balance row, print-safe green/crimson ink, empty-period message, and bold Closing Balance row.
- Every-page footer: rule, Statement ID, `Generated on DD/MM/YYYY HH:mm IST`, `Page X of Y`, and computer-generated note.

## Open Questions for User
- Bundle fallback fonts for Tamil / Hindi scripts in the APK (increases APK size slightly)?
- Add optional PDF password protection UI (currently off by default, requires native PDF encryption or `syncfusion_flutter_pdf`)?
- Keep default financial year as 1 April – 31 March and default week start as Monday?
