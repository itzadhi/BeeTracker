# External Rename Checklist (BeeTracker -> Wave Tracker)

These external dashboards cannot be modified from inside the repo. Apply them
in the order below so login and auto-updates never break.

## 1. Google Cloud OAuth Consent Screen
- Go to **Google Cloud Console > APIs & Services > OAuth consent screen**.
- Update **App name** to: `Wave Tracker`.
- Upload logo: `assets/brand/play_store_512.png`.
- Confirm support email and developer contact email.
- **Do NOT** change the Android package name (`com.beetracker.app`) or OAuth Client IDs.

## 2. Supabase Auth
- Go to **Supabase Dashboard > Project Settings > General** -> Display name: `Wave Tracker`.
- Go to **Authentication > Email Templates** and replace "BeeTracker" with `Wave Tracker` in:
  - Confirm signup
  - Reset password
  - Magic link
  - Invite / Email change
- Confirm **SMTP sender name**: `Wave Tracker`.
- Keep **Redirect URLs** containing `beetracker://auth-callback` (do NOT remove until all installs migrate).

## 3. Vercel Project & Domain Alias
- Add a new domain alias (e.g. `wavetracker-api.vercel.app`) pointing to the same project.
- **Keep** `https://beetracker-api.vercel.app` active as an alias permanently (or until all older installs update).
- Only update `API_BASE_URL` in `.env` / GitHub Actions vars **after** the new alias is live and returns HTTP 200 on `/health` and `/v1/app/version`.

## 4. GitHub Repository Rename
- **Order matters!** If you rename `itzadhi/BeeTracker` -> `itzadhi/WaveTracker`:
  1. First verify GitHub keeps the redirect URL working.
  2. Immediately update Vercel env var `GITHUB_REPO` to `itzadhi/WaveTracker` and redeploy.
  3. Otherwise `/v1/app/version` and `/v1/app/download` will fail to reach releases.

## 5. Play Console (if published)
- Store listing -> App name: `Wave Tracker`, icon: `assets/brand/play_store_512.png`.

## 6. Local Emulator & CI
- Local emulator name: optional rename from `bee_lite` to `wave_lite`.
- CI workflow name already updated to `Wave Tracker Release (Side-Load APK)`.
