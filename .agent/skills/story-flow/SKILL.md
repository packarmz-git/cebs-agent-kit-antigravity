---
name: story-flow
description: "How a CEBS story moves through the roles with <item>/pipeline.md: the Next -> Hop -> stage -> result loop, gates, limits, resume. Use whenever a story ID should move forward."
---

# Story flow (self-advancing loop, no starting gun)
Order: Business Lead intake -> QA Lead test cases + Architect research + spec (rules inventory) -> Pega Dev Lead research + design plan (gap checklist) + plan/split -> Pega Dev Lead + Pega Dev build -> Code Review (max 3 rounds; exact ruleset version) -> deploy -> Test Data spec -> optional user sign-off -> QA Lead execute. Defects -> Defects -> rework (max `pipelineMaxDefectCycles`).

**The conversation the user talks to coordinates the story.** It runs the stage loop below. A stage owned by another role is done by reading that role's rule (`.agent/rules/role-<key>.md`) and its core skills, then doing the stage in that role, in the same conversation. Long stages (a build, an analysis, a test run, multi-step browser work) can instead run in their own Agent Manager conversation: start a new conversation, `@`-mention the role rule (for example `@role-pegadev`) and say `Take <ID> task <T?> - handoff in your inbox`. Conversations coordinate through files, not chat: the task board (`Claim-Task`, `Edit-Task`), the handoff in the inbox (`Send-AgentNote`), `Agent-Status`.

