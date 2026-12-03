# CEBS Agent Kit - Antigravity package 1.1.23

Packaged for Google Antigravity from CEBS Agent Kit 1.1.23. Repo: https://github.com/packarmz-git/cebs-agent-kit-antigravity (public).

- Kit scripts and docs invoke tools as `.\tools\X.ps1` (and `.\Setup-Workspace.ps1`).
- ALM Octane is UI-only (no API access). `config.json` `octane` keeps baseUrl / sharedSpaceId `642011` / workspaceId `6006` for navigation. Skill `octane-browser` and workflow `/octane` open the workspace in the Playwright Edge window; the user signs in via SSO. `tools\Octane.ps1` is retired. Kit-Health does not require an Octane API key.
- One local `config.json` (gitignored, not repo content) holds environments (Pega URL, API base/token URL, Oracle connect/user/password), `pegaLogin`, Dynatrace, VersionOne, Octane (UI URL only) and CEBS API. `config.example.json` is the tracked template with non-secret defaults only; `Setup-Workspace.ps1` copies it to `config.json` if missing. A leftover `credentials.json` is still read as a fallback.
- Known defaults in the example: L1 Pega Dev Studio URL (KB-01), L3/L4/L6 API URLs (CEBS ICD OpenAPI servers), Oracle connect/user for L1/L3/L4/L6, Dynatrace NPE tenant and `pcf-fedex-eai` segment, VersionOne base URL. Secrets stay empty.
- `.\tools\Set-Credentials.ps1` still prompts for the VersionOne token (DPAPI, `local/secrets/v1.json`) and can optionally store an encrypted Pega login. `config.json` `pegaLogin` is the primary Pega login; `versionOne.token` is a fallback.
- Dynatrace Grail queries (`Dynatrace.ps1`) send `filterSegments` on `POST .../query:execute` (then poll `query:poll`).
- `.\tools\Kit-Health.ps1` (add `-Config` for setup only) reports missing `config.json`, unfilled required fields (Oracle password only for defaulted L1/L3/L4/L6; Dynatrace token; Pega login in `config.json` or Set-Credentials; V1 token via `Set-Credentials` or `config.json`; Playwright MCP). Orientation tells the agent to run it at the start of each chat and ask the user to finish any `MISSING` items; never invent or type credentials.
- Antigravity's single built-in agent uses the skills and the knowledge base. There are no role or persona files. Specialized know-how (intake, design, Pega build, review, QA, defects, test data) lives in `.agent/skills/`.
- Every conversation, including a brand-new chat, starts from the always-on orientation rule, `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md` and `GEMINI.md`.
- `GEMINI.md` (workspace root, gitignored; optional global `~/.gemini/GEMINI.md`) is per-user persistent memory, auto-loaded by Antigravity. `Setup-Workspace.ps1` creates it from `GEMINI.example.md` if it is missing. The agent appends durable user-specific notes there. Team-wide rules go in `memory/TEAM-MEMORY.md`.
- `.\tools\Audit-Skills.ps1` lists and validates skills and regenerates `docs/SKILLS-INDEX.md` and `docs/CONTEXT-MAP.md` from `tools/context-map.json`.
- Same tools as the kit (`tools\*.ps1`), including VersionOne, rule export and review, Oracle read-only queries (`Db-Query.ps1`), the API case tools, Dynatrace and tracer analysis, and the dashboard.
- Playwright MCP: `playwright/mcp_config.json` and `.\tools\Enable-PlaywrightMcp.ps1`.
- `Setup-Workspace.ps1` is first-run setup. `.\tools\Update-Kit.ps1` (workflow `/update-kit`) does `git pull --ff-only` and rebuilds primers, the kit index and the skills index when needed.
