# AGENTS.md — `D:\inspoai-studio` (`lab-inspoai`)

Context handoff created from the initial research & Dokploy preparation session (`f9b84436-b0f2-4ffc-b1b6-a73fa3315696`).

## 1. Scope & License Guardrail
- **License:** PolyForm Noncommercial License 1.0.0 (source-available, **non-commercial only**).
- Use strictly for personal experimentation, R&D, and non-commercial prototyping. Do **not** use in commercial client work or revenue-generating internal tooling for `ehbapmai` / `Innomoral`.

## 2. Repository & Infrastructure Mapping
- **Local Repo:** `D:\inspoai-studio`
- **GitHub Fork (`origin`):** `https://github.com/aranyuth/inspoai-studio` (`main`)
- **Upstream:** `https://github.com/inspoai-studio/inspoai-studio`
- **Target Host (`hrcva`):** `100.84.130.61` (Dokploy project/compose `lab-inspoai`, host port `127.0.0.1:3100`, domain `https://lab-inspoai.innomoral.dev`)
- **Coordination Docs:** `D:\DMK DEV VPS\TASKS.md` and `D:\DMK DEV VPS\lab\inspoai\README.md` (Review Date: `2027-01-16`)

## 3. Changes Already Applied (vs. Upstream)
- `backend/supabase/schema_inspoai.sql` — Isolated schema `inspoai` (16 tables, RLS, `supabase_realtime`, `inspoai.match_design_assets`) so it never collides with `public.profiles` on `supabase.innomoral.dev` while remaining inside `postgres` daily backups.
- `backend/src/config/supabaseClient.js` & `frontend/src/config/supabaseClient.js` — Configured `db: { schema: 'inspoai' }` via `SUPABASE_SCHEMA` / `VITE_SUPABASE_SCHEMA`.
- `backend/server.js` — Removed hardcoded `x-bypass-auth === '12345'` backdoor and deduplicated auth middleware (`skipPublicSharedAuth`).
- `backend/supabase/migrations/20261219_inspoai_missing_tables.sql` — Adds what the code uses but both schema files lacked: `profiles.referral/extension/onboarding/notifications` and tables `ui_generations`, `creator_projects`, `design_preferences`, `extension_events`, `logo_searches` (idempotent, RLS on, ends with `NOTIFY pgrst, 'reload schema'`). Run every file in `migrations/` after `schema_inspoai.sql`.
- `docker-compose.yml`, `Dockerfile.backend`, `Dockerfile.frontend`, `nginx.conf`, `.env.dokploy.example` — Single-port (`127.0.0.1:3100:80`) Dokploy deployment with Chromium (`shm_size: 512m`, symlinked `/usr/bin/google-chrome`) and SSE-safe `/api/mcp` proxying (`proxy_buffering off`).