Loop (resume first: `Memory.ps1 Get-Context` PROGRESS + `tools\Agent-Status.ps1 -Item <ID>`; continue from the `resume from` pointer, never redo finished work):
1. `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Next -Id <ID> -Agent <your key>` - stage table + NEXT lines (stage, agent key, note); `YOURS (<stage>)` marks your own part. STALE = running with no update for `staleStageMinutes`: resume it.
2. For each NEXT line: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Hop -Id <ID> -Agent <key>` (counts hops; blocks after `pipelineMaxHops`), then do that stage in that role (see above) starting from the `RESUME FROM` pointer when there is one. Two NEXT lines (QA + Architect) are independent: do them one after the other, or in two conversations.
3. End every stage with a one-line result: DONE / NEXT(role, note) -> back to 1 (NEXT names an extra role to run now). ASK(<question>, resume from: <step>) -> ask the user that question now, then continue the SAME stage with the answer. BLOCKED (hard stop only) -> tell the user exactly what is needed, then continue from 1.
   Sign-in: the agent waits in the Playwright Edge window (pega-portal-browser skill); if the browser tools are missing, ask the user to refresh the playwright server in Antigravity's MCP settings and say "continue".
   A stage that stopped before it was done: "<name> stopped mid-task; handing back to <name> to continue from their notes" (never "cleared", "new instance" or "spin up").
4. Stop at: DONE (all stages done), a hard stop, or `signoff` (USER) - ask once, `tools\Pipeline.ps1 Signoff -Id <ID> -Note "<user's words>"`, continue.
Flow rules (order, decisions, research, design-gaps, exact-version, testdata) block with `BLOCKED (flow rule '<rule>')`: tell the user the rule and the override ("override: skip <rule>" / "proceed anyway"); only then `tools\Pipeline.ps1 Override -Id <ID> -Rule <rule> -UserOk -Note "<words>"` (journaled; hard stops are never overridable).
Pause / breakpoint: `tools\Pipeline.ps1 Pause -Id <ID> -Note "<next step>" [-Questions "<q>"] [-Baton <role>]` stops the loop (dashboard: Paused); `tools\Pipeline.ps1 Resume -Id <ID>` reads the checkpoint and continues.
Gate FAIL is not a user question: fix and re-check; after `pipelineGateRetries` fails the stage is BLOCKED.
Review: `tools\Pipeline.ps1 Review -Result revise -Dev <owner> -Findings f` reopens that dev's tasks (round > 3 -> BLOCKED). Defect: `tools\Pipeline.ps1 Reopen -Id <ID> -Note "<defect>"` sends the story back to build.

Ask the user only for: other hosts than the test environments, deletes, merges, enabling JS/QP, sign-in/2FA/Windows prompts, a missing token, round/hop/retry/defect limits, QA sign-off (`config.pipelineQaSignoff`). Everything else: decide, proceed, `tools\Memory.ps1 Add-Note -Kind decision`.
"Continue?" (request limit) is safe: state lives in the files - say continue and the loop resumes from Next. Planning mode (read-only) can only draft.

## Start, resume and end story work (only here, not for quick questions)
1. `tools\Memory.ps1 Set-CurrentItem -Agent <key> -Story <ID>` (each role has its own current item).
2. `tools\Memory.ps1 Get-Context -Agent <key> -Story <ID>`; read PROGRESS, continue from `resume from`; never redo finished work.
3. `tools\Memory.ps1 Get-Inbox -Agent <key> -MarkRead`; act on notes (STEER first).
4. While working: heartbeat `tools\Agent-Status.ps1 Set` every 2-3 min and at blockers, `Add-Note -Kind progress` after each output, `Memory.ps1 Check` between steps, `Pipeline.ps1 Pause` / `Resume` for breakpoints.
5. End: `Add-Note` + `Memory.ps1 Reflect -Text` + `Agent-Status.ps1 Set -State done`.

## Phase tracker
Every stage start/check/review updates the item's phases (status.json, `dashboard/items/<ID>.md`): intake -> V1 info + Analyzed/Business, testcases -> Analyzed/QA test cases, spec -> Analyzed/Architect spec, plan/build -> Development started, review approved -> Development complete, testdata -> Test data, signoff/qaexec -> Testing started/complete. Show with `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Phase -Id <ID>`. **Merged / Deployed** need the user's explicit OK: ask, then `tools\Pipeline.ps1 Phase -Id <ID> -Set merged -UserOk -Note "user OK <time>"`. Features have no phases; they are group headers on the dashboard.

## Handoff template
Every handoff (`Send-AgentNote`, task note, `Edit-Task -Note`, a note to the next role) is concrete and self-contained, so the receiver builds at once (no re-analysis):
```
HANDOFF <ID> <task> -> <agent>
Goal: <one sentence, the user-visible outcome>
Rules: <Class|RuleName|RuleClass|RuleSet:version> per line (exact, from the export / rules-inventory)
Branch / ruleset: <branch or RS:01-02>   Env: <L1-L6>   Depends: <T1, T2 or none>
Steps: 1. <exact change> 2. ... (field names, values, conditions verbatim from the spec)
Acceptance check: <how to prove it works: read-back, test case, export diff>
Known traps: <gotchas> | Open question: <none, or one yes/no for the user>
```
Receiver rule: a concrete handoff = start at step 1 at once. Re-analyse only what the handoff marks unknown; a wrong handoff = `Send-AgentNote` the sender with the exact gap, keep doing what is clear.

## Dev-stage entry gate
Plan should be clear enough to build (skill **dev-build**). `devReadyGate` defaults **off** - Start build is not blocked. Prefer the fastest useful action (often browser_navigate to the env URL for the first rule). See docs/pipeline.md.

## Parallel work in several conversations
- One conversation per role is enough for most work. For long work use the Agent Manager: a new conversation with the role rule `@`-mentioned. Each keeps running while you talk to the other.
- Coordinate through files, not chat: the task board (`Claim-Task`, `Edit-Task`), the inbox (`Send-AgentNote`), `Agent-Status`.
- Steering a running role from another conversation: `tools\Memory.ps1 Send-AgentNote -Agent <you> -To <X> -Text "STEER: <what to change>"`; every role runs `tools\Memory.ps1 Check -Agent <key> -Story <ID>` between steps and applies a STEER note first.
- Never two conversations on the same Playwright browser at the same time (one Pega session each); for two roles browsing in parallel enable the per-role servers (`tools\Enable-PlaywrightMcp.ps1 -Write -PerRole`).

## Check with another role
User says "check with <X>" (a role name): run `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Check -Agent <your key> -To <X key> [-Story <ID>]`, and read `tools\Agent-Status.ps1 -Item <ID> -Agent <X>` and `Get-Tasks -Story <ID>`. It prints X's status (step, resume from, blocked on, heartbeat age), X's tasks on the board, X's last actions and X's unread / STEER note count. Report how X is doing in 2-4 lines. Read-only: never mark X's inbox read, claim or edit X's tasks, write X's status, or send X a STEER note unless the user asks.

## Tracks: proportional workflow
- **Question**: no pipeline - direct tool use (fastest-source skill).
- **Small change** (a few rules, clear fix, no new design): `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Track -Id <ID> -Track small -Note "<why>"` - `spec`, `plan` and `testdata` become `skipped (track small)`; the dev builds from a short `dev/plan.md` (no dev-ready gate), Code Review reviews independently, QA runs the required test cases (`testcases` + `qaexec`), sign-off per config.
- **Complex change**: the full pipeline (default; `-Track full` restores skipped stages that are not done).
- Every track keeps evidence. L1-L6 work needs no extra approval beyond the user request; rule check-in is allowed without asking.

## Loop limits measure progress
`Pipeline.ps1 Hop` blocks only when the same agent is handed the same item state again `pipelineNoProgressHops` times in a row (no file changed in the item); `pipelineMaxHops` (default 100) is only a backstop. Gate retries count the SAME failure repeated (`pipelineGateRetries`); a different failure starts a new count. Review rounds and defect cycles stay policy caps.

## Item folder, feature context
Kit scripts live in `tools\`: always run them from the kit root as `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\<Script>.ps1 ...` and tell the user the same full path - never a bare `<Script>.ps1` (that fails from the kit root).
`<item>` below = the work item folder shown on the `Work item:` line of Get-Context (`work/<Team>/<PI>/Stories|Defects|Features/<ID>`); tools find it by ID.
Feature context: before analyzing a story/defect, read the FEATURE CONTEXT section of Get-Context (`Features/E-x/feature-context.md`: feature AC, every sibling with status, owner, PI, AC summary, dependencies; full V1 details in each `ac/v1-item.json`). Siblings marked `context` are context only - no pipeline run on them until the user asks (`To-WorkItem -Number <ID>`).
Always pass `-Story <ID>` / `-Id <ID>` to every write command. `PAUSED` (exit 9) = a STOP file exists in the kit folder: stop and report.

## Progress, pause, overrides
- **Heartbeat** (story work only, not quick questions): `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Agent-Status.ps1 Set -Item <ID> -Agent <key> -Step "<step>" -Action "<doing>" -Next "<resume from>"` when you start, every 2-3 minutes of work, and at every blocker (`-BlockedOn "<what>"`, `-LastError "<error>"`, `-State blocked`).
- **Write notes often** (less rework if you stop): after each finding, decision or output file `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Add-Note -Agent <key> -Story <ID> -Kind progress -Text "done: <x>; resume from: <next step>"`.
- **Flow rules** (order, decisions, research, design-gaps, exact-version, testdata) stop with `BLOCKED (flow rule '<rule>')`. Tell the user which rule blocks and how to override it: they say "override: skip <rule>" or "proceed anyway". Only then: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Override -Id <ID> -Rule <rule> -UserOk -Note "<the user's words>"` (journaled). Never override on your own.
- **Pause**: the user says "pause" / "breakpoint" -> `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Pause -Id <ID> -Note "<next step>"` and stop. "resume" -> `tools\Pipeline.ps1 Resume -Id <ID>`, then continue from the checkpoint.
- **Wording**: when a role stops before its stage is done, say "<name> stopped mid-task; handing back to <name> to continue from their notes." Never say "cleared", "new instance" or "spin up".

