# App and Cloud Isolation Acceptance

The process skill is maintained with the project at `.agents/skills/isolated-app-cloud-qa`; for installation in Codex and Claude Code projects, see [Project Skills](PROJECT_SKILLS_ZH.md). Honeycomb or global installation is no longer required. New runs automatically record the skill repository SHA, complete directory hash, and version, and save a private source copy; `--skill-dir` can be used to specify another source. The old `--skill-repo` is kept for compatibility only; existing run manifests and data will not be migrated.

First, select acceptance based on the scope of changes: pure App changes default to using only independent devices, local synthetic data, and relevant real UI, without needing to start the Cloud test environment; only execute App and Cloud joint debugging when modifying the Cloud, or when the acceptance target explicitly requires real APIs, synchronization links, and cross-platform round trips. Starting the Cloud does not depend on whether the App itself has synchronization functionality.

App-only still requires an independent package and shared container, artifact identity verification, new device protection, normal entry restart, desensitized reports, and complete cleanup. Cloud identity, Web handover, and bidirectional synchronization are marked as "Not Applicable (App-only)" in the report, requiring no Cloud checkout, server dependencies, or pnpm. The current `isolated_app_cloud.py prepare` is the joint debugging entry point that starts the Cloud, and there is no app-only switch; pure App acceptance uses the actual independent App entry and reuses applicable isolation verification, without additionally starting the Cloud just to run the following joint debugging test cases. The existing iOS badge script `notification_badge_check.py` relies on joint debugging fixtures and must be used with local visibility assertions instead of carrying over Cloud probes before use in pure App scenarios.

