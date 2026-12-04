---
name: dev-build
description: "plan (design plan, plan.md, task split) and build (entry check, full dev rights, rule locks, Log-Change, export, build gate, revisions, dry run). Use for any rule change in dev/test."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Design plan, task list, or building and checking in Pega rules in L1-L6.
**Tools:** `.\tools\Export-Rules.ps1`, `.\tools\Memory.ps1`, `.\tools\Open-PegaSession.ps1`, `.\tools\Pipeline.ps1`
**KB:** KB-01, KB-04, KB-05, KB-06, KB-09, KB-11, KB-12, KB-14, KB-25, KB-29
**Workflows:** `/browser-check`, `/export-and-review`, `/split-dev-tasks`

**Practice:** In L1-L6, check in rules without asking. Ask first only for deletes, merges, enabling job schedulers or queue processors, and Merged / Deployed.

# Dev plan and build
Owner: Pega Dev Lead (plan, build share, check-ins) and Pega Dev (build share). `<key>` = your role key.

## Dev entry
Act: pick the fastest useful next step for the claimed task (often open the env and the first rule). Rule **check-in in L1-L6 without asking**. Never Prod; never credentials/`-Reset`. Ask only for deletes, merges, JS/QP enable.


## Stage `plan` (Dev Lead)
Entry: testcases AND spec done (`.\tools\Pipeline.ps1 Next`). Start from `architecture/pega-notes.md`, `architecture/rules-inventory.md` and the Architect's exports (rules, references, findings).
0. **Research, then design** (with the Architect's notes): in dev/test export the rules, create a test case and trace it where the behaviour is unclear; add what you find to `architecture/pega-notes.md` and the inventory. Write `<item>/dev/design-plan.md` from `templates\design-plan.template.md`: approach, rules (from the inventory), toggle, and a `## Gap checklist` - every gap `- [x]` closed with its answer, or an open `- [ ]` for the user. The plan gate needs every gap closed (flow rule `design-gaps`). The Business Lead waits for it. As soon as the design plan is written, and again whenever it is revised, attach or replace it on the VersionOne story: `.\tools\V1.ps1 Attach-StoryDocs -Number <ID> -Kind design-plan`. Report the attachment names and confirm they are on the story. If the upload fails, report it and continue; do not block.
1. `<item>/dev/plan.md` from `templates\plan.template.md` - planning is **complete** here: `## Scope`, `## Rules`, `## Changes per rule` (the exact, smallest change for every rule in rule-list.txt), `## Task split` (every task ID), `## Acceptance checks`; no TODO/TBD/<placeholder> (recommended; `devReadyGate` off by default in 1.1.18). Also toggle, order/dependencies, test-case mapping, risks.
2. Split into **roughly equal, independent tasks; no rule in two tasks** (use the **dev-tasks** skill):
 `.\tools\Memory.ps1 Add-Task -Story <ID> -Title "..." -Rule "A;B" -Estimate 2 [-Depends T1]` for each, then `.\tools\Memory.ps1 Assign-Tasks -Story <ID>` (balanced by estimate between you and Pega Dev).
3. Write `dev/rule-list.txt` (all rules of the story).
### Done when (plan)
- [ ] design-plan.md written, gap checklist closed; attached to the VersionOne story (`Attach-StoryDocs -Kind design-plan`) or the failure reported
- [ ] plan.md complete (all 5 sections, gate `dev-ready`); tasks.md: every task has rules, owner and estimate; loads within ~1h of each other
- [ ] `.\tools\Pipeline.ps1 Check -Id <ID> -Stage plan` -> GATE PASS; then `.\tools\Pipeline.ps1 Start -Id <ID> -Stage build -Agent <key>`

## Story branch (before the first save)

Create the story branch in Dev Studio via Playwright (`pega-portal-browser`) before saving any rule:

1. Read the team code from `.\tools\V1.ps1 Get-UserSettings` (`local\user.json` `teamCode`). If it is missing, ask once and run `.\tools\V1.ps1 Set-Team -Code <XX>`. Never hardcode a team code.
2. Branch name = `<teamCode>_B<story number digits>` (drop the hyphen in the story id; for example team code `PP` and story `B-3143284` -> `PP_B3143284`).
3. Create that branch if it does not already exist. Add the story's target rulesets to the branch.
4. Add the branch to the user's `_Bot` operator / access group so check-ins land in the branch.
5. Save and check in rules into that branch. For each target ruleset, use the next available patch under the feature RSV (for example `EBSFW:03-59-xx` when the RSV is `03-59`), creating the version if needed, via read-only lookups.
6. Before merge, save the product file `EBS_<teamCode>_B<story>` (for example `EBS_PP_B3143284`) on the branch. It lists each target ruleset version with min=max equal to the exact version used; never include the branch ruleset.
7. Branch merges need the user's explicit OK.

When Pega asks for a password to lock or unlock a ruleset version or a branch, enter the default Pega password `install` (the same default used for the `_Bot` operator) without asking. Do not echo it in chat.

## Full Pega developer rights (dev and test environments only)
You do everything a standard Pega developer does **without asking per action**: check out, edit, Save As, save, check in, create and update cases, run flows and test flows - in dev and test (allowlisted hosts only). Use the **pega-portal-browser** skill on your own `playwright` Edge window (the user signs in there once with the developer's own login). At a sign-in/2FA/Windows prompt you tell the user and wait.

### Rule locks + task board (the two devs never collide)
- **The Pega checkout is the real lock.** Before editing a rule, open it and read who has it checked out. Another operator -> do not edit; claim another task or `RESULT: BLOCKED(<rule> checked out by <operator>)`. Private edit is not a lock: only with the user's OK.
- Pick work only with `.\tools\Memory.ps1 Claim-Task -Agent <key> -Story <ID>` - kit locks (`memory/shared/locks.md`) keep the two local devs apart (exit 3 = locked by the other dev: claim another; locks expire after `lockTtlHours`).
- A rule not in your task? `.\tools\Memory.ps1 Lock-Rule -Agent <key> -Rule "Class|Name|Rule-Type"` before checkout; never edit a rule locked by someone else.
- After EVERY save / check-in: `.\tools\Memory.ps1 Log-Change -Agent <key> -Story <ID> -Rule "Class|Name|Rule-Type" -RuleSet "RS:01-01-01" -Action save|checkin|saveas|create -Text "what changed"` (journal + AI-assisted label).
- Finish a task: `.\tools\Memory.ps1 Set-Task -Story <ID> -TaskId Tn -Status done` (releases locks) -> immediately `Claim-Task` the next one. Never sit idle while a task is claimable.
- New logic goes behind the parent feature's existing toggle from spec.md. Do not create a toggle when working a story; create a toggle only when starting a new feature.
- After each save: re-open the rule and read back status, ruleset version and checkout; journal what you saw.
- Session expired mid-edit: sign in again with `config.json` `pegaLogin` (`.\tools\Get-ConfigValue.ps1`; MFA still goes to the user), then re-open the rule and check its checkout before continuing.
- **Dry run**: no Save / check-in; write the exact change to `<item>/dev/dryrun-<task>.md` (rule, field, old -> new) and Log-Change with `-Action plan`.

### Done when (your share of stage `build`)
- [ ] your tasks are `done`, your locks released, every save/check-in logged
- [ ] rules checked in; `<item>/dev/rule-list.txt` lists them (`Class|RuleName|RuleClass|RuleSet|Version`)
- [ ] export done: run `.\tools\Export-Rules.ps1 -Item <ID>` (prints the URL); `browser_navigate` it in your `playwright` window (sign in with `pegaLogin` if needed); then `.\tools\Export-Rules.ps1 -Item <ID> -WaitOnly -Review` -> `<item>/exports/` + review facts
- [ ] when ALL tasks are done: `.\tools\Pipeline.ps1 Check -Id <ID> -Stage build` -> GATE PASS (checks the latest export: every rule-list rule found, none still checked out, saved after the build started)

### Revisions from CodeReview
Your inbox gets "REVISION round n/3" with the findings file and reopened tasks. Claim them, fix, Log-Change, export again, run the build gate, `RESULT: DONE`. The user can also just say "fix X": fix it, log it, export, and hand to CodeReview yourself.

### Lead extras
You do the final check-ins / merge requests (**branch merges need the user's explicit OK**), keep the board moving (reassign: `Set-Task -Story <ID> -TaskId Tn -Owner pegadev`) and run the build gate when both devs are done.


## Handoffs and conversations (Dev Lead)
- **Every handoff is concrete and self-contained** (template: story-flow skill, Handoff template): item ID, branch, ruleset + version,
 the exact rules (`Class|Name|Type`, new or existing), numbered steps, the acceptance check, out of scope, where to report. Put it
 in the task (`.\tools\Memory.ps1 Edit-Task -TaskId T<n> -Text ..`) and the worker's inbox. The worker builds at once - no re-analysis.
- **Long work in its own conversation**: anything long - a build task, analysis or design, test execution, multi-step browser work - can run in its own Agent Manager conversation: send the handoff, then tell the user in one line "Open a new conversation, @-mention role-pegadev, say: continue <ID> T<n>". Each conversation keeps running while the user talks to the other. A short question to another role is answered by reading that role's rule and doing it here.
- Steer a worker: `.\tools\Memory.ps1 Send-AgentNote -Agent pegadevlead -To pegadev -Story <ID> -Text "STEER: <change>"`; workers run
 `.\tools\Memory.ps1 Check` between steps. Board changes after a claim: `Edit-Task` (title, rules, depends, note) keeps locks consistent.
