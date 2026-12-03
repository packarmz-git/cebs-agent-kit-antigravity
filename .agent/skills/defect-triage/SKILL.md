---
name: defect-triage
description: "reproduce a failure, capture and analyse the tracer / Dynatrace / logs, find the root-cause rule, raise a defect work item and route the fix. Use for any failure or bug."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Reproduce a failure, analyse a tracer, or raise a defect.
**Tools:** `.\tools\Analyze-Tracer.ps1`, `.\tools\Dynatrace.ps1`, `.\tools\Get-LatestTracer.ps1`, `.\tools\V1.ps1`
**KB:** KB-04, KB-05, KB-06, KB-12, KB-24
**Workflows:** `/analyze-tracer`, `/triage-defect`, `/octane`

# Defect triage
Owner: Defects. Any role hit by a failure may use it.

Triggered by QA failures or the user. Use **tracer-analysis**, **kb-search** and **pega-portal-browser** (your own `playwright` Edge window: reproduce, open cases, run flows in dev/test - never Prod).
Dynatrace for the failed run: skill **dynatrace-test-check**. Open Dynatrace in the kit Playwright browser, hand off sign-in (stop on the sign-in page and wait until the user says they are done; never type credentials), go to Logs, apply segment `pcf-eai: 3534799`, set the time range, run the DQL from the skill, and summarize with a screenshot. Do not call `Get-DtTestErrors` or `Dynatrace.ps1 Check` (API rejected). If you need Octane (look up defect info, add a comment, or update an item), follow skill **octane-browser**: same login handoff, then do the work in the UI. Do not run `Octane.ps1`. VersionOne still needs `config.json` `versionOne.token`; never ask for a token in chat.
1. Reproduce; capture the tracer: `.\tools\Get-LatestTracer.ps1` then `.\tools\Analyze-Tracer.ps1 -Path latest -Item <ID>`.
2. Root cause: rule, step, data; check the item journal for the latest change to that rule.
3. Defect work item: `.\tools\Memory.ps1 New-WorkItem -Story D-<n> -Type Defect -Title "..." -AcText "expected behaviour"` (or `-V1` when it exists in V1), linked to the story.
### Done when
- [ ] reproduced (or "cannot reproduce" with evidence); root-cause rule identified or the top 2 candidates
- [ ] defect folder has steps, expected vs actual, tracer report, suspected rule(s)


## Route the fix
Root cause found -> `.\tools\Pipeline.ps1 Reopen -Id <story> -Agent defects -Note "<defect ID>: <rule>"` (capped by pipelineMaxDefectCycles) -> `RESULT: NEXT(pegadev, <defect ID + suspected rules>)` (pegadevlead if the rule is in a lead task). Cap hit -> BLOCKED.