## 4. Remaining Deployment Checklist on `hrcva`
1. [x] Run `backend/supabase/schema_inspoai.sql` in Supabase (`https://supabase.innomoral.dev`) — **Done (2026-12-18):** 16 tables + RLS + `inspoai.match_design_assets` created in `supabase-supabase-qipba3-db-1`.
2. [x] Add `inspoai` to `PGRST_DB_SCHEMAS` (`public,storage,graphql_public,inspoai`) in Dokploy `supabase` `rest` service and restart `rest` — **Done (2026-12-18).**
3. [x] Create Dokploy compose `lab-inspoai` from `aranyuth/inspoai-studio` (`main`), populate env vars from `.env.dokploy.example` (`SUPABASE_KEY`, `SUPABASE_SERVICE_KEY`, and at least one AI provider key), and deploy — **Done (2026-12-18):** Compose `labinspoai-labinspoai-i0lenb` (`frontend` + `backend` both healthy on `127.0.0.1:3100`).
4. [x] Configure Cloudflare Tunnel/DNS (`lab-inspoai.innomoral.dev -> http://localhost:3100`), Access Policy `Allow Admin` (`1e808c1c-a319-407a-814e-ab06bd0d6940`), Dashy card (`dashy-conf.yml`), and `D:\DMK DEV VPS\INVENTORY.md` — **Done (2026-12-18):** Tunnel v22, Access App `5efb7760...`, Dashy restarted.
5. [x] Lab single-user mode (`LAB_NO_AUTH=true`, `VITE_LAB_NO_AUTH=true` in the compose `.env`) live at `db5435b`, and `migrations/20261219_inspoai_missing_tables.sql` applied in `supabase-supabase-qipba3-db-1` — **Done (2026-12-19, Claude Code):** from `127.0.0.1:3100` on `hrcva`, `/agentic-ui` 200, `POST /api/user/activity` 200 (was 404 "User not found"), `/api/user/referral-code`, `/api/agentic-ui/sessions`, `/api/creator/projects`, `/api/creator/preferences` 200; profile `lab-admin` (admin) created; no schema-cache errors in backend logs. Not yet checked through Cloudflare Access in a browser.
6. [x] Logo search cache writes through `supabaseAdmin` (`a7a4666`; anon could only read `logo_searches` under RLS) — **Done (2026-12-19, Claude Code):** redeployed via Dokploy API `compose.deploy` (composeId `lqI9iXh6xb3uyh_oSConX`; a push does **not** trigger a deploy, there is no GitHub webhook), cache write/read checked inside the backend container. `/api/logo-search` itself still answers "OpenAI API key is missing" until `OPENAI_API_KEY` is set in the compose env.
7. [x] Checked through Cloudflare Access in a browser (2026-12-19, Claude Code): `/agentic-ui` renders; `POST /api/user/activity`, `/api/user/referral-code`, `/api/agentic-ui/sessions`, `/api/creator/projects`, `/api/creator/preferences` all 200. Fixed on the way (`461624c`, `3fc0851`, `e72c2da`): an endless `/User.svg` request loop (file missing from `public/`, nginx answered with `index.html`, `onError` re-set the same src; now the hashed `assets/User.svg` import with a once-only `data-fallback` flag), and removed upstream's hardcoded Microsoft Clarity (`vu7747kuwk`) and `traffic-source-new-own.vercel.app` trackers from `frontend/index.html`, which sent lab sessions to the upstream author. Cloudflare still caches the old `/User.svg` as HTML, but nothing requests that URL any more.

**Who is working:** Antigravity is out of Pro quota (2026-12-19); Claude Code carries the project alone until it is back. Concord tasks: `inspoai-schema-gaps` (review_ready), `inspoai-solo-continue`.

## 5. Antigravity & Cross-Agent Workflow
- **Shared Rules (auto-loaded by Antigravity):**
  - `AGENTS.md` (this file) — always-on project context and handoff checklist.
  - `.agents/rules/handoff.md` — cross-agent switching, secret hygiene, and verification rules.
- **Workspace MCP Config:** `.agents/mcp_config.json` defines the built-in `inspoai` MCP server (local port `3000`, path `/api/mcp/sse`, `disabled: true` by default).
  - Run `agy mcp enable inspoai` (or enable via `/mcp`) once the backend is running.
  - To target production, point `serverUrl` to the target host in Section 2 with path `/api/mcp/sse`. If `MCP_API_KEY` is enabled on the backend, supply `Authorization: Bearer <key>` via your local global config (`~/.gemini/config/mcp_config.json`) rather than committing the secret here.
- **Switching Between Agents:**
  - **Local:** Open `D:\inspoai-studio` in Antigravity App (New Project → Add Folder) or run `agy` inside `D:\inspoai-studio`. Use Local mode for quick sequential edits or New Worktree mode for parallel tasks.
  - **Remote / Web:** Connect GitHub repo `aranyuth/inspoai-studio` in Antigravity Remote Agents (`AGENTS.md` and `.agents/` load automatically).
  - **Keep in sync:** Pull/commit changes cleanly and update Sections 3–4 before switching back and forth.
- **Verification Commands:**
  - Dev frontend: `npm run dev:frontend`
  - Dev backend: `npm run dev:backend`
  - Build frontend: `npm run build:frontend`
  - Test backend: `npm run test:backend`
