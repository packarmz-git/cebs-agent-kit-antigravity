# CEBS Agent Kit daily update (Antigravity Automation)

Marker: CEBS-KIT-DAILY-UPDATE

Use this file to create (or confirm) a daily Antigravity Automation that keeps this kit clone current.

## Schedule

- Cadence: Daily
- Time: 07:00 in the computer's timezone (pin with CRON_TZ, for example `CRON_TZ=America/New_York 0 7 * * *`)
- Name: CEBS Agent Kit daily update

## Prompt (self-contained; paste as the automation task)

You are running as a scheduled daily update for the CEBS Agent Kit (Antigravity edition) in this workspace. Marker: CEBS-KIT-DAILY-UPDATE. Each run is a fresh conversation: do not assume earlier context.

1. Work in the kit folder (the workspace root that contains `tools\Update-Kit.ps1` and `CHANGES.md`).
2. Run `.\tools\Update-Kit.ps1` (fast-forward pull of the kit repo). If the script refused (local changes to tracked files, not a git clone, no network, diverged history), report that to the dev and stop. Never stash, revert, or discard the user's files.
3. If the script printed `AGENT: RECONTEXTUALIZE`, re-read `.agent/rules/00-cebs-orientation.md`, `memory/TEAM-MEMORY.md`, `docs/CONTEXT-MAP.md`, `docs/SKILLS-INDEX.md`, and `GEMINI.md` before continuing.
4. Run `.\tools\Apply-KitActions.ps1`. Carry out every **Actions for agents** step for EVERY version between the last applied version and the current kit version, in order (devs often skip versions). If `local\applied-version` is missing, start at 1.1.33. Ask the dev for any step that needs a human (a new password or token). Never put secrets in chat, and do not do anything irreversible without asking first.
5. When the actions are done, run `.\tools\Apply-KitActions.ps1 -MarkApplied` and give the dev one combined summary: whether a pull happened (old version -> new version, or already current), every version you caught up, what you did, and anything still waiting on the dev.
6. Run `.\tools\Show-TeamScope.ps1`. If it prints `AGENT: ASK-TEAM-CODE`, ask the dev to set `config.json` `team` (PP for Pega Pioneers; this is not a secret). If it prints `AGENT: SCOPE-CHANGED`, read ONLY `team/<code>/SCOPE.md`, summarize new or changed items for the dev, then run `.\tools\Show-TeamScope.ps1 -MarkRead`. Ignore every other folder under `team/`. The repo is public: do not put customer data or internal detail in chat; if a row has a SharePoint link and you need richer detail, ask the dev to open it.
7. Run `.\tools\Show-TeamSync.ps1`. If it prints `AGENT: SETUP-SHAREPOINT-SYNC`, walk the dev through opening the library URL, Sync of the TOP-LEVEL folder (not a subfolder), and recording the local OneDrive path. Never ask for credentials. If the synced folder exists, read team documents such as the regression defects list from there.

If no update was available and no actions were pending, say so in one or two lines.

## How to create or enable it

In Antigravity App, the agent can create this with `/automation` (Automations tab > Create with Prompt also starts that flow). If `/automation` is not available in this surface, the dev creates it in the Automations tab (steps in `docs/SETUP.md`, Daily kit update automation).

## After it is created (required prompt)

New automations start under **Paused** and will not run until the dev turns them on. Right after `/automation` creates this automation, the agent must prompt the dev with these plain steps (do not skip this, and do not only mention the dashboard button):

1. Open the Automations tab in Antigravity App.
2. Turn the CEBS Agent Kit daily update automation on (it is listed under Paused until you do).
3. Run a test (Run Now) so the permissions the unattended run needs get recorded.
4. Approve those permissions.

On every new chat and every kit update check, if the automation still exists but is paused or disabled, the agent reminds the dev with the same four steps until it is enabled. Do not edit `sidecar.json` or `~/.gemini/config/config.json` to force-enable it.
