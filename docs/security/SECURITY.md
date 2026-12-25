# Security Policy (`docs/security/SECURITY.md`)

## Supported Versions
| Version | Supported |
| --- | --- |
| Latest release (`1.x` / `main`) | Yes |
| Older unpatched builds | No |

## Reporting a Vulnerability
Please report security issues privately through GitHub Security Advisories for this repository (do **not** open public issues with exploit details or secrets).

Include:
1. Affected component (`app`, `api-backend`, or `supabase/migrations`)
2. Reproduction steps and impact
3. Suggested fix (if known)

## Secret Handling & Token Rotation
- `GITHUB_TOKEN` must be a **fine-grained Personal Access Token** scoped to the single BeeTracker repository with **Contents: Read-only** and **Metadata: Read-only**.
- Store `GITHUB_TOKEN`, `GITHUB_REPO`, `SUPABASE_SERVICE_ROLE_KEY`, and signing keys **only** in host/CI environment secrets — never in the app binary, `.env` committed to git, logs, or chat.
- Rotate any token immediately if it is ever pasted into logs, tickets, or chat.
