# BeeTracker Next — Performance & Size Comparison

| Metric | Legacy App | `beetracker_next` | Notes |
|---|---|---|---|
| Release APK Size (`arm64-v8a`) | **47.51 MB** (`app-prod-release.apk`) | **18.8 MB** (`app-arm64-v8a-dev-release.apk`) | **60.4% smaller** (R8 + resource shrinking + tree-shaken `MaterialIcons-Regular.otf` at 8,348 bytes) |
| Release APK Size (`armeabi-v7a`) | — | **16.6 MB** | ABI split |
| Release APK Size (`x86_64`) | — | **20.0 MB** | ABI split |
| Cold Start (`am start -W`, `SM_E146B`) | — | **981 ms** (initial) / **1132 ms** (latest) | Measured over wireless ADB (`LaunchState: COLD`, `Status: ok`) |
| Memory on Home (`TOTAL PSS`, `SM_E146B`) | — | **75.9 MB** (`77734 KB`) | Measured via `dumpsys meminfo com.beetracker.app.dev` |
| 10,000-row Aggregation (Dart) | — | **37.52 ms** | Integer paise arithmetic |
| 10,000-row Substring Search (Dart) | — | **16.28 ms** | In-memory baseline |
| 10,000-row JSON Roundtrip (Dart) | — | **124.92 ms** | 200 x 50-row sync batches |
| 10,000-row Legacy SQLite Migration | — | **~2 s** (test suite) | `test/migration/legacy_migration_test.dart`, verified exact paise sums |
| CJK Assets / Fonts in APK | Yes (legacy) | **0** | Verified via ZIP inspection |
