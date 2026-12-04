# Setup instructions (Windows)

A numbered, copy-paste guide for a new machine. Use **Windows PowerShell 5.1** (already on Windows; no admin needed).
Paste **one command at a time**. Each command is in its own block. Do not put two commands on one line.

The longer reference (roles, tokens, tools, where to add rules) is in [README.md](../README.md).

## 1. Prerequisites

Install these if they are not already present, then confirm in a new PowerShell window:

- Git for Windows
- Node.js 18 or later (`node` and `npx` on PATH)
- Microsoft Edge
- Antigravity

```powershell
git --version
```

```powershell
node -v
```

You should see a Git version and a Node version (18 or later). Edge and Antigravity have no command-line check; open each once to confirm they are installed.

## 2. Clone the kit

The repo is **private**: `https://github.com/marshal-packard_fedex/cebs-agent-kit-antigravity`. Before you clone:

1. Sign into GitHub in the browser with your **FedEx GitHub account** through FedEx SSO: `https://github.com/enterprises/fedex/sso`.
2. Ask **Marshal Packard** to add that FedEx GitHub account as a collaborator on the repo, and accept the invitation.

Open PowerShell and go to your Documents folder (or another simple folder that is not OneDrive-synced):

```powershell
cd $HOME\Documents
```

```powershell
git clone https://github.com/marshal-packard_fedex/cebs-agent-kit-antigravity.git
```

If a GitHub sign-in window appears, sign in with your FedEx GitHub account (it goes through FedEx SSO). If the clone fails
with `Repository not found` (404) or `403`, you are not signed in with the FedEx account through SSO, or Marshal has not
added you as a collaborator yet; fix that, then run the `git clone` command again.

Already have a clone from the old public repo (`github.com/packarmz-git/...`)? `/update-kit`, Kit-Health and the daily
update re-point it once (`AGENT: KIT-REPO-MOVED`, `git remote set-url origin` to the URL above) and fetch; a 403 / 404
prints `AGENT: KIT-REPO-ACCESS` (sign in through FedEx SSO, ask Marshal for collaborator access).

## 3. First-run setup

```powershell
cd cebs-agent-kit-antigravity
```

Allow local scripts for your Windows user (one time, no admin needed). Windows defaults to `Restricted`, which blocks every `.ps1` with `Setup-Workspace.ps1 cannot be loaded because running scripts is disabled on this system`. Answer `Y` when asked:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

Check it. The `CurrentUser` row should show `RemoteSigned`:

```powershell
Get-ExecutionPolicy -List
```

If `Set-ExecutionPolicy` fails or the check shows a Group Policy override (a `MachinePolicy` or `UserPolicy` row that is not `Undefined`), skip it and run setup this way instead (affects only that one run):

```powershell
powershell -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1
```

Otherwise run setup:

```powershell
.\Setup-Workspace.ps1
```

This creates the runtime folders, builds the application primers and `docs\kit-index.md`, and checks Node.js. It does not create `config.json` (you copy `config.template.json` yourself in the next step). Every step only warns on failure; you can run the script again at any time.

Every run also checks the team PPM folder (`local\team-ppm-folder.json`, see section 10) and prints `AGENT: SETUP-TEAM-PPM-FOLDER` until it is recorded.

