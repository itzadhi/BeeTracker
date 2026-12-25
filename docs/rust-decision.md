# Rust Decision Record (`docs/rust-decision.md`)

**Decision: Do NOT add Rust to the existing BeeTracker app.**

## Environment Check
- `rustc` / `cargo` are not installed on this development machine.
- Flutter `3.50.3` (stable) with Dart `3.14.3` AOT compilation is active.

## Hot-Spot Evaluation
| Candidate Hot Spot | Current Implementation | Decision |
| --- | --- | --- |
| Amount formatting & Indian grouping | Pure Dart integer-rounded helpers (`lib/utils/format_money.dart`) | Stay in Dart (sub-microsecond per call, zero FFI overhead) |
| Bulk import parsing (CSV/JSON) | Dart isolates + batched Drift transactions | Stay in Dart until profiling proves a >= 2x bottleneck |
| Sync diff & merge | Paginated Supabase queries + chunked 200-row upserts | Network-bound, not CPU-bound; Rust would not improve latency |
| Full-text search & reports | Indexed SQLite/Drift queries | Database-bound; add SQL indexes rather than FFI |
| Attachment compression | `flutter_image_compress` (native platform codecs) | Already native |

## Revisit Trigger
Revisit adding a `native/` Rust crate only if a real mid-range Android device profile shows a single CPU-bound Dart operation where a Rust prototype measures at least **2x faster** end-to-end (including FFI bridge overhead and APK size impact).
