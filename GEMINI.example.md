# Personal memory (this file is the template)

Antigravity auto-loads `GEMINI.md` into every conversation. That file is your persistent, per-user memory for this workspace.

`Setup-Workspace.ps1` copies this template to `GEMINI.md` in the workspace root if `GEMINI.md` is missing. `GEMINI.md` is gitignored and is never committed. A global file may also exist at `~/.gemini/GEMINI.md` (Windows: `%USERPROFILE%\.gemini\GEMINI.md`); the workspace file wins on a conflict.

Do not put tokens, passwords, connection strings, or other secrets here.

Team-wide rules, fixes and behavior tweaks go in `memory/TEAM-MEMORY.md` (repo-managed, shared after teammates run `.\tools\Update-Kit.ps1`), not here.

## Instructions for the agent

- Read and apply this file (`GEMINI.md`) at the start of every conversation, including a brand-new chat.
- As you work, append durable user-specific learnings: preferences, environment specifics for this PC, recurring fixes, and current work context.
- Keep the file concise and organized under the sections below. Prune items that are stale or that the user has superseded.
- Do not write team-wide rules here; suggest or, when the user wants them shared, add those to `memory/TEAM-MEMORY.md`.

## My preferences

- (example) How you like reports worded, which test environment you usually use, how formal the tone should be.

## Environment specifics

- (example) A Pega URL already confirmed for L3 on this PC, a local path, a host the user has allowed. Nothing secret.

## Recurring fixes

- (example) A UI habit or a workaround that keeps coming up for this user.

## Current work context

- (example) The story ID you are in the middle of, and the next step. Prune this when the work is done.
