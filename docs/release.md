# Local Release Guide (No GitHub APK Builds)

GitHub Actions push/tag builds are disabled so CI never burns build minutes or sends failure emails. Releases are built, verified, and published locally using one command.

## Usage
```powershell
# Windows PowerShell
.\scripts\release.ps1 patch          # 1.0.10 -> 1.0.11
.\scripts\release.ps1 minor          # 1.0.10 -> 1.1.0
.\scripts\release.ps1 major          # 1.0.10 -> 2.0.0
.\scripts\release.ps1 1.2.3          # explicit version
.\scripts\release.ps1 patch -DryRun  # build & verify without publishing
```
```bash
# macOS / Linux
./scripts/release.sh patch
./scripts/release.sh patch --dry-run
```

## GitHub Secrets You Can Delete
Because APKs are now built locally, these GitHub Actions secrets are no longer used:
- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `KEY_ALIAS`
- `KEY_PASSWORD`

Keep your permanent signing keystore (`C:\Users\Adhi\.android\wave-tracker-sideload.jks`) backed up safely **outside** git.

## Common Errors
- **Working tree is dirty:** commit or stash changes before releasing.
- **Missing `.env`:** ensure `.env` exists in the repo root with public Supabase & API config.
- **`gh release create` failed:** run `gh auth login` once on your machine.
