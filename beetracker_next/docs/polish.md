# BeeTracker Next — Detailing & Polish Log

Audited every route in `lib/app/app_router.dart`:

| Route / Screen | Issue Found | Fix Applied |
|---|---|---|
| `/login` (`LoginPage`) | Needed keyboard-safe scroll + autofill | `SingleChildScrollView`, `AutofillHints.email`/`password`, inline errors, disabled submit loader |
| `/signup` (`SignupPage`) | Needed 48dp touch targets | Standardized 48dp full-width buttons, inline email validation, clean link to `/login` |
| `/onboarding` (`OnboardingPage`) | Contained `ChoiceChip` preset tags + lacked first-account INR setup & draft persistence | Replaced chips with 64dp circular icon tiles, added Name > Email > Password (8+ char strength gate) > Avatar > First Account (`₹0.00`), saved draft across restarts |
| `/home` (`HomePage`) | 360dp horizontal `RenderFlex` overflows, `- ₹ 0` on zero expenses, missing explicit Retry banner | Wrapped header/card row labels in `Expanded`/`Flexible`, switched to `InrFormat.formatExpense` (zero never shows `-`), added explicit sync error/offline Retry banner, `SliverFixedExtentList` (`itemExtent: 82`) |
| `/editor` (`TransactionEditorPage`) | Verified | `SegmentedButton`, INR prefix, date picker, delete confirmation/action |
| `/search` (`SearchPage`) | Showed `- ₹0` for zero-value rows | Switched to `InrFormat.formatExpense` / `InrFormat.format(..., showSign: true)` |
| `/settings` (`SettingsPage`) | Verified | System/Light/Dark preview tiles (`#5B3DF5` selection border), profile card, logout & delete-account confirmation dialogs |
| `/ledgers` (`LedgersPage`) | Bare error text without Retry | Added Retry action (`ref.invalidate(ledgersProvider)`) |
| `/budgets` (`BudgetsPage`) | Bare error text without Retry | Added Retry action (`ref.invalidate(budgetsProvider)`) |
| `/analytics` (`AnalyticsPage`) | Verified | Monthly INR summary + category breakdown |
| `/recurring` (`RecurringPage`) | Bare error text without Retry | Added Retry action (`ref.invalidate(recurringProvider)`) |
| `/import-export` (`ImportExportPage`) | Verified | CSV export/import with loading guard and snackbar feedback |
