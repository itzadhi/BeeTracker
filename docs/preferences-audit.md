# Preferences Audit (Wave Tracker)

Audited on branch `feat/device-audit-login-prefs-updater` against `lib/pages/settings/appearance_settings_page.dart` and active `lib/` readers.

## Items Under "Preferences"

| Setting | Provider / Storage | Active Readers | Works? | Decision | Destination |
| --- | --- | --- | --- | --- | --- |
| Hide amounts | `hideAmountsProvider` (`SharedPreferences`) | Home, Accounts, Account Detail, Net Worth Trend, Analytics, Ledgers, Mine (15+ sites) | Yes | **Keep** | Appearance / Display |
| Compact numbers | `compactAmountProvider` (`SharedPreferences`) | Home Overview, Account Overview/Detail/Sections, Assets Card, Mine, Cloud Sync (10+ sites) | Yes | **Keep** | Appearance / Display |
| Show transaction time | `showTransactionTimeProvider` (`SharedPreferences`) | Transaction list rows, Cloud Sync settings payload | Yes | **Keep** | Appearance / Display |
| Text size | `fontScaleProvider` / `effectiveFontScaleProvider` | `MainApp` `MediaQuery` scaler, `FontSettingsPage` | Yes | **Keep** | Appearance / Display |
| Note display | `noteDisplayModeProvider` (`SharedPreferences`) | Transaction list rows, `showNoteHistoryPreferences`, Cloud Sync settings payload | Yes | **Keep** | Appearance / Display |

## Adjacent App Settings Reviewed

| Setting | Status | Notes |
| --- | --- | --- |
| App lock | Working | Navigates to `AppLockSettingsPage` |
| Cloud sync | Working (brand fix applied) | Updated hardcoded value from `BeeTracker` to `Wave Tracker` |
| Reminders & recurring | Working | Navigates to `AutomationPage` |
| Data management | Working | Navigates to `DataManagementPage` |
| Home widgets | Working | Navigates to `WidgetManagementPage` |

## Brand Strings Cleaned
- `appearance_settings_page.dart`: replaced 3 remaining hardcoded `BeeTracker` strings (`logout prompt`, `fallback user label`, and `Cloud sync` row value) with `Wave Tracker`.

## Stored Keys
No stored `SharedPreferences` keys or cloud setting columns were deleted or renamed. All user preferences remain intact.
