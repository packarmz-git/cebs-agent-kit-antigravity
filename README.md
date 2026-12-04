# CEBS Agent Kit - Antigravity edition (1.1.48)

**New machine?** Follow the numbered, copy-paste setup guide: **[docs/SETUP.md](docs/SETUP.md)**. One command per block, Windows PowerShell 5.1.

A **single** Antigravity agent uses this kit's skills and knowledge base (no role or persona files). Packaged as an **Antigravity project**: open the folder and go.
It carries step-by-step skills, the CEBS / Pega knowledge base, templates, and every helper tool the kit has
(VersionOne, Pega rule export and review, Oracle read-only queries, API case creation, Dynatrace and tracer analysis, the
Playwright browser setup). Antigravity's own features do the rest: rules, skills, workflows, Agent Manager, MCP.

Memory, work items and credentials are **not** included. You start clean; the kit builds its own memory as you work.

## 1. What is in the folder

```
AGENTS.md                      pointer for agents to the orientation rule
README.md                      this file
GEMINI.example.md              template for your personal GEMINI.md (gitignored)
Setup-Workspace.ps1            one-time (re-runnable) setup script
config.template.json           config layout reference for the kit owner (devs get config.json from Marshal Packard)
config.example.json            kit defaults (read automatically; do not edit)
.agent/
  rules/00-cebs-orientation.md always-on, self-sufficient orientation (enough for a new chat)
  workflows/*.md               slash commands (/run-story, /write-spec, ...)
  skills/<name>/SKILL.md       specialized know-how the agent loads when it fits (self-contained)
  mcp_config.json              the Playwright MCP server entry (workspace copy)
kb/                            knowledge base (application, Pega, CEBS reference; kb/docs = source PDFs)
templates/                     spec, plan, test-case and API case templates
tools/                         PowerShell 5.1 helper scripts (plus tools/README.md)
docs/                          SETUP.md, CONTEXT-MAP.md, SKILLS-INDEX.md, pipeline, memory, API gotchas, kit-index.md
playwright/                    ready-made Playwright MCP configs
memory/TEAM-MEMORY.md          the one repo-managed team memory file (rules, fixes, tweaks)
memory/  work/  local/  dashboard/  feedback/   other runtime folders are yours and gitignored
```

## 2. Requirements (Windows)

- Antigravity, signed in.
- Windows PowerShell 5.1 (built in; no admin needed).
- Git for Windows (clone and updates).
- Node.js 18+ (`node`, `npx`) and Microsoft Edge for the Playwright browser.
- Network access to what you use: VersionOne, the Pega test environments (L1-L6), Oracle test databases, Dynatrace.

## 3. Clone and first run

The copy-paste walkthrough (one command per block) is **[docs/SETUP.md](docs/SETUP.md)**.

**First, get invited.** The repo is **private** (`https://github.com/marshal-packard_fedex/cebs-agent-kit-antigravity`), so you must be a
collaborator before you can clone or push:

1. Send Marshal Packard your FedEx GitHub username (the managed account ending in `_fedex`; sign in through FedEx SSO at
   `https://github.com/enterprises/fedex/sso` if you have not yet). You can ask for your `config.json` (section 5) in the same message.
2. Accept the collaborator invitation (email or `https://github.com/notifications`), then clone.

Summary: clone into a simple folder (not OneDrive-synced), allow local scripts (`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`), run `Setup-Workspace.ps1`, install the Playwright MCP server,
then in Antigravity use **File > Open Folder** on that clone. It is a plain workspace: nothing else to import.
The always-on rule `00-cebs-orientation` and the eight role rules show up in the workspace rules; the workflows and skills
are picked up from `.agent/`.

```powershell
git clone https://github.com/marshal-packard_fedex/cebs-agent-kit-antigravity.git
```

```powershell
cd cebs-agent-kit-antigravity
```

Before the first run, allow local scripts for your Windows user (one time, no admin; answer `Y`). Windows defaults to
`Restricted`, which fails with `running scripts is disabled on this system`:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

```powershell
Get-ExecutionPolicy -List
```

The `CurrentUser` row should show `RemoteSigned`. If Group Policy overrides it, run setup with
`powershell -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1` instead. Otherwise:

```powershell
.\Setup-Workspace.ps1
```

Setup-Workspace checks that `config.json` exists (it does not create it), creates the runtime folders, repairs the V1 settings, builds the
application and Pega primers (`local/instructions/`) and `docs/kit-index.md`, installs the free Oracle driver for `Db-Query`
(skip with `-NoDriver`), clones the CEBS API portal next to the kit (skip with `-NoApiPortal`), and checks Node.js. Every
step only warns on failure, and it can be run again at any time. Then continue with the Playwright browser (section 4),
your `config.json` from Marshal Packard (section 5), and a role (section 6). Optional personal notes: copy `GEMINI.example.md` to `GEMINI.md`.