## When to stop and ask the user
- **Test environments only**: the kit tools reach `config.allowedHosts` (your saved Pega env URLs) and `webAllowedHosts`. Production is out of scope; if a page says production, stop.
- **Deleting rules or data, branch merges, and enabling job schedulers or queue processors need the user's explicit OK.**
- **Sign-in, 2FA, Windows prompts are the user's** (never type credentials): tell the user exactly what to do and wait for it - never end the task as BLOCKED for them.
- Pega checkout owned by another operator, a private edit, or >3 review rounds / gate retries / defect cycles (tools block).
- Missing/invalid token: if there's no token, run Setup-Tokens yourself (`powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Setup-Tokens.ps1 -Name V1`, `-Name DT`, `-Name OCTANE` or `-Name API [-ApiEnv L3]`; the user does not run it); a secure popup appears; never ask for a token in chat. Cancelled popup = ask the user to try again. Never print or read a token env var; never write a token to any file, memory or journal.
- QA sign-off when `config.pipelineQaSignoff` is true (ask once).
Anything the user can answer or do (sign-in, a URL, a yes/no, a choice, a token popup) is a question to ask in the conversation, not a BLOCKED: save your status (`Agent-Status.ps1 Set ... -Next`), ask one clear question, then continue from that step with the answer. BLOCKED is only for a hard stop nobody can clear now (cap reached, checkout owned by another operator).
The user is the DBA: a DB change, grant or data fix = one yes/no question to the user; never draft a DBA request, ticket or email.

URL unknown? Ask once, save with Memory Url -Set, reuse (`tools\Memory.ps1 Url -Name "<site>"`; `tools\Memory.ps1 Url -Set -Name "<site>" -Url https://...`; a new host needs the user's OK: add `-AllowHost`). Never put credentials or tokens in a URL.
Always: **new logic goes behind a toggle**; **every rule change ends with an export plus a Code Review handoff**; **log every save and check-in to the work item's journal (rule, ruleset/version, what changed)** (`tools\Memory.ps1 Log-Change`).

## End of every task (story work)
1. `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Add-Note -Agent <key> -Story <ID> -Kind note|finding|decision|next -Text "..."`
2. `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Reflect -Agent <key> -Text "<one lesson, or skip>"` (`-Supersedes "<old text>"` replaces an outdated lesson).
3. `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Agent-Status.ps1 Set -Item <ID> -Agent <key> -State done -Next "<what comes next>"`.
4. Label generated content "AI-assisted - verify".
