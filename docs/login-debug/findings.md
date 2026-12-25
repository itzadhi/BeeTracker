# Release APK Login Debug Findings

Branch: `fix/release-login-root-cause`
Package: `com.beetracker.app` (`Wave Tracker`)
Artifact inspected: `build/app/outputs/flutter-apk/app-prod-release.apk` (49,806,686 bytes, version `1.0.2+2`)

## Step 1: Reproduction & Server Logs

- **Connected devices:** None at inspection time (`adb devices -l` returned an empty list; wireless ADB to `motorola_edge_70` is offline and `bee_lite` is stopped).
  - Live `adb logcat` capture from the failing phone session is therefore **not reproducible in this session** without reconnecting the phone.
- **Supabase Auth logs (`phwszqgtxzexwxnpaivm`, `query_logs`):**
  - `2026-12-25T14:44:37Z` and `2026-12-25T14:52:31Z`: `GET /authorize` with `provider=google`, `referer="beetracker://auth-callback"` returned `HTTP 302` (`Redirecting to external provider`).
  - No subsequent `/callback` or `/token` exchange log arrived from the device after `GET /authorize`.
- **Live `GET /authorize` check (`curl.exe`):**
  - Returned `HTTP/1.1 302 Found` redirecting to `https://accounts.google.com/o/oauth2/v2/auth?...&redirect_to=beetracker%3A%2F%2Fauth-callback&redirect_uri=https%3A%2F%2Fphwszqgtxzexwxnpaivm.supabase.co%2Fauth%2Fv1%2Fcallback&response_type=code&scope=email+profile`.
- **Live `GET https://beetracker-api.vercel.app/v1/config`:**
  - Returned `HTTP/1.1 200 OK` (Vercel `bom1`, `X-Vercel-Cache: HIT`), returning `supabaseUrl` host `phwszqgtxzexwxnpaivm.supabase.co`, publishable anon key (`***`), `storageBucket: beetracker-backups`, `defaultCurrency: INR`, `apiVersion: 1.1.0`.

## Step 2: APK Checks (a-g)

| Check | Result | Details |
|---|---|---|
| (a) `INTERNET` / `ACCESS_NETWORK_STATE` | PASS | Both `android.permission.INTERNET` and `android.permission.ACCESS_NETWORK_STATE` present in merged release APK (`aapt2 dump permissions`). |
| (b) Merged manifest | PASS | `com.beetracker.app.MainActivity` has `exported=true`, `launchMode=2` (`singleTask`), `android:networkSecurityConfig="@xml/network_security_config"` (`cleartextTrafficPermitted="false"`), and `VIEW`/`DEFAULT`/`BROWSABLE` intent-filter for `scheme="beetracker"`. |
| (c) Signing certificate | INFO | `CN=CI, OU=CI, O=CI, L=Mountain View, ST=CA, C=US`, SHA-1 `26c9f11126257823d4925db2412b6b50a475bf43`, SHA-256 `ecdf10e60abed04eeeeaaaebed67ca9e6a9597a9f1a855fa5ec53eb427c3bbcc` (CI fallback debug keystore; no Play signing key configured). Because Google OAuth uses Supabase browser OAuth (`signInWithOAuth`), Android SHA-1 is not enforced by Google for the redirect itself. |
| (d) Build-time config (`.github/workflows/release.yml`) | **FAIL (Root Cause)** | `release.yml` only passed `--dart-define=APP_ENV=production`. It did NOT pass `API_BASE_URL`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, or `SUPABASE_STORAGE_BUCKET`. Without compile-time defines, release APKs depend on a cold-start HTTP call to `/v1/config` before auth initializes. If slow, offline, or unready when tapping login/Google, `authServiceProvider` returns `NoopAuthService`. |
| (e) Environment built | PASS (local) / RISK (CI) | Local `app-prod-release.apk` is `prod` flavor (`applicationId: com.beetracker.app`, label `Wave Tracker`). `network_security_config.xml` trusts system CAs only and disallows cleartext. |
| (f) R8 / obfuscation (`proguard-rules.pro`) | **FAIL (Guard Gap)** | `minifyEnabled true` and `shrinkResources true` are enabled in release builds, but `proguard-rules.pro` lacked keep rules for `com.llfbandit.app_links.**`, `io.flutter.plugins.urllauncher.**`, `com.it_nomads.fluttersecurestorage.**`, and `androidx.browser.**`. |
| (g) Android SDK levels | PASS | `minSdkVersion: 24`, `targetSdkVersion: 36`, `compileSdkVersion: 36`. |

## Additional Root Causes Found in Code

1. **Missing `NoopAuthService` bootstrap guard in `_continueWithGoogle()` and `_resetPassword()`** (`lib/pages/cloud/configuration/bindings/cloud_login_controls.dart`): `_submitLogin()` retried `DefaultCloudBootstrap.ensureDefaultCloudConfigured()` when `auth` was `NoopAuthService`, but `_continueWithGoogle()` fell straight through to `Supabase.instance.client.auth.signInWithOAuth(...)`, which throws if Supabase is not initialized.
2. **Silent OAuth return cancellation** (`cloud_login_controls.dart`): `didChangeAppLifecycleState` reset `_busy = false` after 1800 ms with no log and no user-facing message when the browser returned without a session.
3. **Generic error mapping & raw email logging** (`cloud_login_controls.dart`): `_friendlyAuthError` did not distinguish `AuthRetryableFetchException`, `AuthException` status codes, TLS/handshake errors, timeouts, or plugin/platform exceptions, and `logger.error` logged the user's raw email.
4. **Raw OAuth callback URI logging & Chinese log string** (`lib/services/platform/app_link_service.dart`, `lib/main.dart`): Logs printed raw callback URIs (potentially containing PKCE `code=` / tokens) instead of redacting query parameters.
5. **No startup `AppEnv` self-check** (`lib/config/app_env.dart`): No validation for empty, non-HTTPS, `localhost`, or `10.0.2.2` hosts.
