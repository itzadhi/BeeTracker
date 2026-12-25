# AI Features Inventory (`docs/ai-features.md`)

Checked `packages/`, `lib/`, and `git log --all --diff-filter=D --name-only`.

## Existing Local Packages Found
- `packages/flutter_ai_kit*` — legacy AI client abstraction layers (present in repo, disabled in UI during earlier cleanup).
- `packages/agentcore` — tool-calling agent runtime skeleton.
- `packages/flutter_agent_ui` — legacy chat/assistant UI widgets.

## Policy Before Porting
1. **No provider API keys inside the Flutter app** — any cloud model call must route through `https://beetracker-api.vercel.app` with Supabase JWT verification, rate limits, and per-user quota.
2. **Explicit user consent screen** before any receipt image or financial text leaves the device.
3. **Prefer local on-device OCR + deterministic rules** (see [local-ai-research.md](./local-ai-research.md)) before any cloud or large local model.
4. **Always draft-only:** AI output opens the transaction review/edit form for confirmation and never writes to the ledger silently.
5. **English-only prompts and UI strings** — all legacy Chinese prompts must be translated before re-enabling.
