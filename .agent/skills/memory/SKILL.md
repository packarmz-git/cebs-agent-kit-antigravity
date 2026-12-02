---
name: memory
description: "Three-layer agent memory (working inbox/context, episodic journals, semantic memory.md/decisions/glossary) plus reflection. Use at the start and end of every task, to message another agent, or to log a decision."
---

# Memory (tools\Memory.ps1)
Layers
- **Working**: `Get-Context -Agent <you>` (inbox, pipeline state, task board + locks, scope, recent memory) and `Get-Inbox -Agent <you> [-MarkRead]`.
- **Episodic**: `memory/agents/<you>/journal.md`, `<item>/journal.md` (every save/check-in via `Log-Change`), `memory/shared/sprint-journal.md`.
- **Semantic**: `memory/agents/<you>/memory.md` (lessons, via `Reflect`), `memory/shared/decisions.md` (`Add-Note -Kind decision`), `memory/shared/glossary.md` (`-Kind glossary`).

Commands (`powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 <Command> ...`)
| Need | Command |
|---|---|
| start of task | `Get-Context -Agent qa -Story B-1` (12 KB; `-Full` for everything) |
| message another agent | `Send-AgentNote -From qa -To architect -Story B-1 -Text "..."` (signed with your name and role) |
| decision / finding / next step | `Add-Note -Agent qa -Story B-1 -Kind decision -Text "..."` |
| progress (often: after each output) | `Add-Note -Agent qa -Story B-1 -Kind progress -Text "done: <x>; resume from: <next step>"` - Get-Context shows it under PROGRESS |
| heartbeat / status | `tools\Agent-Status.ps1 Set -Item B-1 -Agent qa -Step "<step>" -Next "<resume from>"` (every 2-3 min); `tools\Agent-Status.ps1 -Item B-1` shows every agent, STALE ones with a diagnosis |
| lessons at the end | `Reflect -Agent qa -Text "<lesson>" [-Supersedes "<old lesson>"]` (memory.md keeps the newest `memoryMaxBullets`; older ones go to memory.archive.md) |
| rule change logged | `Log-Change -Agent pegadev -Story B-1 -Rule "Class|Name|Rule-Type" -RuleSet "RS:01-01-01" -Action save -Text "what changed"` |
| work items | `New-WorkItem`, `Set-CurrentItem -Agent qa -Story B-1` (per agent), `Get-CurrentItem`, `List-Items` |

Write commands need `-Story`. Kit files are written atomically under a lock file, so parallel agents cannot overwrite each other.

No text-content refusal filter. Secrets in tool output are still redacted via Hide-Secrets. Never run -Reset / wipe credential stores (user only).
