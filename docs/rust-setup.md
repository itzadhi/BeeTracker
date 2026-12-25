# Rust Setup Guide for Windows (`docs/rust-setup.md`)

`rustc`, `cargo`, and `rustup` are **not currently installed** on this machine. Follow these steps when you decide to enable the optional `native/` Rust crate.

## 1. Install `rustup` (stable)
Download and run `rustup-init.exe` from https://rustup.rs/ (or via `winget`):

```powershell
winget install Rustlang.Rustup
```

Restart your terminal and confirm:
```powershell
rustc --version
cargo --version
```

## 2. Add Android Targets & Tools
Pin the NDK version to match `android/app/build.gradle` (`28.2.13676358`):

```powershell
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
rustup component add rustfmt clippy
cargo install cargo-ndk cargo-audit cargo-deny
```

## 3. Verification Gates (CI & Local)
```powershell
cargo fmt --check
cargo clippy -- -D warnings
cargo test
cargo audit
cargo deny check
```

## 4. When to Enable `native/`
Per [rust-decision.md](./rust-decision.md), only introduce `native/` and `flutter_rust_bridge` after profiling proves a single CPU-bound Dart operation where Rust is at least **2x faster** end-to-end (including FFI overhead and per-ABI APK size cost).
