# CEBS Agent Kit - Antigravity package 1.1.23

Packaged for Google Antigravity from CEBS Agent Kit 1.1.23. Repo: https://github.com/packarmz-git/cebs-agent-kit-antigravity (public).

- Kit scripts and docs invoke tools as `.\tools\X.ps1` (and `.\Setup-Workspace.ps1`).
- `credentials.example.json` is the tracked template. The user copies it to gitignored `credentials.json`. Oracle connect strings and user `CASEEBS_DEV_RO_APP` for L1/L3/L4/L6, and the Dynatrace NPE tenant plus `pcf-fedex-eai` segment (`lwSJGCYMwZt` / `label` / `3534799`), are kit defaults: tools use them when the file leaves those fields blank. The user fills only secrets (Oracle passwords, Dynatrace tokens). `Setup-Workspace.ps1` creates the copy if it is missing.
- `.\tools\Set-Credentials.ps1` prompts for the Pega login and the VersionOne personal access token (`-AsSecureString`), stored DPAPI in `local/secrets/pega.json` and `local/secrets/v1.json`. `credentials.json` `versionOne.token` is an optional fallback. Database and Dynatrace are not prompted there.
- Dynatrace Grail queries (`Dynatrace.ps1`) send `filterSegments` on `POST .../query:execute` (then poll `query:poll`).
- `.\tools\Kit-Health.ps1` (add `-Config` for setup only) reports missing `config.json` / `credentials.json`, unfilled required fields (Oracle password only for defaulted L1/L3/L4/L6; Dynatrace token; Pega login; V1 token via `Set-Credentials`; Playwright MCP). Orientation tells the agent to run it at the start of each chat and ask the user to finish any `MISSING` items; never invent or type credentials.
- Antigravity's single built-in agent uses the skills and the knowledge base. There are no role or persona files. Specialized know-how (intake, design, Pega build, review, QA, defects, test data) lives in `.agent/skills/`.
- Every conversation, including a brand-new chat, starts from the always-on orientation rule, `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md` and `GEMINI.md`.
- `GEMINI.md` (workspace root, gitignored; optional global `~/.gemini/GEMINI.md`) is per-user persistent memory, auto-loaded by Antigravity. `Setup-Workspace.ps1` creates it from `GEMINI.example.md` if it is missing. The agent appends durable user-specific notes there. Team-wide rules go in `memory/TEAM-MEMORY.md`.
- `.\tools\Audit-Skills.ps1` lists and validates skills and regenerates `docs/SKILLS-INDEX.md` and `docs/CONTEXT-MAP.md` from `tools/context-map.json`.
- Same tools as the kit (`tools\*.ps1`), including VersionOne, rule export and review, Oracle read-only queries (`Db-Query.ps1`), the API case tools, Dynatrace and tracer analysis, and the dashboard.
- Playwright MCP: `playwright/mcp_config.json` and `.\tools\Enable-PlaywrightMcp.ps1`.
- `Setup-Workspace.ps1` is first-run setup. `.\tools\Update-Kit.ps1` (workflow `/update-kit`) does `git pull --ff-only` and rebuilds primers, the kit index and the skills index when needed.
