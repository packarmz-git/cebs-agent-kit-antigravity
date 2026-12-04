---
description: "Pull the latest kit from git and reload the rules, team memory and skills into this chat"
---

Run `.\tools\Update-Kit.ps1` from the kit folder (use `-Check` only if the user asked whether an update is available, not to apply it).

- If the script refused (local changes to tracked files, not a git clone, no network, diverged history), show its message and stop. Never stash, revert, or discard the user's files.
- If it says nothing new, say so in one line, then still handle Actions for agents below if the output includes `AGENT: APPLY-ACTIONS`.
- If it pulled changes (output includes `AGENT: RECONTEXTUALIZE`), recontextualize before doing anything else: re-read `.agent/rules/00-cebs-orientation.md`, `memory/TEAM-MEMORY.md`, `docs/CONTEXT-MAP.md`, `docs/SKILLS-INDEX.md` and `GEMINI.md`, and re-read any changed skill the script names that you already loaded in this chat. The new versions replace what you loaded earlier. If `config/environments.json` changed, shared environment URLs were updated; do not edit that file locally. Then report in a few lines what changed that affects the user's work.
- After that, if the output includes `AGENT: APPLY-ACTIONS` (or you have not yet run `.\tools\Apply-KitActions.ps1`), carry out every listed Actions for agents step for every pending version, in order (devs often pull many versions at once; if `local\applied-version` is missing, start at 1.1.33). Ask the dev for any step that needs a human (a new password or token). Never put secrets in chat. When finished, give the dev one combined summary of all versions you handled, then run `.\tools\Apply-KitActions.ps1 -MarkApplied`. If the output is `AGENT: ACTIONS-NONE`, you may run `-MarkApplied` when the script says the current version is not yet recorded, and otherwise continue.