## 4. Playwright MCP server

The agents browse Pega Dev Studio and the CEBS portal through the Playwright MCP server named `playwright`
(`@playwright/mcp` 0.0.84 via `npx`, Edge, `--caps=vision` + `--snapshot-boxes`). It opens its own Edge window. The agent signs in with `config.json` `pegaLogin`
(`.\tools\Get-ConfigValue.ps1`) on the non-LDAP `/prweb/` URL when a sign-in page appears; you only handle MFA / SSO device prompts. Use the LDAP `/prweb/PRWebLDAP1/` form only if needed; the agent then hands the window to you to log in. In Pega, the agent prefers screenshot + coordinate clicks (`browser_mouse_click_xy`) over a full page snapshot before every action.

Check what is ready:

```powershell
.\tools\Enable-PlaywrightMcp.ps1 -Check
```

Add the server (pick one):

- **Already there:** the workspace carries `.agent/mcp_config.json`. In Antigravity open the Agent panel > `...` > **MCP Servers** >
  **Manage MCP Servers** and check that `playwright` is listed and enabled; refresh it if not.
- **Paste:** MCP Servers > Manage MCP Servers > **View raw config**, merge in the content of `playwright/mcp_config.json`, save, refresh.
- **Script:** `.\tools\Enable-PlaywrightMcp.ps1 -Install` merges the single `playwright` entry into the Antigravity MCP config that exists (a `.bak-<stamp>`
  backup is written first, other servers are kept). `-Write` only writes `playwright\mcp_config.local.json` with absolute profile,
  `tmp\downloads`, and `playwright\browser.config.local.json` paths for you to paste (`downloadsPath` / `outputDir` resolved at
  `-Install`; the tracked `browser.config.json` is not rewritten). `-Browser chrome` switches the browser.
- Antigravity starts that server itself. The Edge window launches maximized at the real window size (no fixed viewport) and stays
  usable while it sits behind other windows. If `npx` is not found by Antigravity, use `playwright/mcp_config.windows-cmd.json` (`cmd /c npx ...`).

