---
description: "Pull the latest kit from git and reload the rules, team memory and skills into this chat"
---

Run `.\tools\Update-Kit.ps1` from the kit folder (use `-Check` only if the user asked whether an update is available, not to apply it).

- If the script refused (local changes to tracked files, not a git clone, no network, diverged history), show its message and stop. Never stash, revert, or discard the user's files.
- If it says nothing new, say so in one line.
- If it pulled changes (output ends with `AGENT: RECONTEXTUALIZE`), recontextualize before doing anything else: re-read `.agent/rules/00-cebs-orientation.md`, `memory/TEAM-MEMORY.md`, `docs/CONTEXT-MAP.md`, `docs/SKILLS-INDEX.md` and `GEMINI.md`, and re-read any changed skill the script names that you already loaded in this chat. The new versions replace what you loaded earlier. If `config/environments.json` changed, shared environment URLs were updated; do not edit that file locally. Then report in a few lines what changed that affects the user's work.
