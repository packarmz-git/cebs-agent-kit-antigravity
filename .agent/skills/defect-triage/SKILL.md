---
name: defect-triage
description: "reproduce a failure, capture and analyse the tracer / Dynatrace / logs, find the root-cause rule, raise a defect work item and route the fix. Use for any failure or bug."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Reproduce a failure, analyse a tracer, or raise a defect.
**Tools:** `tools\Analyze-Tracer.ps1`, `tools\Dynatrace.ps1`, `tools\Get-LatestTracer.ps1`, `tools\V1.ps1`
**KB:** KB-04, KB-05, KB-06, KB-12, KB-24
**Workflows:** `/analyze-tracer`, `/triage-defect`

# Defect triage
Owner: Defects. Any role hit by a failure may use it.

Triggered by QA failures or the user. Use **tracer-analysis**, **kb-search** and **pega-portal-browser** (your own `playwright` Edge window: reproduce, open cases, run flows in dev/test - never Prod).
Dynatrace for the failed run: `Get-DtTestErrors -Env <L?> -CaseId <case> -Item <ID>` (skill dynatrace-test-check; `!` lines = related to the test). Dynatrace needs your personal DT_TOKEN: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Setup-Tokens.ps1 -Check -Name DT`. If there's no token, run Setup-Tokens yourself (`powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Setup-Tokens.ps1 -Name DT`); a secure popup appears; never ask for a token in chat. Same for V1 (`-Name V1`).
1. Reproduce; capture the tracer: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Get-LatestTracer.ps1` then `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Analyze-Tracer.ps1 -Path latest -Item <ID>`.
2. Root cause: rule, step, data; check the item journal for the latest change to that rule.
3. Defect work item: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 New-WorkItem -Story D-<n> -Type Defect -Title "..." -AcText "expected behaviour"` (or `-V1` when it exists in V1), linked to the story.
### Done when
- [ ] reproduced (or "cannot reproduce" with evidence); root-cause rule identified or the top 2 candidates
- [ ] defect folder has steps, expected vs actual, tracer report, suspected rule(s)


## Route the fix
Root cause found -> `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Reopen -Id <story> -Agent defects -Note "<defect ID>: <rule>"` (capped by pipelineMaxDefectCycles) -> `RESULT: NEXT(pegadev, <defect ID + suspected rules>)` (pegadevlead if the rule is in a lead task). Cap hit -> BLOCKED.