Test it with `/browser-check` (read-only): the agent opens the saved Pega URL, looks, searches Dev Studio and reports a count.
The first time an agent needs an environment it asks for that env's Pega URL once and saves it in `local/config.json`.
Rule exports land in Downloads, `<kit>\tmp\downloads`, `.playwright-mcp\` or the temp folder (GUID / extension-less PK files included); `Export-Rules.ps1` finds them. The default export prints the URL for the Playwright window and does not open the Windows default browser.

## 5. Local config and tokens

Nothing secret is in this package. Get your `config.json` from Marshal Packard and save it in the kit folder as `config.json` (next to `Setup-Workspace.ps1`; for example `%USERPROFILE%\Documents\cebs-agent-kit-antigravity\config.json`). Do not create it, copy it from `config.template.json`, or fill it in yourself. It stays on your machine (gitignored; `git pull` never overwrites it). Never commit it or paste it into a chat. If `.\tools\Kit-Health.ps1 -Config` reports something in it missing, send that line to Marshal Packard for an updated file. Environment URLs and other non-secret endpoints live in `config/environments.json` (shared, git-tracked; never edit it locally). Dynatrace and Octane are used in the Playwright UI (no API token required).

For reference, what the file holds:

| What | Where it lives | Provided by |
|---|---|---|
| Oracle test DB (L1/L3/L4/L6 connect + user are kit defaults; password in config.json) | `config.json` (`environments.<env>.db.password`). Fallback: `local/secrets/db.json` (DPAPI) | Marshal Packard (in your `config.json`); `.\tools\Db-Query.ps1 -Check` shows status |
| Dynatrace (NPE tenant and `pcf-fedex-eai` / `pcf-eai: 3534799` segment are kit defaults; API is rejected) | `config.json` (`dynatrace.tenantUrl`) | Playwright UI flow (skill `dynatrace-test-check`): open the tenant, hand off sign-in, query Logs, summarize with a screenshot. A token is not required. |
| V1 personal access token | `config.json` (`versionOne.token`). Silent fallback: leftover env var or `local/secrets/v1.json` | Marshal Packard (in your `config.json`). The same token attaches the design plan, test cases and AI code review when each is written or revised (the V1 user needs permission to add and update attachments) |
| Octane workspace (UI only; no API key) | `config.json` `octane` (baseUrl, sharedSpaceId `642011`, workspaceId `6006`) | already defaulted; open in Playwright (skill `octane-browser`, workflow `/octane`). The agent hands off sign-in and waits until you say you are done, then looks up, comments or updates items in the UI. |
| CEBS API client (optional per-env L1 / L3 / L4 / L6) | `config.json` (`cebsApi`), or leftover user environment variables / `local/secrets/api.json` | Marshal Packard (in your `config.json`) |
| Pega login (username + password) | `config.json` `pegaLogin.username` / `pegaLogin.password`. Silent fallback: leftover `local/secrets/pega.json` | Marshal Packard (in your `config.json`). Create the `xxxxx_Bot` operator in each environment you use (L1, L3, L4, L6) with the same password, or the default password `install`, so this one `pegaLogin` works everywhere. If you keep per-environment logins, use that same shared password in each. The agent signs in with it on the non-LDAP `/prweb/` URL without asking; MFA / SSO device prompts stay yours. Use the LDAP `/prweb/PRWebLDAP1/` form only if needed; the agent then hands the window to you. |
| Pega application alias | `config.json` `pegaApp` (the part after `/prweb/app/` in the Dev Studio URL) | Marshal Packard (in your `config.json`); placeholders count as unset. Exports need it. |
| Your V1 team and team code | `local/user.json` | `.\tools\V1.ps1 List-Teams` then `Set-Team` |
| Pega URLs and other env endpoints | `config/environments.json` (shared, git-tracked) | maintained centrally; `/update-kit` picks up changes; never edit it locally. Prefer the non-LDAP `/prweb/` form; both `/prweb/` and `/prweb/PRWebLDAP1/` are accepted. A URL still listed in `config.json` is ignored. For a personal test, use `localOverrides`. |
| Pega / SSO session | the Playwright Edge profile (kept by Playwright MCP on your PC; `-Write` pins it under `.sessions/playwright`) | you, in the browser window |

`.\tools\Kit-Health.ps1 -Config` reports what is still missing (no secret values). Never paste a token or password into a conversation.

## 6. Starting a role and using the kit

**Start work:** File > Open Folder, then a new conversation, and describe the task. Type `/` for workflows.
There are no `@role-*` files. The always-on orientation rule, [docs/CONTEXT-MAP.md](docs/CONTEXT-MAP.md) (which skill, tools, KB and workflow to load), `memory/TEAM-MEMORY.md` (team rules) and `GEMINI.md` (your personal memory, auto-loaded) make a brand-new chat fully capable without prior conversation memory. Work can continue in the same chat; open a new chat for a clean side task.

`GEMINI.md` lives at the workspace root (gitignored). A global file may also exist at `~/.gemini/GEMINI.md` (Windows: `%USERPROFILE%\.gemini\GEMINI.md`); the workspace file wins on a conflict. `Setup-Workspace.ps1` creates the workspace file from `GEMINI.example.md` if it is missing. The agent appends durable user-specific notes there (preferences, environment specifics, recurring fixes, current work) and prunes stale items. Team-wide rules go in `memory/TEAM-MEMORY.md`.

The skill catalog is [docs/SKILLS-INDEX.md](docs/SKILLS-INDEX.md) (kept current in the repo; `.\tools\Audit-Skills.ps1` checks it).

**Workflows** (type `/` in the chat):

| Command | What it does |
|---|---|
| `/analyze-tracer` | Analyze the latest Pega tracer |
| `/app-check` | Quiz: 5 questions on the application from the primer, to check the agent knows it |
| `/browser-check` | Read-only check of the fastest-path Pega browser loop on your playwright Edge window (MCP only) |
| `/execute-tests` | Execute test cases after review approval |
| `/export-and-review` | Export my rules and review them |
| `/export-branch-rules` | Export every rule in a Pega branch by branch id (BEFORE base + AFTER branch copies, or AfterOnly) |
| `/generate-test-cases` | Turn the AC into test cases |
| `/kb-question` | Answer from the knowledge base with citations |
| `/new-work-item` | Set up a work item from VersionOne for the ID(s) I name |
| `/report-issue` | Report a kit bug or request a feature (sanitized issue on the team repo, posted only after you say yes) |
| `/resume-story` | Show where a story is and continue it |
| `/review-export` | Review the latest rule export |
| `/rule-export` | Export Pega rules as XML (Export-Rules) and review them, for an item or ad hoc |
| `/run-story` | Run a story end to end in this conversation |
| `/octane` | Open ALM Octane in the Playwright Edge window and do a named UI task |
| `/split-dev-tasks` | Write the PR plan and split balanced tasks |
| `/story-intake` | First-run checks, intake of a VersionOne story or defect (AC, files, confirmed decisions), then the intake gate |
| `/sync-sprint-from-v1` | List my team's current sprint items (numbered) and set up folders only for the ones I pick |
| `/triage-defect` | Triage a failure into a defect |
| `/update-kit` | Pull the latest kit from git and reload the rules, team memory and skills into this chat |
| `/write-spec` | Write the design spec |

**Skills** (`.agent/skills/`, loaded by the agent when they fit): `cebs-api-cases`, `code-review`, `db-query`, `defect-triage`, `dev-build`, `dev-tasks`, `dynatrace-test-check`, `export-branch-rules`, `fastest-source`, `intake`, `kb-search`, `kit-feedback`, `memory`, `pega-portal-browser`, `pega-research`, `qa-testing`, `rule-export`, `story-flow`, `test-data`, `tracer-analysis`, `versionone`, `work-item`.

**A story end to end:** `/run-story B-1234567`. The `story-flow` skill loops `.\tools\Pipeline.ps1 Next` -> the matching skill
for that stage -> a one-line result, through intake, test cases, spec, plan, build, review, test data, sign-off and
QA execution, and stops only for what needs you (a sign-in, an approval, a missing URL, delete / merge steps). `/resume-story <ID>`
continues one (including from a new chat; files on disk are the source of truth). Details: `docs/pipeline.md`.

**Fast questions** need no pipeline: just ask; the `fastest-source` skill picks the quickest real source (files, KB, one scripted
call, browser last). **Knowledge base:** `kb/` (and `.\tools\Search-KB.ps1 -Query "..."` with page references).

## 7. Tools

Every script is a normal PowerShell 5.1 script in `tools/`; run them in the terminal from the kit folder:

```powershell
.\tools\<Name>.ps1 <args>
```

`tools/README.md` lists them all: `V1` (VersionOne), `Memory` (work items, notes, task board), `Pipeline` (stages and gates),
`Export-Rules` / `Export-BranchRules` / `Review-RuleExport` (Pega rule XML), `Db-Query` (Oracle, read-only), `Api-Case` / `New-ApiCase` /
`Api-Spec` (CEBS API), `Analyze-Tracer`, `Dynatrace`, `Search-KB` / `Import-KnowledgeBase`, `Build-AppPrimer`, `Build-KitIndex`,
`Update-Dashboard`, `Kit-Health`, `Audit-Skills`, `Share-Learnings`, `Log-KbGap` / `Report-KitBug` / `Show-KitFeedback` and more. The agent uses them as helpers; nothing forces a wrapper.
`docs/kit-index.md` is the generated index of all of it.

All work is on the **test environments L1-L6**. Production hosts are refused by the tools.

Rule lookups (1.1.46) return the latest version of each rule by default, look several rules up in one batched query and
cap searches at 20 rows (`Db-Query.ps1 -RuleName ...`; older versions or branch copies only when the task needs them).

**KB gaps and kit bugs (1.1.47: in the repo).** Before researching a topic the agent checks `kb/gaps/`
(`Log-KbGap.ps1 -Search '<words>'`) and reuses earlier findings. When it finds an answer the KB should have held, it logs a
gap WITH its findings, ready to drop into the KB: the answer, how it was found (exact queries, rule names, classes, tables,
file paths, steps), caveats, the env and version, and a proposed KB text block with the target KB file and section
(`-Findings`, `-HowFound`, `-ProposedKbText`, `-KbTarget`, or `-FindingsFile`). New findings on an open topic are appended
to that file (dated, with initials). A kit tool that failed or misbehaved is filed with `Report-KitBug.ps1`. Each entry is
one markdown file in the repo, `kb/gaps/` or `kit-bugs/`, published like Update-TeamScope (that file only, push to main,
else a branch and PR link). Offline or no access: queued in `local/kit-feedback-queue/` until Kit-Health or the daily run
publishes it. Kit-Health shows the open counts; `Show-KitFeedback.ps1` lists open gaps by proposed KB target and bugs by
tool; `Log-KbGap.ps1 -Resolve <file> -KbCommit <sha> -KbFile '<KB file, section>'` closes a gap once the KB has it.

## 8. Where to add rules, fixes, and notes

| Kind | Where | Who sees it |
|---|---|---|
| Team-wide rules, fixes, behavior tweaks | `memory/TEAM-MEMORY.md` (commit and push) | everyone, after they update the kit |
| New or changed skills, role rules, workflows, tools, KB, usage docs | `.agent/`, `tools/`, `kb/`, `README.md`, `docs/` (commit and push) | everyone, after they update the kit |
| Your personal notes and local rules (auto-loaded every chat) | `GEMINI.md` at the workspace root (created from `GEMINI.example.md`; optional global `~/.gemini/GEMINI.md`) | only you; gitignored |
| Tokens, work items, personal memory, dashboard, feedback | `config.json`, `GEMINI.md`, `local/`, `work/`, `memory/` (except `TEAM-MEMORY.md`), `dashboard/`, `feedback/outbox` | only you; gitignored |

Do not put secrets in any repo-managed file, including `TEAM-MEMORY.md`.

## 9. Updating the kit

Because this is a git clone, updates are a fast-forward pull. User-specific files are gitignored, so the pull does not touch them
and does not stash anything.

```powershell
.\tools\Update-Kit.ps1 -Check
.\tools\Update-Kit.ps1
```

Or in a conversation: `/update-kit` (recommended). It pulls, reports the commits and files that changed, rebuilds the local
primers, and has the agent re-read the rules, team memory and changed skills so the current chat uses the new versions. If `CHANGES.md` lists **Actions for agents** for any version you skipped, the agent runs those next in order and gives you one combined summary (and asks you if a credential must be refreshed; never paste secrets into the chat). If `local\applied-version` is missing, catch-up starts at 1.1.33. If you have local changes to *tracked* files
(for example an unpublished edit to `TEAM-MEMORY.md`), the pull is refused so nothing is overwritten; commit or move those first.

`Setup-Workspace.ps1` writes `local\daily-kit-update.automation.md` and prints steps to create a daily 07:00 Antigravity Automation if one does not already exist (see `docs/SETUP.md`). If the automation exists but is still paused, setup, Kit-Health, and `/update-kit` print `AGENT: PROMPT-ENABLE-AUTOMATION` so the agent reminds you to open the Automations tab, turn it on, run a test, and approve permissions. Optional fallback, this PC only: a Windows scheduled task (07:00, your Windows user, no admin) that runs `Update-Kit.ps1` only:

```powershell
.\Setup-Workspace.ps1 -RegisterDailyUpdate
.\Setup-Workspace.ps1 -UnregisterDailyUpdate
```

Agents will suggest an update when `Update-Kit.ps1 -Check` says the last successful pull was more than a day ago, or the clone is behind.

Kit owners cutting a release: bump the version, add a `CHANGES.md` entry, and include an **Actions for agents** section when the pull needs follow-up work (template and examples: `docs/RELEASE.md`). Team leads can also push `team/<CODE>/SCOPE.md` (Pega Pioneers: `team/PP/SCOPE.md`) before the daily call; the repo is public, so that file holds only IDs, short neutral titles, priority, owner and links (see `team/README.md` and `docs/RELEASE.md`).

## 10. Settings and troubleshooting

- `config.json` (from Marshal Packard; yours, gitignored, never overwritten by git pull; do not edit it) holds Pega URLs, allowed hosts, pipeline limits and V1 fields.
- Update the KB from a folder of source documents: `.\tools\Import-KnowledgeBase.ps1 -Source "C:\path\to\CEBS KB"` (then commit the KB if it should be shared).
- `Repository not found`, 403 or 404 on clone, fetch or push: you are not invited yet or have not accepted the invitation, or git is not using your FedEx GitHub account. Send Marshal Packard your FedEx GitHub username (ends in `_fedex`), accept the invitation (email or `https://github.com/notifications`), and try again (section 3).
- Pause every agent: create an empty file named `STOP` in the kit folder; delete it to continue.
- Dashboard: `.\tools\Update-Dashboard.ps1 -Action Render` writes `dashboard/index.html`.
- `.\tools\Kit-Health.ps1` is a quick self-check (add `-Config` for the credentials / setup report only). `.\tools\Audit-Skills.ps1` refreshes `docs/SKILLS-INDEX.md` and `docs/CONTEXT-MAP.md`.
- If your Antigravity build does not list the rules / workflows / skills, rename the `.agent` folder to `.agents` (both spellings exist
  across versions); the tools do not depend on the name.
- Antigravity reads up to 24 KB per rule file; every rule here is far below that (largest about 6 KB).
- Kit problems or ideas: `/report-issue` drafts a sanitized issue; nothing is posted without your confirmation.

## 11. Not in the repo (on purpose)

`GEMINI.md`, `config.json`, anything under `local/` (tokens, DB connection, Pega login, URLs, last-update stamp), work items, per-user memory,
dashboard output, feedback outbox, Pega exports, tracers and sign-in sessions. These stay on your machine. The only memory file
in the repo is `memory/TEAM-MEMORY.md`.
