# CEBS Agent Kit - Antigravity package 1.1.23

Packaged for Google Antigravity from CEBS Agent Kit 1.1.23. Repo: https://github.com/packarmz-git/cebs-agent-kit-antigravity (private).

- Open the folder in Antigravity; the roles are rules (`.agent/rules/role-*.md`, activate with an @-mention), the commands are workflows (`.agent/workflows/*.md`, type `/<name>`), the skills are in `.agent/skills/` and the knowledge base in `kb/`.
- Same tools as the kit (`tools\*.ps1`), including VersionOne, the Pega rule export and review tools, SQLcl/Oracle read-only queries, the API case tools, Dynatrace and Octane lookups, the tracer analyser and the dashboard.
- Playwright MCP server setup: `playwright/mcp_config.json` (ready) and `tools\Enable-PlaywrightMcp.ps1`.
- `Setup-Workspace.ps1` is the first-run setup. `tools\Update-Kit.ps1` (workflow `/update-kit`) does `git pull --ff-only` and rebuilds primers / the kit index when needed. Optional daily scheduled task: `Setup-Workspace.ps1 -RegisterDailyUpdate`.
- Repo-managed memory is exactly one file: `memory/TEAM-MEMORY.md`. Per-user notes go in `GEMINI.md` (gitignored; see `GEMINI.example.md`). Work items, `config.json` and `local/` stay on the machine.
