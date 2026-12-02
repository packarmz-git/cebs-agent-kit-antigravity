# CEBS Agent Kit - Antigravity edition (1.1.23)

Eight AI working roles for the FedEx CEBS Pega application, packaged as an **Antigravity project**: open the folder and go.
It carries the roles, step-by-step skills, the CEBS / Pega knowledge base, templates, and every helper tool the kit has
(VersionOne, Pega rule export and review, Oracle read-only queries, API case creation, Dynatrace and tracer analysis, the
Playwright browser setup). Antigravity's own features do the rest: rules, skills, workflows, Agent Manager, MCP.

Memory, work items and credentials are **not** included. You start clean; the kit builds its own memory as you work.

## 1. What is in the folder

```
AGENTS.md                      pointer for agents to the orientation rule
README.md                      this file
GEMINI.example.md              template for your personal GEMINI.md (gitignored)
Setup-Workspace.ps1            one-time (re-runnable) setup script
config.example.json            default settings (copied to config.json by the setup)
.agent/
  rules/00-cebs-orientation.md always-on: what the project is, where everything lives, how to work
  rules/role-<key>.md          the 8 roles (start one with an @-mention)
  workflows/*.md               slash commands (/run-story, /write-spec, ...)
  skills/<name>/SKILL.md       step-by-step procedures the agents load when they fit
  mcp_config.json              the Playwright MCP server entry (workspace copy)
kb/                            knowledge base (application, Pega, CEBS reference; kb/docs = source PDFs)
templates/                     spec, plan, test-case and API case templates
tools/                         PowerShell 5.1 helper scripts (plus tools/README.md)
docs/                          pipeline, memory, API gotchas, generated kit-index.md
playwright/                    ready-made Playwright MCP configs
memory/TEAM-MEMORY.md          the one repo-managed team memory file (rules, fixes, tweaks)
memory/  work/  local/  dashboard/  feedback/   other runtime folders are yours and gitignored
```

## 2. Requirements (Windows)

- Antigravity, signed in.
- Windows PowerShell 5.1 (built in; no admin needed).
- Node.js 18+ (`node`, `npx`) and Microsoft Edge for the Playwright browser.
- Network access to what you use: VersionOne, the Pega test environments (L1-L6), Oracle test databases, Dynatrace.
- Optional: `git` (API portal clone), `gh` (kit issues).

## 3. Clone (preferred) and first run

The kit lives in a private GitHub repo, so you can pull updates and so team rules can be edited in one place.
You need access (ask the repo owner to add you).

