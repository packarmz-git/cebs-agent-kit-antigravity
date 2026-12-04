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

If no update was available and no actions were pending, say so in one or two lines.

## How to create or enable it

In Antigravity App, the agent can create this with `/automation` (Automations tab > Create with Prompt also starts that flow). New automations start under Paused. After it is created, the dev reviews permissions (a test run is recommended so unattended runs are allowed to run `Update-Kit.ps1` and `Apply-KitActions.ps1`), turns it on in the Automations tab, and may use Run Now.

If `/automation` is not available in this surface, the dev creates it in the Automations tab (steps in `docs/SETUP.md`, Daily kit update automation).
