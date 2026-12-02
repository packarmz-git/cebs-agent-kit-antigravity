---
name: dev-tasks
description: "Balanced dev task board <item>/dev/tasks.md with rule locks for the Dev Lead + Dev pair: split, assign, claim, finish, no idling. Use when planning or building."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Design plan, task list, or building and checking in Pega rules in L1-L6.
**Tools:** `tools\Export-Rules.ps1`, `tools\Memory.ps1`, `tools\Open-PegaSession.ps1`, `tools\Pipeline.ps1`
**KB:** KB-01, KB-04, KB-05, KB-06, KB-09, KB-11, KB-12, KB-14, KB-25, KB-29
**Workflows:** `/browser-check`, `/export-and-review`, `/split-dev-tasks`

**Practice:** Keep a task list on the work item (`dev/tasks.md`). This is a list for the work, not a split between personas; you do the tasks in this conversation.

# Dev tasks + locks
Board: `<item>/dev/tasks.md` (ID, rules, estimate, owner, status todo/claimed/in-progress/done, depends). Kit locks: `memory/shared/locks.md` - they only keep the agents on THIS PC apart and expire after `lockTtlHours`. **The Pega checkout is the real lock** (teammates on other PCs): read the checkout owner before editing.

Split (Dev Lead): group the spec's rules into units that can be built independently; **one rule belongs to one task only**; aim for equal estimates.
```
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Add-Task -Story B-1 -Title "Routing activity" -Rule "FedEx-Work|RouteToAgent|Rule-Obj-Activity" -Estimate 2
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Assign-Tasks -Story B-1 # balanced between pegadevlead and pegadev
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Claim-Task -Agent pegadev -Story B-1 # own -> unassigned -> steal unstarted; locks the rules (exit 3 locked, 1 nothing left)
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Set-Task -Story B-1 -TaskId T2 -Status in-progress|done -Agent pegadev
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Get-Tasks -Story B-1 ; Get-Locks # EXPIRED locks can be claimed
```
Edit a task (1.1.14; Dev Lead, or the owner for its own task) - keeps the board, the locks and the owner in step:
```
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Edit-Task -Agent pegadevlead -Story B-1 -TaskId T3 -Title "Routing + audit" -Rule "C|N|RC;C|N2|RC" -Depends "T1,T2" -Text "handoff: ..."
```
- `-Depends none` clears them; deps can change after a claim (unknown IDs, self and loops are refused). `-Rule` replaces the rule list: a rule in another task, or locked by someone else, is refused; a claimed task's locks are rebuilt for its owner. The owner gets an inbox note with the change.
- Done tasks are not edited - add a new task. `-Text` appends a note (use the story-flow Handoff template for build instructions).
Claim before the dependencies are done - only with a real reason (journaled, in the task notes, and sent to the Dev Lead's inbox):
```
powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Claim-Task -Agent pegadev -Story B-1 -TaskId T3 -IgnoreDepends -Reason "T1 only adds a field T3 does not read"
```
Build is long work: Pega Dev Lead and Pega Dev can each run in their own conversation (story-flow skill: Parallel work in several conversations), each with its own playwright browser (per-role servers when both browse at once); a concrete handoff in the task note or inbox = build at once, no re-analysis. The dashboard shows each dev's current task and load.
