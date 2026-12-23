# BeeTracker API (`beetracker-api`)

Serverless API for BeeTracker deployed on Vercel (`bom1`).

## Routes
- `GET /` and `GET /status` — Responsive dark/light system status dashboard (auto-refreshes every 30s).
- `GET /status.json` and `GET /v1/status.json` — Cached (12s) dependency telemetry JSON.
- `GET /health` and `GET /v1/health` — Fast liveness JSON (`{ status, uptime, version, time }`).
- `GET /v1/config` — Public Supabase & INR client config.
- `GET /v1/sync/status` — Authenticated per-user ledger/transaction counts with validated pagination (`limit`, `offset`).
- `POST|DELETE /v1/auth/delete-account` — Authenticated storage cleanup and Supabase user deletion.
- `GET /v1/auth/callback` — Deep-link redirect page (`beetracker://auth-callback`).

Legacy `/api/*` paths remain active for backward compatibility and emit `Deprecation: true` + `Link: </v1/...>; rel="successor-version"`.

## Environment Variables
Set in Vercel Production (never commit values):
- `SUPABASE_URL`
- `SUPABASE_ANON_KEY`
- `SUPABASE_SERVICE_ROLE_KEY`
- `SUPABASE_STORAGE_BUCKET` (optional, default `beetracker-backups`)
- `CRON_SECRET` (optional)

## Commands
- `npm run typecheck` — Strict TypeScript check (`tsc --noEmit`)
- `npm test` — Automated API unit & contract tests
