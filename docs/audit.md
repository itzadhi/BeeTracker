# BeeTracker Comprehensive Audit (`docs/audit.md`)

**Date:** 2026-12-25 · **Branch:** `feat/brand-bokeh-audit-ai`

| # | Area | Severity | Evidence / Finding | Root Cause | Fix | Status |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | Build & Static Quality | Info | `flutter analyze --no-pub lib test` | — | `No issues found!` (0 errors/warnings/infos) | Fixed |
| 2 | Startup / Preloading | Critical | App froze on native bee splash screen on cold boot | 6 plugin/HTTP awaits before `runApp()` + unbounded `while (true)` / `Future.wait` in `appSplashInitProvider` | Deferred plugins/cloud bootstrap post-frame (`83ea631`), bounded retries & timeouts (`83720ad`) | Fixed |
| 3 | Auth Configuration | Critical | Login failed with `NoopAuthService.signInWithEmail` | Debug APK built without `.env` dart-defines; `authServiceProvider` not invalidated post-bootstrap | Invalidated providers post-bootstrap + retry guard (`62903a5`), built with 6 `.env` dart-defines | Fixed |
| 4 | Onboarding | High | Reinstall/new device could re-show onboarding | Relied on local prefs + boolean without timestamp | Added server `profiles.onboarding_completed_at`, applied & backfilled on Supabase (`3/3` profiles) | Fixed |
| 5 | Colours & UI | High | Income displayed red, expense displayed green | `incomeExpenseColorSchemeProvider` defaulted to `true` (legacy Chinese convention) | Flipped default to `false` + WCAG AA tokens (`#1B873F`/`#4ADE80`, `#B3122E`/`#E5484D`) (`a634f30`) | Fixed |
| 6 | Money & Math | High | `-₹0` / `-0.00` possible; Calendar showed `-2.3w` | Sign decided before rounding; `万` unit left in `calendar_month_view.dart` | Round-before-sign Indian grouping (`dd37411`), `k`/`M` calendar fix (`50c4da5`), paise formula engine + Python `Decimal` cross-check (`27b5fd7`) | Fixed |
| 7 | API & Releases | High | Legacy updater pointed to `count.beejz.com` without SHA-256 | Unmigrated upstream updater | Added `/v1/app/version`, `/v1/app/download`, connected SSR site, `AppUpdateVerifier`, `AppUpdateDialog` (live `15/15` tests passed) | Fixed |
| 8 | Brand & Assets | Medium | Old bee icon & plain splash/bg | Legacy upstream branding | Generated adaptive icons, monochrome themed icon, white notification icon, `2.4 KB` WebP dark bokeh bg, `BeeBrandBackground` & `BeeBrandSplashLoader` | Fixed |
| 9 | Security / Secrets | High | Fine-grained `GITHUB_TOKEN` pasted in chat | User-supplied in prompt | Stored only as Vercel Production Secret (`***`); 0 tracked secrets in git; user advised to rotate | Action (Rotate) |
| 10 | English-Only | Medium | `18,012` legacy CJK hits remain across comments/docs/tests | Inherited upstream repo | Ratchet CI check added (`check_english.py`); 0 hits added in new files | Open (Batch cleanup) |
| 11 | Spacing Tokens | Low | `674` raw spacing literals across `117` files in `lib/pages/` | Pre-existing screens | Added `BeeSpacing`/`BeeGap` + `check_spacing.py` | Open (Incremental) |
| 12 | Local Vision AI | Info | Hardware-tiered on-device vision needed | No tier selector | Added `HardwareTierSelector`, `ReceiptTextParser`, `docs/local-ai-research.md`; optional VLM download awaits model host | Ready |
| 13 | Updater Cert Match | Medium | Native Android cert check before `PackageInstaller` | Not yet wired in Kotlin channel | SHA-256 verification active; native cert comparison tracked as `SEC-005` | Open |
| 14 | Repository Unification | Low | Duplicate `beetracker_next/` project folder | Parallel rebuild | Removed `beetracker_next/` (`a66b68b`, `-13,158` lines); single unified app | Fixed |
