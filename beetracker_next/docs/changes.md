# Deliberate Changes vs Legacy App

1. **INR-only currency (`₹`)**: Removed multi-currency tables and exchange-rate APIs; all amounts use integer paise via `Money` / `InrFormat`.
2. **Zero-sign fix**: Zero and values rounding to `0` never display a `-` prefix (`₹0` / `₹0.00`).
3. **English-only UI & codebase**: All Chinese strings, fonts, comments, and filenames removed and enforced by `scripts/check_english.py`.
4. **Header navigation (no bottom tab bar)**: Home uses avatar (Settings), bell (Reminders/Recurring), and menu sheet to reach every inner feature.
5. **Stray tag removal in Onboarding**: Replaced `ChoiceChip` avatar presets with circular icon tiles and added First-Account INR setup (`₹0.00`).
6. **Per-user SQLite isolation**: Replaced shared Drift DB with SHA-256 user-scoped SQLite files wiped on logout/account switch.
7. **Built-in Calculator Editor**: Rebuilt transaction entry with a lightweight left-to-right calculator keypad and Transfer account picker.
8. **Loading animation**: Added lightweight `BeePulseLoader` and `BeeSkeletonBox` components (no Lottie/Rive bloat).
