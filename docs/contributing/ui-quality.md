# UI Change Completion Criteria

Components, endpoint integration, commit counts, and passing local tests do not equal page completion. A full-page migration should meet the following conditions:

1. Compare against the original page fields, entries, default values, permissions, platform branches, and error/empty states; do not silently drop features due to redesigns; preserve original behavior and record undecided product issues.
2. Foundation and business layouts use independent component packs; the App retains real data, financial criteria, identity, permissions, platform services, and lifecycle; the same component synchronizes the Flutter directory, HTML design source, and overlay contracts.
3. Validate narrow screens, long/short screens, dark/light modes, font scaling, long text, multi-tabs, foreign currency, rate deficits, and custom images. Standard transaction rows take at most two lines, complex ones take at most three, and full fields remain accessible.
4. Run the unit/widget checks required for the changes. Use the same attributed isolated environment to complete real reads, writes, cancellations, returns, and normal restarts; clearly distinguish this round's native actions, historical evidence, and unexecuted items.
5. Back up the current database, preferences, and attachments before updating the App; verify the actual APK package name, Provider, and signature. Prohibit pointing Flutter integration tests to user installation packages, and prohibit uninstalling/clearing to resolve QA failures.
6. Report fixed source code, artifacts, actual data scale, and independent evidence. Raw logs, real databases, signatures, keys, and backups are stored only in `.docs` or private runs; public release notes describe only delivered behaviors and user-known limitations.

Design resources are in the [Independent Design Repository](https://github.com/TNT-Likely/BeeCount-Design), and the App retains only the minimal contracts required for build and regression. Temporary progress and migration Q&A are in local `.docs/development`, and long-term product behavior and technical compatibility conventions should be organized into `docs/decisions` and `docs/architecture`.


## Skin Release Switch

Beta.4 released packages pause skins; subsequent source code will restore skins after the page material scheme passes acceptance, with `headerSkinsEnabledProvider` enabled by default. Use `--dart-define=BEECOUNT_SKINS_ENABLED=false` when an emergency pause is needed.

Pages, Headers, primary cards, bottom bar decorations, and color bindings read `effectiveHeaderSkinProvider`; selection entries and direct legacy routes are protected by the same switch. The original `headerSkinProvider` is only responsible for retaining and synchronizing user preferences; resetting it to `none` cannot be used to disable the feature. Page decorations are uniformly placed in the PageLayout background, the base package `BeePageMaterial` provides 40% card material, and popups use opaque `overlay`; patterns are no longer clipped to text rectangles, nor are top placeholders added for patterns. Visual failures between the new version and historical Beta.4 must be recorded separately.