The Android badge already has an app-only entry `scripts/qa/android_notification_badge.py`, providing `prepare / build / run / review`. It creates a private Android AVD and independent QA package, using the normal entry APK to verify actual desktop badges, tapping notifications, background tasks, and future reminders without starting Cloud. For environment requirements, commands, and scope, see [Android Badge Special Topic](../../.agents/skills/isolated-app-cloud-qa/references/beecount.md#android-badge-special-topic). After handover, only use `review` and do not replay fixtures.

The following environments and commands are used for joint debugging. Currently supported joint debugging scenarios include homepage transaction copying, transaction receipts, parent-child category rename synchronization, Web transaction images, MCP receipt attachments, and account balance trustworthiness. Unit/widget tests and fake-provider synchronization tests remain the rapid regression layer, while production server synchronization is executed separately.

## Joint Debugging Environment Requirements

- macOS, Xcode, installed iOS runtime (default iOS 26.5), Flutter supported by the project; must not be installed to active simulators.
- Python 3.12+; Cloud checkout has fetched `origin/main`, and its `.venv/bin/python` contains dependencies compatible with this version. Acceptance only reads this Python runtime, does not switch the current Cloud branch, and does not modify existing environment files.
- Ruby's `xcodeproj` (already used by project CocoaPods): used to generate an independent QA native UI test project, handle normal entry initial system permission dialogs, and assert home page transactions are visible.
- Node.js 20+ and pnpm: build the web frontend in this source copy before manual Cloud acceptance, API uses the same QA origin, and cannot connect to default development ports or active Cloud.
- QA resources are written to a newly created system temporary directory, reserving at least enough space for two App builds and container backups.

## Joint Debugging Execution

First run protection tests and functional regressions using scripts that do not touch device/server data:

```sh
python3 -m unittest discover -s scripts/qa -p 'test_*.py' -v
flutter test test/utils/transaction_copy_test.dart test/widgets/transaction_copy_gesture_test.dart
```

Prepare the environment (the following are parameter examples, replace with actual checkout paths):

```sh
git -C ../BeeCount-Cloud fetch origin main
python3 scripts/qa/isolated_app_cloud.py prepare --cloud-repo ../BeeCount-Cloud
```

The default scenario is `transaction-copy`; category association fixes use `prepare --scenario category-parent`. In category scenarios, rename the parent category in the real App category management page, wait for the browser to rename the parent category to 「QA Web伙食」、子分类「QA早餐」改为「QA早饭」 in the same QA ledger, then pull back via the actual synchronization engine and verify parent-child identity. Web operations are actually performed by the browser and cannot be replaced by direct API writes for these two Web UI acceptance tasks.

Category deletion uses `prepare --scenario category-delete`. Delete billing-free parent-child categories in the real App editor page, verify two deletion events and the 53/53 count. The isolated client then sends only the parent category deletion event, reproducing 53/54. After seeing `QA_STAGE_READY_CLOUD_CATEGORY_CLEANUP`, use this round of isolated administrator in the data management page or real management API to scan and confirm cleaning 「QA旧版孤儿子分类」. The App verifies receiving child category deletion events, count recovery to 53/53, and retained transactions and data after normal entry restart.

Transaction receipts use `prepare --scenario transaction-receipt`. Long press the real home page to generate a receipt, verify field toggles and default hidden accounts/ledgers; actually save to album, open system share and cancel via isolated native UI runner, re-enter repeatedly to check that original transactions and Cloud snapshots remain unchanged. Covers US dollar income original currency amount, Japanese yen precision, transfer dual accounts, and dark mode; modify notes via real editor and upload, then modify amount/notes via real Cloud web write API and pull back, regenerate receipt and verify. Normal entry restart preserves four transactions and final sync fields. System sharing cancellation does not mean images were sent to external contacts; Android, real device, iPad, and album permission denials must be accepted separately.

Image scenarios use `prepare --scenario web-transaction-images --cloud-ref <Cloud feature commit SHA>`. First save synthetic images via the App's actual attachment service and upload via the real engine, then complete creation, appending, single removal followed by appending, replacement, deleting all, and re-uploading on the same-origin QA webpage; each stage is pulled back by the App engine to verify attachment identity, order, and file SHA256, and open the production preview page to confirm display. After actual deletion on the App preview page, verify Web attachments are empty. Finally, leave two images via the webpage for manual acceptance, and re-verify metadata and file contents during normal entry restart.

Tests output `QA_STAGE_READY_WEB_*` in logs and wait for actual browser operations. Direct write APIs are prohibited as a substitute for Web upload, removal, and replacement frontend acceptance. Initial App images are synthetic fixtures established through the actual attachment service, which does not mean the system photo selector has been tested; this scope must be explicitly stated in the report. Web cancellation, illegal files, failure retries, duplicate images, and narrow-screen previews are executed separately by the browser, with evidence entering this independent report.

MCP receipts use `prepare --scenario mcp-receipt-attachments --cloud-ref <Cloud feature commit SHA>`. Use a new private PAT via real Streamable HTTP initialization, discovery tools, upload two same-name synthetic receipt images and create transactions; pulled back by the production engine, actually open App image previews. Covers omission/null preservation, reordering, removal followed by appending, replacement, clearing, App preview page deletion upload, read-only PAT and illegal reference rejection, duplicate sync, and normal entry restart. This scenario does not wait for Web operations; Web viewing and preview are accepted separately by the browser.

Normal entry checks for category scenarios assert home page synthetic transactions are visible, and read the QA database to verify parent category names, child category stable identities, and local `parent_id` relationships. Both scenarios share isolation measures, and execution results and screenshots still only go into the independent report package.

Account balance trustworthiness uses `prepare --scenario account-balance-trust --cloud-ref <Cloud feature commit SHA>`. Create debt cards and overpaid cards in the real App page, spend, over-repay, spend again, check all ordinary account transaction history, and import foreign currency CSV; wait for `QA_STAGE_READY_WEB_ACCOUNT_TRUST` after upload. On the same QA webpage, rename 把「QA信用卡」改名为「QA Web信用卡」，并用正数 5000 创建欠款卡「QA Web欠款卡」, then pull back by the App, verifying account identity, initial balance, transaction relationship, currency, and duplicate sync. Home page on Web also verifies account global balance and current ledger transaction ranking. Normal entry restart verifies imported transactions are visible and final account fields are persisted.

Cloud defaults to `origin/main`; when joint debugging an independent fix branch, specify the submitted version via `--cloud-ref <branch or SHA>`. The manifest records the resolved actual SHA, and the current Cloud checkout is not switched.

The command prints this private run path, new simulator UDID, and local Cloud origin. Assign the printed actual path to `qa_run_dir`, and do not reference old runs:

```sh
qa_run_dir='/actually/printed/beecount-qa-random-directory'
python3 scripts/qa/isolated_app_cloud.py build --run "$qa_run_dir"
python3 scripts/qa/isolated_app_cloud.py preflight --run "$qa_run_dir"
python3 scripts/qa/isolated_app_cloud.py run --run "$qa_run_dir"
python3 scripts/qa/isolated_app_cloud.py restart-check --run "$qa_run_dir"
python3 scripts/qa/isolated_app_cloud.py review --run "$qa_run_dir"
```

Notification badge regression (issue #557), after successful `restart-check`, execute using the same normal entry QA App:

```sh
python3 scripts/qa/notification_badge_check.py --run "$qa_run_dir"
```

The native UI runner verifies new device and normal entry binary identities, injects synthetic APNs notifications into the independent QA package, actually reads home screen badges and verifies cold start, return from background, foreground banners, tapping notifications, and repeated switching. This command does not reinstall the App, evidence is written to `notification-badge.json` and `badge-*.png`; APNs injection is not written as local scheduled reminder delivery acceptance, nor does it mean iOS 15 or real devices have been accepted. Run `review` afterwards to keep the same environment.

`build` generates a source copy for currently tracked files and the QA entry, and verifies actual main package and extension ID / signing entitlements after building. Create a new run after modifying code, then build; do not treat old artifacts as new code passing.

`run` uses `flutter drive --use-application-binary` to install the already checked same artifact, explicitly specifying the new UDID. Tests use the production home page, editor, real Repository, real runtime provider, `SyncEngine`, and authentication; fixtures use synthetic data. Test cases must not run under ordinary `flutter test -d <active device>`.

`restart-check` builds the normal `lib/main.dart` entry, privately backs up the QA container first, verifies the new artifact, and installs/starts only on this QA device. Independent `.qa.smoke.xctrunner` / `.qa.smoke` native test artifacts verify identity first, then handle system permission dialogs on the same new UDID, assert modified copied transactions on the home page and 55.5 amount visibility; read the QA sandbox to confirm persistence and capture actual App screens. Native tests do not enable parallel device cloning, and result packages remain private evidence.

`review` is the manual acceptance handover after automated acceptance: verify the currently installed normal entry artifact, start this Cloud and simulator, open the QA App, and keep the environment running. Reuse the same database, credentials, origin, and existing App; do not execute migration, reinstallation, fixture preparation, or automated test cases, and do not overwrite user manual acceptance data. Add `--cloud-repo <original Cloud checkout>` when old runs did not record the Python path.

Before handover, build the web frontend for the same Cloud SHA, placing static artifacts only into this run's `cloud-data/static`. Build child processes use a clear environment with same-origin `/api/v1`, not inheriting active Vite API settings. Create the static directory before starting the API in the new environment to ensure web routes are registered; QA identity routes take precedence over SPA fallback. Handed-over environments reuse original web artifacts and are not re-installed or rebuilt.

Open the QA Cloud browser page, log in using this private credential with the QA account identical to the App's, select the same ledger, and display the transaction list. Credentials are used only in memory and authorized QA login forms, and are not printed to chat, logs, or public reports. Keep login pages open for user continued operations; automated acceptance, browser page viewing, and user manual acceptance are logged separately.

Keep local services and simulators running after automated acceptance or report packaging is complete. When delivering, state the App entry, Cloud address, run identity, and version, and save local round records according to [PR Acceptance Handover](../../.agents/skills/isolated-app-cloud-qa/references/pr-lifecycle.md). When merging successively, look up records by PR, and clean up immediately after confirming all related PRs are merged. Also execute when the user ends acceptance early or requests complete cleanup, unless explicitly requested to keep the environment.

The following commands are used only for temporary stopping and do not constitute complete cleanup:

```sh
python3 scripts/qa/isolated_app_cloud.py stop --run "$qa_run_dir"
```

`stop` stops only QA services and corresponding QA simulators matching PID/start time/command in the manifest, retaining data and evidence. Upon finishing acceptance, you must follow the [Complete Cleanup Instructions](../../.agents/skills/isolated-app-cloud-qa/references/cleanup.md) to delete all runs of this round (including failures, retries, and alternative environments) including simulators, databases, attachments, private backups, source copies, build caches, and dedicated browser profiles. Only keep independent reports, ZIPs, and minimum cleanup receipts verified outside runs; published packages are not rewritten. Finishing chats, creating PRs, or outputting reports does not trigger cleanup. Global shutdowns, default compose volume cleanups, or bulk kills by process name are prohibited.

## Isolation Guarantees

- New simulator names include run ID, all existing UDIDs are written to protection lists before creation; all device operations explicitly use this new UDID.
- QA source copies use `com.tntlikely.beecount.qa`, independent extensions, and `group.com.tntlikely.beecount.qa`, removing official iCloud entitlements and Info configurations. Official checkout iOS configuration and widget code are not rewritten.
- Cloud is fixed to a source snapshot of the specified ref; independent cwd has no `.env` / `.env.local`, child processes use explicit environment variables, and new databases, attachments, backups, restore, RAG, and rclone paths are all within the run.
- Cloud binds to random loopback ports, App tests first verify QA service markers and real provider origin. Credentials are generated randomly, admin credentials preset, avoiding default printing of admin passwords.
- Backup scheduling and RAG periodic refreshes are disabled, exchange rate proxies disabled; foreign currency acceptance uses explicit conversion snapshots.
- QA data and App Group containers are backed up before and after integration tests; raw logs, test databases, credentials, and build artifacts remain only in runs with `0700` permissions.

## Acceptance and Evidence

`evidence/acceptance.json` records individual execution results and source/new transaction syncIds; screenshots are generated by the integration driver. `cloud-projection.json` reads the real projection of the new Cloud database; `environment.json` records source/artifact hashes and environment identities; `restart-persistence.json` and normal entry screenshots supplement persistence results.

Core flow: home page long press → prefill → cancel/edit save → App upload → Cloud snapshot and database check → real web write API modification → App pull back → multiple syncs do not increase transaction count. Supplement income, transfer balances, foreign currency and tags, attachment/cycle non-inheritance, home page ledger switching, shared editor identity, and resource references.

Service unavailable scenarios are handled by a private QA wrapper returning 503 for `/api/*`, then restoring the actual service; this is Cloud fault simulation, not claiming device airplane mode has been tested. Current host network is unaffected.

Permission blocking test cases modify only QA locally known roles and resource mirrors. First have the QA service return 503, wait for existing syncs to finish, then construct caches to avoid background refreshes overwriting fixtures; restore real services and local mirrors after test cases end. Cloud currently supports owner/editor, and local viewer blocking must not be written as server-side viewer or revoke member acceptance.

### Independent Report Delivery

Execution results, screenshots, and JSON remain in ignored directories or outside the repository; not included in feature branch commits. Project maintains test source code, runners, and this process description.

Organize checked evidence into an offline HTML report, organized by "UI Effects → Operation Loop → App/Cloud Data Comparison → Scenario Grouping Results → Scope and Limitations". Default to showing human-readable conclusions, key numerical values, and screenshots; SHAs, device identities, commands, and complete JSON are placed in a collapsed technical appendix. Screenshots support viewing original images and remain readable at mobile widths.

Reports mark items as `PASS / FAIL / NOT EXECUTED`, noting actual App/Cloud/skill SHAs, commands, and exit codes. Plans, fake tests, or HTTP 200 responses cannot be claimed as production server sync passes; transaction identities, count, business fields, and unchanged original transactions must be verified. Distinguish between real permissions and local cache fixtures, Cloud write APIs and web frontends, 503 and actual network disconnection.

Complete packages include `index.html`, opening instructions, synthetic data screenshots, desensitized JSON, file manifest, and SHA256 checksum tables, compressed into an independent ZIP. Check credentials, tokens, private absolute paths, and file lists before packaging, verify checksum tables and check report layout after extraction. Do not copy raw run manifests directly into public packages, as they contain private paths.

Reports are evidence snapshots at the time of automated acceptance; data after manual acceptance may change. Reports list current environment handover status separately; generating ZIPs does not require stopping services beforehand, nor can running environments be written as cleaned up.

When target PR delivery is authorized, publish complete Markdown using [BeeCount PR Acceptance Evidence Skill](../../.agents/skills/beecount-pr-qa-evidence/SKILL.md), attaching original HTML and ZIP, and verify by downloading back. Cross-repo joint debugging shares a single report, while other related PRs write their own repo acceptance summary, coverage scope, and dependencies, linking to the PR where the report resides.

Raw credential/env files, complete logs, App binaries, databases, and private backups must not be committed. Public reports contain no test passwords, tokens, or private absolute paths; screenshots contain only this round's synthetic data.