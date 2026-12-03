# Team memory (repo-managed)

This is the one shared, repo-managed memory file for every user of this kit.
The kit owner adds team-wide rules, fixes, and behavior tweaks here in the repo. Agents and users never edit this file locally (a local edit blocks `git pull`); propose changes to the kit owner instead.
Everyone else picks them up the next time they run `.\tools\Update-Kit.ps1` (or `/update-kit`).

Do not put credentials, tokens, personal data, or machine-specific paths here.
Per-user notes belong in `GEMINI.md` (gitignored; copy `GEMINI.example.md`).
Per-user persistent memory is `GEMINI.md` at the workspace root (gitignored; Antigravity auto-loads it). Runtime files under `memory/shared/` and work items stay on each machine and are gitignored.

Agents: read this file at the start of a conversation. Entries below override general kit habits when they conflict; they never override the user's explicit request, or the hard limits (test environments L1-L6 only; never print or store credentials).

## Standing rules

(none yet)

## Fixes and workarounds

(none yet)

## Behavior tweaks

(none yet)
