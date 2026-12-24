# BeeTracker Next — Feature Parity Matrix

Status values: `done`, `in progress`, `todo`, `dropped`.

| Feature / Screen | Status | Old Location | New Location (`beetracker_next/`) | Test Name | Screenshot |
|---|---|---|---|---|---|
| Login (Email + Google) | done | `lib/pages/auth/login_page.dart` | `lib/features/auth/presentation/login_page.dart` | `test/widget_test.dart` | pending device |
| Signup | done | `lib/pages/auth/login_page.dart` | `lib/features/auth/presentation/signup_page.dart` | `test/widget_test.dart` | pending device |
| Onboarding Flow | done | `lib/pages/auth/signup_onboarding_page.dart` | `lib/features/auth/presentation/onboarding_page.dart` | `test/widget_test.dart` | pending device |
| Splash / Auth Gate | done | `lib/pages/auth/splash_page.dart` | `lib/app/app_router.dart` (`refreshListenable`) | `test/widget_test.dart` | n/a |
| Welcome Page | dropped | `lib/pages/auth/welcome_page.dart` | Merged into Login/Signup | — | — |
| App Lock (PIN/Biometric) | done | `lib/pages/auth/app_lock_screen.dart`, `pin_setup_page.dart`, `app_lock_settings_page.dart` | `lib/features/settings/presentation/app_lock_page.dart` | `test/features/core_features_test.dart` | pending device |
| Home Dashboard | done | `lib/pages/main/home_page.dart` | `lib/features/home/presentation/home_page.dart` | `test/widget_test.dart` | pending device |
| Bill Details + Receipt | done | `lib/pages/transaction/transaction_detail_page.dart` | `lib/features/transactions/presentation/transaction_detail_page.dart` | `test/features/core_features_test.dart` | pending device |
| Transaction Editor + Calc | done | `lib/pages/transaction/transaction_editor_page.dart` | `lib/features/transactions/presentation/transaction_editor_page.dart` | `test/features/core_features_test.dart` | pending device |
| Search & Filters | done | `lib/pages/transaction/search_page.dart` | `lib/features/transactions/presentation/search_page.dart` | `test/features/core_features_test.dart` | pending device |
| Accounts & Net Worth | done | `lib/pages/account/*.dart` | `lib/features/accounts/presentation/accounts_page.dart` | `test/features/core_features_test.dart` | pending device |
| Categories Mgmt & Migration | done | `lib/pages/category/*.dart` | `lib/features/categories/presentation/categories_page.dart` | `test/features/core_features_test.dart` | pending device |
| Tags Mgmt & Detail | done | `lib/pages/tag/*.dart` | `lib/features/tags/presentation/tags_page.dart` | `test/features/core_features_test.dart` | pending device |
| Ledgers & Switcher | done | `lib/pages/main/ledgers_page_new.dart` | `lib/features/ledgers/presentation/ledgers_page.dart` | `test/storage/account_isolation_test.dart` | pending device |
| Budgets | done | `lib/pages/budget/*.dart` | `lib/features/budgets/presentation/budgets_page.dart` | `test/features/core_features_test.dart` | pending device |
| Calendar Month View | done | `lib/pages/calendar/calendar_page.dart` | `lib/features/calendar/presentation/calendar_page.dart` | `test/features/core_features_test.dart` | pending device |
| Analytics & Breakdown | done | `lib/pages/main/analytics_page.dart` | `lib/features/analytics/presentation/analytics_page.dart` | `test/features/core_features_test.dart` | pending device |
| Annual Report & Poster | done | `lib/pages/report/annual_report_page.dart`, `share_card_page.dart` | `lib/features/analytics/presentation/annual_report_page.dart` | `test/features/core_features_test.dart` | pending device |
| Recurring Bills | done | `lib/pages/transaction/recurring_transaction*.dart` | `lib/features/recurring/presentation/recurring_page.dart` | `test/features/core_features_test.dart` | pending device |
| Import & Export (CSV) | done | `lib/pages/data/*.dart` | `lib/features/import_export/presentation/import_export_page.dart` | `test/core/env_and_format_test.dart` | pending device |
| Legacy Data Migration | done | new | `lib/features/migration/data/legacy_migration_service.dart` | `test/migration/legacy_migration_test.dart` | n/a |
| Data Management | done | `lib/pages/settings/data_management_page.dart` | `lib/features/settings/presentation/data_management_page.dart` | `test/features/core_features_test.dart` | pending device |
| Settings & Theme | done | `lib/pages/settings/appearance_settings_page.dart` | `lib/features/settings/presentation/settings_page.dart` | `test/widget_test.dart` | pending device |
| Reminder Settings | done | `lib/pages/settings/reminder_settings_page.dart` | `lib/features/settings/presentation/reminders_page.dart` | `test/features/core_features_test.dart` | pending device |
| Log Center | done | `lib/pages/settings/log_center_page.dart` | `lib/features/settings/presentation/log_center_page.dart` | `test/features/core_features_test.dart` | pending device |
| Privacy Policy | done | `lib/pages/settings/privacy_policy_page.dart` | `lib/features/settings/presentation/privacy_policy_page.dart` | `test/features/core_features_test.dart` | pending device |
| Cloud Sync & Heartbeat | done | `lib/services/cloud/*.dart` | `lib/features/sync/data/sync_engine.dart` | `test/storage/account_isolation_test.dart` | pending device |
| Loading Animation | done | new | `lib/shared/widgets/bee_pulse_loader.dart` | `test/features/core_features_test.dart` | pending device |
| AI / Smart / Voice / Photo Billing | dropped | `lib/pages/automation/*.dart` | Removed per approved Phase 0 DROP list | — | — |
| iOS Auto Billing | dropped | `lib/pages/automation/ios_auto_billing_page.dart` | Android-only app | — | — |
| Header/Community Skins | dropped | `assets/header_skins/`, `assets/community_skins/` | Removed per approved DROP list | — | — |
| Dev Gallery & Polls WebView | dropped | `lib/pages/settings/poll_webview_page.dart` | Removed per approved DROP list | — | — |
| Bottom Tab Bar | dropped | `lib/pages/shared/navigation/` | Replaced by Home header menu | — | — |
| Multi-Currency / Exchange Rates | dropped | `ExchangeRates` | INR-only app | — | — |
| Language Switcher (Chinese) | dropped | `lib/pages/settings/language_settings_page.dart` | English-only app | — | — |
