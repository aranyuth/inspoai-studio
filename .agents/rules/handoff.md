---
trigger: always_on
description: Cross-agent handoff and verification workflow for switching between Google Antigravity, Gemini, and Claude Code.
---

# Cross-Agent Handoff Rules

- Before editing, run `git status` and review `AGENTS.md` (especially Section 1 license guardrails and Section 4 remaining checklist).
- Never commit `.env` files, API keys, or `MCP_API_KEY` values. Use `.env.example` / `.env.dokploy.example` for templates.
- Respect the **PolyForm Noncommercial License 1.0.0** — personal R&D and non-commercial prototyping only.
- Before finishing a work session (especially before handing off to another agent):
  1. Run verification when relevant:
     - Backend tests: `npm run test:backend`
     - Frontend build: `npm run build:frontend`
  2. Update `AGENTS.md` Section 3/4 if you completed deployment steps, changed the schema, or added environment variables.
  3. Summarize pending changes or commit clearly so the next agent can resume with full context.
- For workspace MCP access to Inspo AI Studio, edit `.agents/mcp_config.json` (`serverUrl` points to `http://localhost:3000/api/mcp/sse` by default and starts `disabled: true`).
