# Contributing to BeeTracker

Thank you for contributing to **BeeTracker**!

## Development Setup

1. Install Flutter (3.50+ stable), Java 17, and Android SDK (API 36).
2. Copy `.env.example` to `.env` with your development Supabase credentials.
3. Run `flutter pub get && flutter gen-l10n`.

## Pull Request Checklist

- Ensure `flutter analyze --no-pub lib/ test/` introduces no new errors.
- Run `flutter test` on affected areas and add unit tests for new behavior.
- Never commit `.env`, `key.properties`, `*.jks`, or `*.keystore` files.
- Keep all user-facing strings in `lib/l10n/app_en.arb` and `android/app/src/main/res/values/strings.xml`.
- Follow [SECURITY.md](SECURITY.md) guidelines for any Supabase, storage, or Android manifest changes.