1. Clone into a simple work folder (not a OneDrive-synced folder), then open it:

   ```powershell
   git clone https://github.com/packarmz-git/cebs-agent-kit-antigravity.git
   cd cebs-agent-kit-antigravity
   ```

   In Antigravity: **File > Open Folder** and choose that folder. It is a plain workspace: nothing else to import.
   The always-on rule `00-cebs-orientation` and the eight role rules show up in the workspace rules; the workflows and skills
   are picked up from `.agent/`.

   A zip of the same tree is also published if you cannot clone; Open Folder on the unzipped directory works, but you will
   not receive `git pull` updates until you clone (or add this repo as the remotes' origin).

2. In a terminal in that folder (Antigravity's terminal is fine) run the setup once:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1
   ```

   It unblocks the scripts, creates `config.json` and the runtime folders, repairs the V1 settings, builds the application and
   Pega primers (`local/instructions/`) and `docs/kit-index.md`, installs the free Oracle driver for `Db-Query` (skip with `-NoDriver`),
   clones the CEBS API portal next to the kit (skip with `-NoApiPortal`), checks Node.js and prints what is left. Every step
   only warns on failure, and it can be run again at any time.
3. Set up the Playwright browser (section 4) and your personal tokens (section 5).
4. Start a role (section 6). Optional personal notes: copy `GEMINI.example.md` to `GEMINI.md` and edit that copy.

## 4. Playwright MCP server

The agents browse Pega Dev Studio and the CEBS portal through the Playwright MCP server named `playwright`
(`@playwright/mcp` 0.0.84 via `npx`, Edge, vision + snapshot-boxes). It opens its own Edge window; **you sign in to Pega
there yourself** (the agents never type credentials) and the agent waits.

Check what is ready:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Enable-PlaywrightMcp.ps1 -Check
```

Add the server (pick one):

- **Already there:** the workspace carries `.agent/mcp_config.json`. In Antigravity open the Agent panel > `...` > **MCP Servers** >
  **Manage MCP Servers** and check that `playwright` is listed and enabled; refresh it if not.
- **Paste:** MCP Servers > Manage MCP Servers > **View raw config**, merge in the content of `playwright/mcp_config.json`, save, refresh.
- **Script:** `tools\Enable-PlaywrightMcp.ps1 -Install` merges the entry into the Antigravity MCP config that exists (a `.bak-<stamp>`
  backup is written first, other servers are kept). `-Write` only writes `playwright\mcp_config.local.json` with absolute profile
  and download folders for you to paste. `-Browser chrome` switches the browser.
- **Two roles in parallel:** `-Install -PerRole` (or `-Write -PerRole`) adds disabled `playwright-<role>` servers, each with its own
  browser profile; enable one per extra role. Keep the whole workspace under Antigravity's 100-MCP-tool limit - leave unused servers off.
- If `npx` is not found by Antigravity, use `playwright/mcp_config.windows-cmd.json` (`cmd /c npx ...`).

Test it with `/browser-check` (read-only): the agent opens the saved Pega URL, looks, searches Dev Studio and reports a count.
The first time an agent needs an environment it asks for that env's Pega URL once and saves it in `local/config.json`.
Rule exports land in Downloads, `.playwright-mcp\` or the temp folder; `Export-Rules.ps1` finds them.

## 5. Credentials and tokens (same as the kit)

Nothing secret is in this package, and none of it is ever written into the workspace files.

| What | Where it lives | Set with |
|---|---|---|
| V1 token (`V1_TOKEN`) | your Windows user environment variables | `tools\Setup-Tokens.ps1 -Name V1` (masked popup), or ask the Business Lead / `/setup-tokens` |
| Dynatrace (`DT_TOKEN`, `DT_PLATFORM_TOKEN` or `DT_CLIENT_ID` + `DT_CLIENT_SECRET`) | user environment variables | `-Name DT`, `DTPLATFORM`, `DTOAUTH` (none = browser fallback) |
| Octane (`OCTANE_CLIENT_ID` / `_SECRET`) | user environment variables | `-Name OCTANE` (optional) |
| CEBS API client (`CEBS_API_CLIENT_ID` / `_SECRET`, optional `_L1/_L3/_L4/_L6`) | user environment variables | `-Name API -ApiEnv L3` (optional) |
| Oracle test DB connection | `local/secrets/db.json`, encrypted for your Windows user (DPAPI) | secure popup the first time `tools\Db-Query.ps1` runs; `-Check` shows status |
| Your V1 team and team code | `local/user.json` | Business Lead: `tools\V1.ps1 List-Teams` then `Set-Team` |
| Pega URLs per environment | `local/config.json` (`pegaUrls`) | asked once by the agent (`tools\Memory.ps1 Pega-Url`) |
| Pega / SSO sign-in | the Playwright Edge profile (kept by Playwright MCP on your PC; `-Write` pins it under `.sessions/playwright`) | you, in the browser window |

`tools\Setup-Tokens.ps1 -Check` lists what is set (last four characters only). Restart Antigravity after setting a token so its
terminal sees it. Never paste a token into a conversation.

## 6. Starting a role and using the kit

**A role** is a rule file. Start a conversation and `@`-mention it:

| Mention | Role |
|---|---|
| `@role-businesslead` | Business Lead: VersionOne intake (scope, AC, attachments), sprint lists, running a story end to end |
| `@role-qa` | QA Lead: test cases from AC, test runs with evidence, acceptance |
| `@role-architect` | Architect: design spec, read-only Pega research, rules inventory |
| `@role-pegadevlead` | Pega Dev Lead: design plan, dev plan, task split, building rules, check-in |
| `@role-pegadev` | Pega Dev: builds rules from the task board, exports for review |
| `@role-codereview` | Code Review: independent review of exports and branches |
| `@role-defects` | Defects: reproduction, tracer / Dynatrace analysis, defect items |
| `@role-testdata` | Test Data: synthetic data specs and API test cases |

Example first conversation: `@role-businesslead Set me up, then take story B-1234567 through intake.`
Without a mention the agent acts as a general CEBS engineer using the orientation rule. Role rules are manual on purpose, so one
conversation is one role; for parallel work open another conversation (Agent Manager) and mention the other role there.

**Workflows** (type `/` in the chat):

| Command | What it does |
|---|---|
| `/analyze-tracer` | Analyze the latest Pega tracer |
| `/app-check` | Quiz: 5 questions on the application from the primer, to check the agent knows it |
| `/browser-check` | Read-only check of the see-and-click browser loop on your playwright Edge window (MCP only) |
| `/execute-tests` | Execute test cases after review approval |
| `/export-and-review` | Export my rules and send them to Code Review |
| `/export-branch-rules` | Export every rule in a Pega branch by branch id (BEFORE base + AFTER branch copies, or AfterOnly) |
| `/generate-test-cases` | Turn the AC into test cases |
| `/kb-question` | Answer from the knowledge base with citations |
| `/new-work-item` | Set up a work item from VersionOne for the ID(s) I name |
| `/report-issue` | Report a kit bug or request a feature (sanitized issue on the team repo, posted only after you say yes) |
| `/resume-story` | Show where a story is and continue it |
| `/review-export` | Review the latest rule export |
| `/rule-export` | Export Pega rules as XML (Export-Rules) and review them, for an item or ad hoc |
| `/run-story` | Run a story end to end as the coordinator |
| `/setup-tokens` | Check personal V1 / Dynatrace / Octane tokens |
| `/split-dev-tasks` | Write the PR plan and split balanced tasks |
| `/story-intake` | Business Lead: first-run checks, intake of a VersionOne story or defect (AC, files, confirmed decisions), then the intake gate |
| `/sync-sprint-from-v1` | List my team's current sprint items (numbered) and set up folders only for the ones I pick |
| `/triage-defect` | Triage a failure into a defect |
| `/update-kit` | Pull the latest kit from git (skills, KB, team memory, tools) and rebuild primers if needed |
| `/write-spec` | Write the design spec |

**Skills** (`.agent/skills/`, loaded by the agent when they fit): `cebs-api-cases`, `code-review`, `db-query`, `defect-triage`, `dev-build`, `dev-tasks`, `dynatrace-test-check`, `export-branch-rules`, `fastest-source`, `intake`, `kb-search`, `kit-feedback`, `memory`, `pega-portal-browser`, `pega-research`, `qa-testing`, `rule-export`, `story-flow`, `test-data`, `tracer-analysis`, `versionone`, `work-item`.

**A story end to end:** `/run-story B-1234567` (Business Lead). The `story-flow` skill loops `tools\Pipeline.ps1 Next` ->
the stage in the owning role -> a one-line result, through intake, test cases, spec, plan, build, review, test data, sign-off and
QA execution, and stops only for what needs you (a sign-in, an approval, a missing URL, delete / merge steps). `/resume-story <ID>`
continues one. Long stages can run in their own conversation with a handoff; coordination is through files in the item folder
(task board, inbox, status). Details: `docs/pipeline.md`.

**Fast questions** need no pipeline: just ask; the `fastest-source` skill picks the quickest real source (files, KB, one scripted
call, browser last). **Knowledge base:** `kb/` (and `tools\Search-KB.ps1 -Agent <key> -Query "..."` with page references).

## 7. Tools

Every script is a normal PowerShell 5.1 script in `tools/`; run them in the terminal from the kit folder:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\<Name>.ps1 <args>
```

`tools/README.md` lists them all: `V1` (VersionOne), `Memory` (work items, notes, task board), `Pipeline` (stages and gates),
`Export-Rules` / `Export-BranchRules` / `Review-RuleExport` (Pega rule XML), `Db-Query` (Oracle, read-only), `Api-Case` / `New-ApiCase` /
`Api-Spec` (CEBS API), `Analyze-Tracer`, `Dynatrace`, `Octane`, `Search-KB` / `Import-KnowledgeBase`, `Build-AppPrimer`, `Build-KitIndex`,
`Update-Dashboard`, `Agent-Status`, `Share-Learnings`, `New-KitIssue` and more. The agents use them as helpers; nothing forces a wrapper.
`docs/kit-index.md` is the generated index of all of it.

All work is on the **test environments L1-L6**. Production hosts are refused by the tools.

## 8. Where to add rules, fixes, and notes

| Kind | Where | Who sees it |
|---|---|---|
| Team-wide rules, fixes, behavior tweaks | `memory/TEAM-MEMORY.md` (commit and push) | everyone, after they update the kit |
| New or changed skills, role rules, workflows, tools, KB, usage docs | `.agent/`, `tools/`, `kb/`, `README.md`, `docs/` (commit and push) | everyone, after they update the kit |
| Your personal notes and local rules | `GEMINI.md` (copy from `GEMINI.example.md`) | only you; gitignored |
| Tokens, Pega URLs, work items, per-user memory, dashboard, feedback | `config.json`, `local/`, `work/`, `memory/agents/`, `memory/shared/`, `dashboard/`, `feedback/outbox` | only you; gitignored |

Do not put secrets in any repo-managed file, including `TEAM-MEMORY.md`.

## 9. Updating the kit

Because this is a git clone, updates are a fast-forward pull. User-specific files are gitignored, so the pull does not touch them
and does not stash anything.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Update-Kit.ps1 -Check
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Update-Kit.ps1
```

Or in a conversation: `/update-kit`. The script reports the commits and files that changed, then rebuilds the primers and
`docs/kit-index.md` when the knowledge base, skills, tools or docs changed. If you have local changes to *tracked* files
(for example an unpublished edit to `TEAM-MEMORY.md`), the pull is refused so nothing is overwritten; commit or move those first.

Optional, this PC only: register a daily scheduled task (07:00, your Windows user, no admin) that runs the same script:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1 -RegisterDailyUpdate
powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1 -UnregisterDailyUpdate
```

Agents will suggest an update when `Update-Kit.ps1 -Check` says the last successful pull was more than a day ago, or the clone is behind.

## 10. Settings and troubleshooting

- `config.json` (created from `config.example.json`; yours, never shared) holds Pega URLs, allowed hosts, pipeline limits and V1 fields.
- Update the KB from a folder of source documents: `tools\Import-KnowledgeBase.ps1 -Source "C:\path\to\CEBS KB"` (then commit the KB if it should be shared).
- Pause every agent: create an empty file named `STOP` in the kit folder; delete it to continue.
- Dashboard: `tools\Update-Dashboard.ps1 -Action Render` writes `dashboard/index.html`.
- `tools\Agent-Status.ps1 Health` is a quick self-check.
- If your Antigravity build does not list the rules / workflows / skills, rename the `.agent` folder to `.agents` (both spellings exist
  across versions); the tools do not depend on the name.
- Antigravity reads up to 24 KB per rule file; every rule here is far below that (largest about 6 KB).
- Scripts blocked after a zip extract: run `Setup-Workspace.ps1` again (it unblocks them).
- Kit problems or ideas: `/report-issue` drafts a sanitized issue; nothing is posted without your confirmation.

## 11. Not in the repo (on purpose)

`GEMINI.md`, `config.json`, anything under `local/` (tokens, DB connection, URLs, last-update stamp), work items, per-user memory,
dashboard output, feedback outbox, Pega exports, tracers and sign-in sessions. These stay on your machine. The only memory file
in the repo is `memory/TEAM-MEMORY.md`.
