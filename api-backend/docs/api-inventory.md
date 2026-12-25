# BeeTracker API Route Inventory (`docs/api-inventory.md`)

Generated from `api-backend/api/` and `api-backend/vercel.json`.

| Method | Path | Legacy Alias | Auth | Rate Limit | Response / Purpose | Errors |
| --- | --- | --- | --- | --- | --- | --- |
| GET | `/health` | `/v1/health`, `/api/health` | Public | 60/min/IP | Fast JSON liveness probe `{status,uptime,version,time}` | `405` |
| GET | `/v1/status.json` | `/status.json`, `/api/status?format=json` | Public | 30/min/IP | Component health, 90d bars, uptime %, sparkline, incidents | `429`, `503` |
| GET | `/v1/meta` | — | Public | 60/min/IP | API version, region, uptime, channel, supported app versions | `405`, `429` |
| GET | `/v1/config` | `/api/config` | Public | 60/min/IP | Public Supabase URL, anon key, storage bucket, default currency (`INR`) | `405`, `503` |
| GET | `/v1/app/version` | — | Public | 60/min/IP | Latest GitHub release metadata (`version_code`, `sha256`, `mandatory`, `download_url`) | `404`, `429`, `502`, `503` |
| GET | `/v1/app/download` | — | Public | 60/min/IP | APK stream proxy (Range supported) for private repos, or `302` for public | `404`, `429`, `502`, `503` |
| GET | `/v1/changelog` | — | Public | 60/min/IP | Parsed GitHub release notes grouped into Added/Changed/Fixed/Security | `429`, `502`, `503` |
| GET | `/v1/sync/status` | `/api/sync/status` | Bearer JWT | 60/min/IP | Per-user ledger and transaction counts (paginated `limit`/`offset`) | `400`, `401`, `405`, `500` |
| POST | `/v1/auth/delete-account` | `/api/auth/delete-account` | Bearer JWT | 10/min/IP | Permanently deletes caller's storage objects and auth user | `401`, `405`, `503` |
| GET | `/v1/auth/callback` | `/api/auth/callback` | Public | 60/min/IP | OAuth / email verification mobile deep-link redirect (`beetracker://`) | `400` |
| GET | `/api/cron/keepalive` | — | `CRON_SECRET` | Scheduled | Daily keep-alive ping preventing database pause | `401` |

## Public Website Pages (SSR HTML)
- `/` and `/status` — System status dashboard
- `/status/<component>` — Individual component details (`api`, `database`, `auth`, `cloud-sync`, `storage`, `releases`)
- `/incidents` and `/incidents/<id>` — Incident history & detail timeline
- `/incidents.xml` — Atom/RSS incident feed
- `/docs` — API reference generated from shared schema definitions
- `/docs/errors`, `/docs/authentication`, `/docs/rate-limits`, `/docs/versioning` — Guides
- `/releases` — Latest app release card & download link (`/v1/app/download`)
- `/changelog` — Grouped release changelog
- `/openapi.yaml`, `/sitemap.xml`, `/robots.txt`, `/.well-known/security.txt`, `/security.txt`
