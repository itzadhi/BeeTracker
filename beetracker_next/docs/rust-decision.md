# Rust FFI Decision Record

**Decision: Do NOT add a Rust crate (`native/`). Stay 100% pure Dart + SQLite.**

## Evidence (Host Tooling & Benchmarks)
- `rustc` / `cargo`: not installed in the build environment.
- Dart micro-benchmarks executed on `beetracker_next` (`dart run scratch_bench.dart`, Dart `3.14.3`):
  - **10,000-row paise aggregation:** `37.52 ms`
  - **10,000-row case-insensitive substring search:** `16.28 ms`
  - **10,000-row JSON encode/decode roundtrip (200 x 50-row batches):** `124.92 ms`

## Why Rust Does Not Pay Off Here
- SQLite handles indexed filtering, sorting, and aggregation directly in native C (`libsqlite3`).
- Every candidate Dart hot path already completes well under human-perceived latency thresholds without blocking frames.
- Avoiding Rust FFI saves ~1.5-4 MB per Android ABI, keeps `arm64-v8a` release APK at **18.8 MB** (down from 47.51 MB legacy), and keeps CI/build pipelines fast and simple.