Every run also writes `local\daily-kit-update.automation.md` and checks for an existing Antigravity Automation (marker `CEBS-KIT-DAILY-UPDATE`). If none is found, the script prints `AGENT: CREATE-DAILY-UPDATE-AUTOMATION` so the agent (or you) can create a daily 07:00 automation. See [Daily kit update automation](#daily-kit-update-automation) below.

Optional fallback if you are not using Antigravity App automations: register a daily Windows scheduled task (07:00, this Windows user, no admin) that only runs `tools\Update-Kit.ps1` (it cannot run the agent catch-up or send you a summary):

```powershell
.\Setup-Workspace.ps1 -RegisterDailyUpdate
```

Then open `config.json` (your own copy of `config.template.json`) and fill in the secret placeholders (Pega login, VersionOne token, Oracle passwords). Leave a value as a placeholder if you are unsure. Environment URLs live in `config/environments.json` (shared, git-tracked; `/update-kit` picks up changes; never edit it locally). Secrets belong only in your local `config.json` (gitignored; never commit it).

## 4. Local config (`config.json`)

`config.json` is not repo content. Each user keeps their own (gitignored). Copy `config.template.json` to `config.json` yourself; the kit never creates it. `Setup-Workspace.ps1` and `Kit-Health.ps1 -Config` only tell you when it is missing. Because `config.json` is gitignored, `git pull` and the daily update never overwrite it. Replace each `<CAPS>` placeholder with your own value; any placeholder you leave is treated as not set. Environment URLs, Oracle connect/user, Dynatrace tenant/segment, Octane, the VersionOne base URL and allowed hosts live in `config/environments.json` (maintained centrally; never edit it locally). Open `config.json` and fill only the empty secrets:

- Pega login: `pegaLogin.username` and `pegaLogin.password`. Create the `xxxxx_Bot` operator in each environment you use (L1, L3, L4, L6) with the same password, or the default password `install`, so this one `pegaLogin` works everywhere. If you keep per-environment logins, use that same shared password in each.
- Ruleset / branch lock or unlock: when Pega asks for a password to lock or unlock a ruleset version or a branch, it is the default Pega password `install` (the same default used for the `_Bot` operator). The agent enters it without asking.
- Pega application alias: `pegaApp` (the part after `/prweb/app/` in the Dev Studio URL). Exports need it. The template placeholder is `<PEGA_APP_ALIAS>`.
- Team code: `team` (non-secret; default `PP` for Pega Pioneers). The agent reads only `team/<this code>/SCOPE.md` and ignores other teams. Change it in `config.json` if your team is not PP. If it is missing, the agent will ask you to set it.
- VersionOne personal access token: `versionOne.token` (create it in V1 > avatar > Applications). The same token is used to attach the design plan, test case document and AI code review to the story when each is written or revised. The V1 user behind the token needs permission to add and update attachments.
- Oracle password for each env you use (`environments.L1.db.password`, and the same for L3, L4, L6). Connect strings and user names come from `config/environments.json`. For a personal URL or host test, use `localOverrides` in `config.json` (not a top-level URL key; those are ignored). The agent signs in with `pegaLogin` on the non-LDAP `/prweb/` form from the shared file (it rewrites `/PRWebLDAP1/` when opening). Use LDAP only if needed; the agent then hands the window to you to log in.
- Optional: CEBS API client fields if you use those tools. Dynatrace and Octane are UI-only in the kit Playwright browser (no API token required): the agent opens the site, stops on the sign-in page, and waits for you to log in and say you are done.

There is no prompting script. Edit `config.json` directly.

If the copy did not run, do it yourself:

```powershell
copy config.template.json config.json
```

To confirm what is still missing (no secret values are printed):

```powershell
.\tools\Kit-Health.ps1 -Config
```

`SETUP: INCOMPLETE` names the exact gaps. To list or test a database connection after you have filled the file:

```powershell
.\tools\Db-Query.ps1 -Check
```

Searches return 20 rows by default and rule lookups return the latest version of each rule (1.1.46; skill `db-query`).

A leftover `credentials.json` from an earlier kit is still read as a fallback; move those values into `config.json` when you can.

## 5. Playwright browser

Antigravity's built-in browser may be disabled, so this kit uses its **own local Playwright MCP server** to drive Microsoft Edge. Antigravity starts that server itself; the agent just calls a browser tool and the Edge window opens, maximized, at the real window size. The window stays usable while it sits behind your other windows (no focus needed except for an MFA or SSO device prompt). The agent signs in to Pega with `config.json` `pegaLogin` (`.\tools\Get-ConfigValue.ps1`) on the non-LDAP `/prweb/` URL without asking; you only complete MFA or SSO steps that need your device. The LDAP `/prweb/PRWebLDAP1/` form is for company SSO: use it only if needed, and the agent will hand the window to you to log in.

`-Install` writes a gitignored `playwright\browser.config.local.json` with absolute `downloadsPath` / `outputDir` under `<kit>\tmp\downloads` (the tracked `browser.config.json` is not rewritten) and keeps `--caps=vision` (coordinate click tools: `browser_mouse_click_xy`, `browser_mouse_move_xy`, `browser_mouse_drag_xy`) plus `--snapshot-boxes`. Re-run `-Install` after a kit update and refresh MCP servers so downloads go there and vision tools stay enabled.

From the kit folder (`cebs-agent-kit-antigravity`):

```powershell
.\tools\Enable-PlaywrightMcp.ps1 -Install
```

Restart Antigravity, or refresh the MCP servers: Agent panel `...` menu > **MCP Servers** > **Manage MCP Servers**. Confirm a server named `playwright` is listed and enabled.

If it is not listed, use the fallback: in that same MCP page open **View raw config**, merge in the contents of `playwright\mcp_config.json`, save, and refresh the server list.

To test, start a new conversation and send this prompt:

```
open L1 Dev Studio in the browser and take a screenshot
```

Pega URLs come from `config/environments.json` (L1 is already set). If Edge shows a Pega username/password page on `/prweb/`, the agent signs in with `config.json` `pegaLogin`. Complete any MFA or SSO prompt yourself and tell the agent to continue. If the agent hands you an LDAP / SSO Pega page, log in in the Edge window and say when you are done.

## 6. Personal memory (`GEMINI.md`)

`Setup-Workspace.ps1` already created `GEMINI.md` from `GEMINI.example.md` if it was missing. Antigravity auto-loads that file into every conversation (it is gitignored).

Location: the workspace root `GEMINI.md`. A global file may also exist at `~/.gemini/GEMINI.md` (Windows: `%USERPROFILE%\.gemini\GEMINI.md`); the workspace file wins on a conflict.

You can recreate it by hand if needed:

```powershell
copy GEMINI.example.md GEMINI.md
```

The agent reads `GEMINI.md` and appends durable user-specific notes there (preferences, environment specifics, recurring fixes, current work). Keep it concise; prune stale items. Team-wide rules go in `memory\TEAM-MEMORY.md` (the repo), not here. Do not put secrets in either file.

## 7. Open the folder and start work

In Antigravity: **File > Open Folder** and choose the `cebs-agent-kit-antigravity` folder you cloned.

Start a **new conversation** and describe the task (for example: "Take story B-1234567 through intake"). There are no role or persona files; Antigravity's built-in agent uses the skills and the knowledge base. Type `/` in the conversation to list workflows (`/run-story`, `/update-kit`, and others).

The always-on orientation rule, `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md` and `GEMINI.md` make a brand-new chat fully capable without prior conversation memory. The agent runs `.\tools\Kit-Health.ps1 -Config` at the start of a conversation and asks you to finish any `MISSING` items (it never invents credentials). It has standing permission to use any value already in `config.json`, including to sign in to Pega, and must never echo those values in the chat. Work can continue in the same chat (context accumulates there). Open a new chat when you want a clean side task.


## 8. Updating

From the kit folder, pull the latest skills, knowledge base, team memory, and tools (`git pull --ff-only`). Your `config.json`, `GEMINI.md`, `local\`, and work items are gitignored and are not touched:

```powershell
.\tools\Update-Kit.ps1
```

To check whether an update is available, without applying it:

```powershell
.\tools\Update-Kit.ps1 -Check
```

In a conversation, run `/update-kit`. It pulls and then has the agent re-read the rules, team memory and any changed skills, so the chat you are in picks up the changes without starting a new one. If you ran `git pull` yourself, tell the agent "I pulled the kit" and it will do the same.

If `CHANGES.md` lists **Actions for agents** for any version you skipped (for example a credential that must be refreshed, or a `config.json` structure change), the agent runs `.\tools\Apply-KitActions.ps1`, carries out every pending version in order, and gives you one combined summary. It asks you for anything only you can do (a new password or token). It never asks you to paste a secret into the chat: you put it in `config.json` yourself. If `local\applied-version` is missing, catch-up starts at 1.1.33. Kit owners: how to write that section is in `docs/RELEASE.md`.

## 9. Daily kit update automation

`Setup-Workspace.ps1` cannot create or enable an Antigravity Automation by itself (new automations start Paused, and unattended runs need permissions the user grants). It does the closest real thing: it writes the prompt and schedule to `local\daily-kit-update.automation.md` (from `templates/daily-kit-update.automation.md`) and, if no automation with marker `CEBS-KIT-DAILY-UPDATE` already exists under `~/.gemini/config/sidecars`, it prints `AGENT: CREATE-DAILY-UPDATE-AUTOMATION`. If the automation exists but is still paused or disabled, it prints `AGENT: PROMPT-ENABLE-AUTOMATION`. `Kit-Health.ps1` and `Update-Kit.ps1` print the same line on every new chat and every update check until you turn it on.

The daily job should: check the kit repo for a newer version; pull with `.\tools\Update-Kit.ps1`; run `.\tools\Apply-KitActions.ps1` and carry out every skipped version in order; give you one combined summary. Anything that needs a credential or an irreversible change still asks you first.

### Create it in Antigravity App (recommended)

1. Open **Antigravity App** (this is not available in the IDE or CLI).
2. Open the **Automations** tab, then **Create with Prompt** (or type `/automation` in a conversation).
3. Set the schedule to **Daily** at **07:00** in your computer's timezone (or pin it with `CRON_TZ=America/New_York 0 7 * * *`).
4. Paste the prompt from `templates/daily-kit-update.automation.md` (or the copy in `local\daily-kit-update.automation.md`). Keep the marker `CEBS-KIT-DAILY-UPDATE` in the prompt.
5. The new automation starts **Paused**. The agent will prompt you, in plain steps, to finish enabling it. Do not skip this.
6. Open the **Automations** tab, turn the automation **on**, run a test (**Run Now**) so the permissions get recorded, and **approve** those permissions. Unattended runs can then execute `tools\Update-Kit.ps1` and `tools\Apply-KitActions.ps1`.

If `/automation` is available, the agent can create the automation with you, then it must walk you through those enable steps. It will remind you again on later chats and update checks until the automation is enabled. Do not hand-write `sidecar.json`, and do not edit `~/.gemini/config/config.json` just to flip the switch.

### Optional Windows Task Scheduler fallback

Only if you are not using Antigravity App automations: `.\Setup-Workspace.ps1 -RegisterDailyUpdate` registers a per-user task `CEBS-Agent-Kit-Update` at 07:00 that runs `tools\Update-Kit.ps1`. That path cannot run agent Actions catch-up or send you a summary.

## 10. Team scope of work

The kit repository is private (FedEx GitHub), but keep the rules written for a public repo. Team instructions live in `team/<CODE>/SCOPE.md` (Pega Pioneers is `team/PP/SCOPE.md`, from `templates/team-scope.template.md`). That file is self-contained: write the actual announcements, regression defect list entries, focus items, and short neutral instructions in the file. SharePoint links are optional references only. The agent works from SCOPE.md alone when no SharePoint sync is configured and does not block work waiting for sync. Put only IDs, short neutral titles, priority, owner, short neutral instructions, and optional links in those files. Never put customer data, account numbers, or internal investigation detail there.

Set `config.json` `team` to your team code if it is not PP (the kit default). At the start of each chat and after `/update-kit`, the agent runs `.\tools\Show-TeamScope.ps1`, reads only your team's file, summarizes new or changed items, and ignores every other folder under `team/`.

A kit owner, a team lead, or a developer (through the agent) can update `team/<CODE>/SCOPE.md`. When a dev asks to add, change, or remove a team instruction or defect item, the agent shows the exact entry, gets the dev's OK, then runs `.\tools\Update-TeamScope.ps1` (workflow `/update-team-scope`). That script edits only this clone's team SCOPE.md, runs a public-repo safety check, commits that path only, and pushes to main with the dev's git credentials so other clones get the change on the next pull or daily update. If the push to main is rejected (no write access or branch protection), it pushes `scope/<CODE>-<date>` and prints a GitHub compare URL for a PR; the agent tells the dev. Developers need write access to push directly to main. See `team/README.md`.

### Enterprise Case Documents sync

Team instructions and items stay in `team/<CODE>/SCOPE.md` (updated by git pull). SharePoint sync is optional. All teams that set it up sync the same TOP-LEVEL **Documents** library of the Enterprise Case SharePoint site, not a Pega Pioneers folder, not any other team folder, and not a subfolder. The public library URL is a kit-wide setting in `config/enterprise-case-documents.md`: `https://myfedex.sharepoint.com/sites/EnterpriseCase/Shared%20Documents` (library root; the AllItems view is also listed in that file). A team's `SCOPE.md` may name an optional subfolder or file *inside* that already-synced Documents library. Until sync is set up, the agent works from SCOPE.md alone and does not wait.

1. Open the top-level Documents library of the Enterprise Case SharePoint site in the browser: `https://myfedex.sharepoint.com/sites/EnterpriseCase/Shared%20Documents` (library root; also listed in `config/enterprise-case-documents.md`).
2. Click **Sync**, and sync the **TOP-LEVEL Documents** library of that site, not a Pega Pioneers folder, not any other team folder, and not a subfolder.
3. When OneDrive finishes, tell the agent the local path of that synced Documents library folder (the library root, not a team subfolder). The agent records it in `local/enterprise-case-documents-sync.json` (gitignored; older `local/team-sync.json` files are still read) with `.\tools\Show-TeamSync.ps1 -Path '<folder>'` and verifies the folder exists. The agent never asks for SharePoint or OneDrive credentials.
4. If the folder is missing or not yet recorded, setup, Kit-Health, and `/update-kit` print `AGENT: SETUP-SHAREPOINT-SYNC` and the agent reminds you until the top-level Enterprise Case Documents folder is set up. This reminder does not block other work; the agent keeps using `team/<CODE>/SCOPE.md` until then.

### KB gaps and kit bug reports (1.1.47: in the repo, not SharePoint)

The agent logs KB gaps and kit bugs on its own, as one markdown file per entry in the kit repo: `kb/gaps/` and `kit-bugs/` (`<yyyy-MM-dd-HHmm>_<TEAM>_<initials>_<slug>.md`). Before researching a topic it runs `.\tools\Log-KbGap.ps1 -Search '<words>'` and reuses earlier findings. When it finds an answer the KB should have held, it logs the gap at that point WITH the findings, so the KB update needs no new research: `-Topic`, `-LookedUp`, `-Findings` (the answer), `-HowFound` (exact queries, rule names, classes, tables, file paths, steps), `-Caveats`, `-Env`, `-AppliesTo`, `-ProposedKbText` and `-KbTarget` (KB file and section), or `-FindingsFile`. An open gap with the same topic gets the new findings appended (dated, with initials). Kit bugs: `.\tools\Report-KitBug.ps1` (open duplicates are skipped). Each write is published like Update-TeamScope: only that file is committed, main is fast-forwarded and pushed; a rejected push goes to a branch with a PR link. Offline or no access: the entry waits in `local\kit-feedback-queue\` and Kit-Health or the daily automation publishes it (`AGENT: KIT-REPO-ACCESS` on 403 / 404). `.\tools\Show-KitFeedback.ps1` lists open gaps by proposed KB target and bugs by tool; `Log-KbGap.ps1 -Resolve <file> -KbCommit <sha> -KbFile '<KB file, section>'` and `Report-KitBug.ps1 -Resolve <file> -FixCommit <sha>` close them. Optional: set `devInitials` in `config.json`. 1.1.46 entries still queued or in the SharePoint `CaseCrusadersSystems/CEBS Agent Kit` folder are imported into the repo once. SharePoint stays only for the Enterprise Case Documents sync and PPM documents.

### Team PPM folder (where story documents are filed)

PPM documents (human code review, test case file, manual steps, L6 test attestation) are filed in your TEAM's SharePoint folder, inside `PPM - TC + CR`. This is separate from the kit-wide Enterprise Case Documents sync above.

1. In the browser, open your team's SharePoint folder (for example `Enterprise Case - Pega Pioneers`) and click **Sync** so OneDrive keeps it on this PC. (Open your own team site; the kit does not carry a URL for it.)
2. Tell the agent the local path of that synced team folder: the folder that **contains** `PPM - TC + CR` (with PI folders such as `PP CY25 PI 05` inside it). The agent records it in `local/team-ppm-folder.json` (gitignored) with `.\tools\Show-TeamPpmFolder.ps1 -Path '<folder>'` and checks that `PPM - TC + CR` is inside. If you give it the `PPM - TC + CR` folder itself, its parent is recorded.
3. Until it is recorded, setup, Kit-Health, and `/update-kit` print `AGENT: SETUP-TEAM-PPM-FOLDER` and the agent reminds you. This does not block other work; the agent files the documents once it is set.

You do not have to ask the agent to file PPM documents. Filing is part of done: when a story or defect reaches development or testing complete and its human code review, test case file and (if flagged) manual steps are in the story folder, the agent files them, adds the release workbook row and the story log entry on its own, and files the L6 results once you save them in the story's `PPM\L6-Attestation` folder. Kit-Health and the daily update also catch anything still unfiled. The agent only asks you for what it cannot work out (for example the reviewer's initials or the PI), once. Sign-off and Merged wait until the documents are filed, unless you tell the agent to defer.

How documents are filed (`/file-ppm-docs`, `.\tools\File-PpmDocs.ps1`): `PPM - TC + CR\<CODE> CY<yy> PI <nn>\<Mon YYYY>\CR | Manual Steps | TC | Test Attestation` (the release folder is the month and year only, for example `Oct 2025`; a new one is created from `Template for release folder` when it exists). Defects go straight into that PI folder's `Defects` folder. File names keep the original extension: `B123456_CR_<reviewer initials>`, `B123456_TC_<dev initials>`, `B123456_Manual_Steps` (if present), `B123456_L6_Results` (only after the story is deployed to L6). The tool never renames, moves or deletes existing files or folders, and it asks you to confirm the PI and the release month when it cannot derive them.

Each release folder also gets one master workbook (`<CODE> <Mon YYYY> Release.xlsx`; change the pattern with `ppmReleaseWorkbookName` in `config.json`, tokens `{TEAM}` and `{RELEASE}`), one row per story, using the same columns as the release table email. It is written directly (no Excel or module needed). If the file is open in Excel or being synced, it is not changed; the agent retries on its own on the next run, so you do not need to do anything. The team story log `team/<CODE>/STORIES.md` (public: IDs, neutral titles, initials, PI, release month) is updated by the same command.

## 11. Troubleshooting

- **`Repository not found` / 403 on clone, fetch or `/update-kit` (`AGENT: KIT-REPO-ACCESS`).** The repo is private. Sign into GitHub with your FedEx GitHub account through FedEx SSO (`https://github.com/enterprises/fedex/sso`) and ask Marshal Packard to add that account as a collaborator, then try again (step 2).
- **`... cannot be loaded because running scripts is disabled on this system`.** The PowerShell execution policy is still `Restricted`. Run `Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned` (answer `Y`), check with `Get-ExecutionPolicy -List`, then run the script again. If Group Policy blocks the change, use `powershell -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1` (step 3).
- **`git` or `node` is not recognized.** Finish the installs in step 1 and open a **new** PowerShell window so PATH is updated. Check with `git --version` and `node -v`.
- **No `playwright` server in the MCP list.** Re-run `.\tools\Enable-PlaywrightMcp.ps1 -Install`, then restart Antigravity or refresh MCP servers. Fallback: paste `playwright\mcp_config.json` into **View raw config** (step 5). Confirm `node -v` works in the same terminal.
- **`npx` is not found by Antigravity.** Paste `playwright\mcp_config.windows-cmd.json` instead (`cmd /c npx ...`).
- **`Update-Kit.ps1` says this folder is not a git clone.** Clone with git (step 2). An unzipped copy will not receive `git pull` updates.
- **`Update-Kit.ps1` refuses the pull.** You have local changes to tracked files (for example an unpublished edit to `memory\TEAM-MEMORY.md`). Commit or move those changes, then run the update again. The script never stashes or discards your files.
- **Tokens or VersionOne / API access.** Fill `config.json`: `versionOne.token` for VersionOne, `cebsApi` for the CEBS API, `pegaLogin` for the Pega username and password. Dynatrace and Octane have no API key (UI in the Playwright browser, with a login handoff). Check with `.\tools\Kit-Health.ps1 -Config`. Never paste a token into the chat.
- **Database connection not set.** Fill `config.json` `environments.<env>.db.password` for L1, L3, L4 or L6 (connect strings and user come from `config/environments.json`). Then `.\tools\Db-Query.ps1 -Check`. Never Prod.
- **Agents suddenly stop and mention PAUSED.** An empty file named `STOP` in the kit folder pauses every agent. Delete that file to continue.
