# Vulnerability Tracking (`docs/security/vulnerabilities.md`)

| ID | Area | Issue | Severity | Fix | Status |
| --- | --- | --- | --- | --- | --- |
| SEC-001 | Chat/Secrets | Fine-grained `GITHUB_TOKEN` was pasted in prompt text | High | Never stored in repo/app; user instructed to set in Vercel env and rotate token immediately | Action Required (User Rotation) |
| SEC-002 | App Updater | Legacy updater pointed to `https://count.beejz.com/app-latest.json` with no SHA-256 verification | High | Switched default URL to `AppEnv.apiBaseUrl/v1/app/version`, added `AppUpdateVerifier` streaming SHA-256 check + delete-on-mismatch | Fixed |
| SEC-003 | API Releases | Private repo downloads must not leak GitHub token or asset URLs | High | Added `/v1/app/download` proxy with `Range` support, per-IP rate limit, 5s/30s timeouts, and strict `api.github.com` host constant (SSRF-safe) | Fixed |
| SEC-004 | Tooling | `gitleaks`, `semgrep`, `rustc`/`cargo` not installed locally | Info | Added CI/doc instructions and local git-grep secret scan (0 tracked hits) | Open (Install in CI/Machine) |
| SEC-005 | App Updater | Native Android signing-certificate match before `PackageInstaller` | Medium | SHA-256 verification implemented; native cert comparison noted in `isolation-report.md` | Open |
