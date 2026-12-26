# Auto-Update Architecture & Android Rules (Wave Tracker)

Target verified device: **Motorola edge 70**, Android **17 (API 37)**, `com.beetracker.app`, `minSdk=24`, `targetSdk=36`.

## Android Installation & Unattended Update Rules

1. **Same signing certificate (hard requirement):**
   - Installed APK on Motorola: `CN=Wave Tracker, OU=App, O=Wave Tracker, L=Chennai, ST=TN, C=IN`
   - Required SHA-256: `9b11519dc094fb767859e8319539a5b6a536e4f50d86cd710a9a91f90036f699`
   - `scripts/release.ps1` now verifies this exact SHA-256 via `apksigner verify --print-certs` and aborts on mismatch (prevents `ci-debug.keystore` fallback).
2. **Installer-of-record & `USER_ACTION_NOT_REQUIRED`:**
   - Android allows silent/unattended self-updates via `PackageInstaller.SessionParams.setRequireUserAction(USER_ACTION_NOT_REQUIRED)` only when:
     - `targetSdk` meets the OS requirement (API 31+),
     - the app is updating *itself* (`installerPackageName == com.beetracker.app`) or holds update ownership, and
     - the signing key matches and `versionCode` is strictly higher.
   - When installed via `com.google.android.packageinstaller` (current state on Motorola) or `adb`, Android requires a one-tap user confirmation prompt.
3. **Install permission (`REQUEST_INSTALL_PACKAGES`):**
   - Required for side-load installs. Already declared in `AndroidManifest.xml`.
   - When missing, show a clear status row and button linking to system settings.
4. **OEM background restrictions (measured on Motorola edge 70):**
   - `dumpsys activity exit-info com.beetracker.app` showed 2 kills by `SleepMode` (`reason=13 OTHER KILLS BY SYSTEM, subreason=11 KILL UID`).
   - `dumpsys deviceidle whitelist` does **not** contain `com.beetracker.app`.
   - Users must set **Settings → Apps → Wave Tracker → Battery → Unrestricted** for reliable background sync and auto-update checks.
5. **Foreground & sync safety:**
   - Never trigger an unattended install during active sync, import, export, or PDF statement generation, or when local tombstones/outbox are non-empty.
6. **Staged rollout & halt controls:**
   - API serves `latest_version`, `version_code`, `min_supported_version_code`, `sha256`, `apk_size`, and tag-pinned `download_url` (`/v1/app/download?tag=vX.Y.Z`).
   - Cache TTL lowered to 60s (`s-maxage=60, stale-while-revalidate=120`) and client retries once with `?ts=...` on SHA-256 mismatch.
   - On bad release, Android cannot downgrade without uninstalling; ship a higher `versionCode` with the fix.
7. **Google Play installs:**
   - Detect via `PackageManager.getInstallSourceInfo`. If installed from `com.android.vending`, defer to Play updates and never download side-load APKs.
