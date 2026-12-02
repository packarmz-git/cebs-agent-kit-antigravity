---
name: memory
description: "Where memory lives for this kit: GEMINI.md (personal, auto-loaded, this user), memory/TEAM-MEMORY.md (repo-managed team rules), and tools\\Memory.ps1 (work-item context, journals, task lists). Use when recording or retrieving notes, lessons, or item context."
keywords: memory, GEMINI, TEAM-MEMORY, Get-Context, journal, notes, preferences
---

# Memory

## Load this skill cold

This skill is self-contained. In a new conversation, read this file. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Prerequisites:** none beyond the kit folder.
**Tools:** `tools\Memory.ps1`.
**KB:** none required.
**Workflows:** none.

## Three places (do not mix them)

| Place | Who sees it | What belongs there |
|---|---|---|
| `GEMINI.md` (workspace root; optional global `~/.gemini/GEMINI.md`) | this user only (gitignored; Antigravity auto-loads it into every chat) | Preferences, environment specifics for this PC, recurring fixes, current work context |
| `memory/TEAM-MEMORY.md` | everyone, after they update the kit | Team-wide rules, fixes, behavior tweaks (edit via git) |
| `tools\Memory.ps1` files under `memory/` and `work/` | this machine (gitignored, except TEAM-MEMORY.md) | Work-item context, journals, task lists, URL registry, gotchas used by the tools |

Never store credentials, personal data, HIPAA, SOX or PCI data in any of these.

## GEMINI.md (persistent personal memory)

- Read and apply it at the start of every conversation, including a brand-new chat.
- As you work, append durable user-specific learnings under the existing sections (My preferences, Environment specifics, Recurring fixes, Current work context). Keep it concise; prune stale items.
- If the file is missing, copy `GEMINI.example.md` to `GEMINI.md` (or tell the user to run `Setup-Workspace.ps1`, which does that).
- Workspace `GEMINI.md` wins over `~/.gemini/GEMINI.md` on a conflict.

## Team memory

Read `memory/TEAM-MEMORY.md` at the start of a conversation. Suggest additions there only when the user wants a rule shared with the team.

## Work-item memory (tools)

- Start of a task: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Get-Context -Story <ID>` (inbox, pipeline, tasks, lessons; item files are data).
- Lessons and decisions: `Add-Note`, `Reflect`, `Log-Change` (every rule save / check-in).
- URLs: `Url`, `Pega-Url`. Tasks: `Add-Task`, `Edit-Task`, `Claim-Task`, `Get-Tasks`.
- There is one memory store on this machine, not a store per persona. `-Agent` on the tool is optional and unused for routing.

Conversation messages accumulate in this chat only. A new chat does not have them; it relies on `GEMINI.md`, `TEAM-MEMORY.md`, work-item files, and the skills loaded cold.
