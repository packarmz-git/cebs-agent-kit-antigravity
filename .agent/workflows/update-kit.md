---
description: "Pull the latest kit from git (skills, KB, team memory, tools) and rebuild primers if needed"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Run `.\tools\Update-Kit.ps1` from the kit folder (use `-Check` first only if the user asked whether an update is available, not to apply it). Report the result in a few lines: already up to date, or the commits and files that changed, and whether primers / the kit index were rebuilt. If the script refused (local changes to tracked files, not a git clone, no network, diverged history), show its message and stop. Never stash, revert, or discard the user's files.
