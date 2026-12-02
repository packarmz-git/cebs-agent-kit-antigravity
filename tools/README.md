# tools - PowerShell 5.1 scripts

Run as `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\<Script>.ps1` from the kit folder (Windows PowerShell 5.1; `Setup-Workspace.ps1` unblocks them once).
Built-in .NET only, ASCII sources. `Get-Help .\tools\<Script>.ps1 -Full` for parameters.

| Script | Purpose |
|---|---|
| `Memory.ps1` | Work items (nested `work/<Team>/<PI>/<Kind>/<ID>`, `Migrate-Work` for old flat folders), memory, inbox, journal, task board, rule locks, `Url` shared URL registry (`memory/shared/urls.json`) |
| `Pipeline.ps1` | Stage state and gates in `<item>/pipeline.md`; `Phase -Id <ID> [-Set <phase>]` phase tracker (`<item>/status.json`; merged/deployed need `-UserOk` + PPM evidence); `Set -Id <ID> -RulesetVersion/-TargetRelease/...` user-confirmed decisions; `ReleaseRow -Id <ID>` release table row (`work/<Team>/Releases/`) |
| `V1.ps1` / `V1.psm1` | VersionOne REST (read; writes need `-Confirm`). `List-Teams` / `Set-Team -Pick n`, `Get-OpenWork` / `Sync-Sprint` list only (max 25), `To-WorkItem` for named IDs only (a story/defect also files its parent feature, context-only siblings and `feature-context.md`) |
| `Setup-Tokens.ps1` | Set/check/remove personal V1_TOKEN / DT_TOKEN / DT_PLATFORM_TOKEN / DT_CLIENT_ID + DT_CLIENT_SECRET / OCTANE_CLIENT_ID + OCTANE_CLIENT_SECRET / CEBS_API_CLIENT_ID + CEBS_API_CLIENT_SECRET (`-Name API [-ApiEnv L1|L3|L4|L6]`; secure masked popup; agents may run `-Name V1|DT|DTPLATFORM|DTOAUTH|OCTANE|API` / `-Check`) |
| `Api-Case.ps1` | CEBS case API in L1 (non-APIM) / L3 / L4 / L6: OAuth2 client-credentials token, `-Operation <operationId>` (from the local spec) or `-Path`, `-BodyFile`, `-DryRun` (redacted request, no network); saves redacted request/response to `<item>/test-data/api/`; never Prod |
| `Db-Query.ps1` | Read-only Oracle SQL on L1-L6 (never Prod): one SELECT / WITH / EXPLAIN PLAN FOR / DESCRIBE; session READ ONLY + rollback; `-MaxRows` 200, `-TimeoutSec` 60; connection via the secure popup into `local/secrets/db.json` (DPAPI); `-Check`, `-Reset -ConfirmReset` (user only; `.bak1..3` kept), connect string forms incl. SQL Developer's `ldap://.../<service>,cn=OracleContext`, `-InstallDriver` (free Oracle.ManagedDataAccess from nuget.org); `-Item <ID> -Csv` |
| `Dynatrace.ps1` | token auto-detect (classic DT_TOKEN, Grail DT_PLATFORM_TOKEN or OAuth client); no token = BROWSER FALLBACK (DQL + Notebooks link + steps) and `Summarize -InputFile <rows>`. read-only Dynatrace check of a test run (L1-L6, never Prod): `Check` pulls problems, ERROR/WARN logs and events for the test window on the target host (Environment API v2, DT_TOKEN), prints counts, test-id matches first, top error signatures; writes `<item>\dynatrace\dt-*.md` + `.json`. `Start` / `Stop` mark the window (Api-Case marks it). Module: `Get-DtTestErrors` |
| `Build-AppPrimer.ps1` | Application primer `local/instructions/app-primer.instructions.md` and the Pega primer from the local KB (case types, flows, rulesets, naming, L1-L6, glossary, links); capped; Setup-Workspace runs it; `/app-check` |
| `Build-KitIndex.ps1` | Regenerates `docs/kit-index.md` (skills, workflows, roles, tools; `-Check` = stale?) |
| `Sync-ApiPortal.ps1` | Clone / `pull --ff-only` the API portal next to the kit (config `apiPortalPath`, `apiPortalRepo`), link `local\api-spec`; `-Check`; a failure only warns |
| `Kit-Health.ps1` | Read-only health: primers, Oracle driver, stale kitVersion in config (exit 1 if problems) |
| `Audit-Skills.ps1` | List and audit `.agent/skills`: frontmatter, referenced tools/KB/workflows, duplicates; `-Write` (default) regenerates `docs/SKILLS-INDEX.md` and `docs/CONTEXT-MAP.md` from `tools/context-map.json`; `-Check` audits only |
| `../Setup-Workspace.ps1` | One-time, re-runnable setup: unblock scripts, config.json, runtime folders, V1 config repair, primers, `docs/kit-index.md`, Oracle driver (`-NoDriver`), API portal (`-NoApiPortal`), Playwright check, Audit-Skills, Kit-Health; creates GEMINI.md from the example if missing; optional `-RegisterDailyUpdate` / `-UnregisterDailyUpdate` |
| `Update-Kit.ps1` | Pull the latest kit (`git pull --ff-only`): `-Check` reports branch, last update stamp and whether the clone is behind; default applies the pull, prints commits and files, rebuilds primers and `docs/kit-index.md` when those changed. Never stashes or touches gitignored files. Workflow `/update-kit` |
| `Octane.ps1` | ALM Octane read-only lookups: `Test-Auth`, `Get-Item -Id`, `Find-ByV1 -BacklogId` (API-key sign-in; **untested until live access**) |
| `Enable-PlaywrightMcp.ps1` | Playwright MCP (`@playwright/mcp` via npx, `--caps=vision --snapshot-boxes`, Edge): `-Check` (Node.js + MCP config files), `-Write` (writes `playwright\mcp_config.local.json` with absolute profile/output paths), `-Install` (merges into an existing Antigravity MCP config, with a backup), `-PerRole` (extra disabled per-role servers), `-Browser` |
| `Open-PegaSession.ps1` | Prints the env Pega URL (`-Env L1..L6`, asked once) and how to open it in the Playwright browser; `-External` = Edge with a separate profile per agent (`.sessions/<agent>`) |
| `Export-Rules.ps1` | Rule XML export via the shared browser tab into `<item>/exports/` (skips rules marked `new` in the rules inventory; `-External` for Edge) |
| `Export-BranchRules.ps1` | list/export every rule in a Pega branch by branch id (Db-Query + Export-Rules); BEFORE+AFTER by default, `-AfterOnly` / `-ListOnly` / `-Review` |
| `Review-RuleExport.ps1` | Static review of exported rules |
| `Analyze-Tracer.ps1`, `Get-LatestTracer.ps1` | Tracer summaries |
| `Import-KnowledgeBase.ps1`, `Search-KB.ps1`, `Convert-PdfToText.ps1`, `_Pdf.ps1` | KB import (incremental: SHA-256 per doc, `kb\manifest.json`, keyword auto-assign, UNASSIGNED list; `-Full`, `-Prune`; `[n/N]` progress per doc; PDFs via .NET first, Word only with `-UseWordForPdf`, 120 s timeout that kills only its own Word) and search (doc name + page) |
| `Update-Dashboard.ps1` | Renders `dashboard/index.html` (Team > PI > feature grid with phase checkmarks) and `dashboard/items/<ID>.md` |
| `New-KitIssue.ps1` | Sanitized kit bug/feature issue: draft by default, posts only with `-Confirm` (gh, else `feedback/outbox`; `-Flush -Confirm`) |
| `_Common.ps1` | Shared helpers, config defaults, atomic writes, file locks, host allowlist, token redaction |
| `node/` | Optional PDF extractor (needs FOSS approval) |
