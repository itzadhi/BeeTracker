# BeeTracker Next

Clean-room, Android-first, INR (`₹`) personal finance tracker built on Flutter `3.50.3` / Dart `3.14.3` with Supabase Auth/Sync and per-user isolated SQLite storage.

## Setup & Environment
Copy `env/dev.json.example` to `env/dev.json` (gitignored) and populate only public client values:
- `APP_ENV` (`dev` | `prod`)
- `API_BASE_URL`
- `DEFAULT_CURRENCY` (`INR`)
- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`
- `SUPABASE_STORAGE_BUCKET`
- `GOOGLE_WEB_CLIENT_ID` (optional)

Never place service-role keys or passwords in `env/*.json`.

## Commands
```bash
flutter pub get
python scripts/check_english.py
dart format --output=none --set-exit-if-changed .
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --flavor dev --split-per-abi --obfuscate --split-debug-info=build/symbols --dart-define-from-file=env/dev.json
```

## Documentation
- [Architecture](docs/ARCHITECTURE.md)
- [Feature Parity Matrix](docs/parity.md)
- [Specification](docs/spec.md)
- [Stack & Packages](docs/stack.md)
- [Rust Decision Record](docs/rust-decision.md)
- [Data Migration Plan](docs/migration.md)
- [Performance & Size](docs/perf.md)
- [Deliberate Changes](docs/changes.md)
