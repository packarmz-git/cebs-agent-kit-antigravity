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
2. Run `.\tools\Update-Kit.ps1` (fast-forward pull of the kit repo). If it printed `AGENT: KIT-REPO-MOVED`, tell the dev the clone's origin was re-pointed to the private repo `https://github.com/marshal-packard_fedex/cebs-agent-kit-antigravity`. If it printed `AGENT: KIT-REPO-ACCESS`, tell the dev to sign into GitHub with the FedEx GitHub account through FedEx SSO (`https://github.com/enterprises/fedex/sso`) and ask Marshal Packard for collaborator access, then stop. If the script refused (local changes to tracked files, not a git clone, no network, diverged history), report that to the dev and stop. Never stash, revert, or discard the user's files.
3. If the script printed `AGENT: RECONTEXTUALIZE`, re-read `.agent/rules/00-cebs-orientation.md`, `memory/TEAM-MEMORY.md`, `docs/CONTEXT-MAP.md`, `docs/SKILLS-INDEX.md`, and `GEMINI.md` before continuing.
4. Run `.\tools\Apply-KitActions.ps1`. Carry out every **Actions for agents** step for EVERY version between the last applied version and the current kit version, in order (devs often skip versions). If `local\applied-version` is missing, start at 1.1.33. Ask the dev for any step that needs a human (a new password or token). Never put secrets in chat, and do not do anything irreversible without asking first.
5. When the actions are done, run `.\tools\Apply-KitActions.ps1 -MarkApplied` and give the dev one combined summary: whether a pull happened (old version -> new version, or already current), every version you caught up, what you did, and anything still waiting on the dev.
6. Run `.\tools\Show-TeamScope.ps1`. If it prints `AGENT: ASK-TEAM-CODE`, tell the dev to get an updated config.json from Marshal Packard with `config.json` `team` set (their team code; not a secret; never contact Marshal yourself). If it prints `AGENT: SCOPE-CHANGED`, read ONLY `team/<code>/SCOPE.md`, summarize new or changed items for the dev, then run `.\tools\Show-TeamScope.ps1 -MarkRead`. Ignore every other folder under `team/`. SCOPE.md is self-contained; work from it even if SharePoint sync is not set up. Keep the public-repo rules: do not put customer data or internal detail in chat; a SharePoint link in the file is an optional reference only.
7. Run `.\tools\Show-TeamSync.ps1`. If it prints `AGENT: SETUP-SHAREPOINT-SYNC`, walk the dev through opening the top-level Documents library of the Enterprise Case SharePoint site (URL in `config/enterprise-case-documents.md`: `https://myfedex.sharepoint.com/sites/EnterpriseCase/Shared%20Documents`), Sync of that Documents library at the top level (not a Pega Pioneers or other team folder, and not a subfolder), and recording the local OneDrive path of the Documents library root. Never ask for credentials. Do not block the rest of this update if the dev is not ready; keep using `team/<code>/SCOPE.md` alone. If the synced folder exists, optional files named in SCOPE.md are references inside that library only.
8. Run `.\tools\Show-TeamPpmFolder.ps1`. If it prints `AGENT: SETUP-TEAM-PPM-FOLDER`, remind the dev to Sync their team's SharePoint library with OneDrive (their own team site; never invent a URL) and tell you the local folder that contains `PPM - TC + CR`, then record it with `.\tools\Show-TeamPpmFolder.ps1 -Path '<folder>'`. Never ask for credentials; do not block other work.
9. Run `.\tools\Invoke-PpmFiling.ps1 -All`. Filing PPM docs is part of done and the kit does it without being asked: it files the CR / TC / manual steps of every item that reached development or testing complete, the L6 results of every item that has them, retries any locked release workbook or failed story-log push, and prints `[PPM] Filed automatically: ...`. Report what was filed. If it names a value it cannot derive (`AGENT: CONFIRM-PI`, `ASK-INITIALS`, `ASK-RELEASE`, ...), list it for the dev as one short question in the summary (never "should I file the docs?"); the next run or conversation files it once answered. If it prints `AGENT: STORY-LOG-TITLE`, write a short neutral title yourself and run `.\tools\Update-StoryLog.ps1 -Story <ID> -Title '...'`.
10. Run `.\tools\Show-KitFeedback.ps1 -Health`. It imports any 1.1.46 KB gap / kit bug files once, publishes entries queued in `local\kit-feedback-queue\` to the kit repo (`kb/gaps/`, `kit-bugs/`) and prints the open counts. `AGENT: KIT-REPO-ACCESS` = tell the dev to sign into GitHub with the FedEx account through FedEx SSO (`https://github.com/enterprises/fedex/sso`) and ask Marshal Packard for collaborator access; `AGENT: KIT-FEEDBACK-PR` = give the dev the PR link. Include the counts in the summary.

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
