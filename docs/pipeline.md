# Pipeline

State lives in `<item>/pipeline.md`. The conversation you talk to runs `.\tools\Pipeline.ps1 Next`,
does the next stage in this conversation (it loads the matching skill from `docs/CONTEXT-MAP.md`), reads the stage's `RESULT:` line and
repeats - no start command. A new chat can resume from the files on disk (`/resume-story`).

| # | Stage | Owner | Exit gate (`.\tools\Pipeline.ps1 Check`) |
|---|---|---|---|
| 1 | intake | Business Lead | README + at least 1 AC |
| 2 | testcases | QA Lead | CSV rows; every AC id referenced |
| 3 | spec | Architect | spec.md >= 300 chars, names the feature's toggle, lists rules; (designGate) architecture/pega-notes.md + rules-inventory.md with evidence |
| 4 | plan | Pega Dev Lead | (designGate) dev/design-plan.md with a closed gap checklist; **plan.md complete (gate `dev-ready`, below)**; tasks with rules, owners, no shared rule; rule-list.txt |
| 5 | build | Pega Dev Lead + Pega Dev | all tasks done, no live locks, change logged; **latest export's facts**: every rule-list rule found, none checked out, each task rule saved after the build started (dry run: `dev/dryrun-*.md`) |
| 6 | review | same agent (skill `code-review`) | all rules on the story branch exported and reviewed against the story description and AC; approved (needs the exact ruleset version), or revise (reopens tasks; round > max -> BLOCKED) |
| 7 | testdata | Test Data | test-data/test-data-spec.md filled (no `TEMPLATE:` line), names a test case (`pipelineTestDataStage`) |
| 8 | signoff | user | only if `pipelineQaSignoff` is true (asked once) |
| 9 | qaexec | QA Lead | results.md: a row per CSV TC_ID, Pass/Fail/Blocked, evidence file exists, every Fail has a defect ID |

Stages 2 and 3 run in parallel; plan starts when both are done. Test data comes after code review and deploy.

Attach each story artifact to VersionOne when it is written or revised, not only at the end of the flow: `.\tools\V1.ps1 Attach-StoryDocs -Number <ID> -Kind design-plan` (when the design plan is written), `-Kind test-cases` (when the test case CSV is written), `-Kind code-review` (when the AI review file is written, including a revise round). The command replaces the existing same-name attachment when V1 allows it; otherwise it uploads a new file with a `-rev-N` suffix. Report the attachment names and confirm they are on the story. If the upload fails, report it and continue; this is not a pipeline gate.

## Proportional workflow
| Request | Path | What runs |
|---|---|---|
| Question | direct tool use (fastest-source skill) | no pipeline, no ritual |
| Small change | `Pipeline.ps1 Track -Id <ID> -Track small -Note ..` | intake, testcases, build, review, signoff (if on), qaexec; spec, plan and testdata are `skipped (track small)`; no dev-ready gate |
| Complex change | full pipeline (default; `-Track full` restores skipped stages) | every stage |
Approvals, evidence and hard stops are the same on every track (feature RSV + target release, exact version at review,
export + review facts, QA evidence, merged / deployed only with the user's OK).

## Verified state, approval binding, acceptance
- **Current verified state**: one section per story plan (`dev\plan.md`) - `Memory.ps1 Verified -Story <ID> -Text .. -Source ..
  -Env L3 [-Version ..]` writes `fact | source | env | version | verified date by agent`; `-Supersedes "old text"` moves a fact
  to `## History` (never deleted). Get-Context shows it under PROGRESS; agents trust it and do not re-verify.
- **Approval is bound to the export**: `Review -Result approved` stores `- Approved export: <folder> sha256:<hash>` (content
  hash of the latest `exports\RuleExports_*`). Next / Status / any command recomputes it; a newer or changed export sets
  review back to `todo` ("approval invalidated: export changed") and qaexec to retest.
- **QA gates**: the qaexec gate = *execution complete* (every case run with evidence). *Acceptance passed* = no Fail / Blocked
  case left open. *Accepted exception* = the user's decision for one case: `AcceptException -Id <ID> -Case TC3 -UserOk -Note
  "user: .."` (only with the user's explicit OK). Next prints `ACCEPTANCE: passed | open (<TC ids>)`; merged / deployed refuse while it is open.

## Dev-stage entry gate: plan complete before Dev
Planning is essentially finished before a story moves to the Dev stage (build), so the devs go straight to Pega.
`.\tools\Pipeline.ps1 Check -Stage plan` and `.\tools\Pipeline.ps1 Start -Stage build` both refuse (flow rule `dev-ready`) unless
`<item>/dev/plan.md` (template `templates\plan.template.md`) has these sections, each with real content - no `<placeholder>`, TODO or TBD:

| Section | Must contain |
|---|---|
| `## Scope` | what changes, behind which feature toggle (reuse the parent feature's toggle); what is out of scope |
| `## Rules` | the rule list (same rules as `dev/rule-list.txt`) |
| `## Changes per rule` | the exact change for **every** rule in `dev/rule-list.txt` (each rule named) |
| `## Task split` | every task ID on the board (`dev/tasks.md`) with its rules / owner |
| `## Acceptance checks` | how each change is proven (test case ID, read-back, export diff) |

The refusal lists what is missing, e.g. `BLOCKED (flow rule 'dev-ready'): plan.md not ready for Dev: '## Scope' missing; ...`.
Only the user can skip it ("override: skip dev-ready" -> `Override -Id <ID> -Rule dev-ready -UserOk -Note ...`); an admin `-Force`
also bypasses it. `config.devReadyGate = false` turns the gate off for the whole kit.

**Once in Dev:** the dev's first tool call is `browser_navigate` (Playwright MCP) to the env URL for its task's first rule - no
re-reading of spec/plan/exports, no re-analysis; the change to make is the task's lines under `## Changes per rule`. Target time to
the browser: under 1 minute. `Pipeline.ps1 Next` prints this on the build line. A gap found in Dev is `RESULT: ASK` to the Dev Lead.

## Versions
The story holds the feature **RSV**, a major-minor like `03-59`. Stories are assigned to a feature, and the feature is assigned a
single RSV: that value applies to **all** rulesets the story touches (EBS, EBSFW, and so on), not one ruleset only. `Set -RulesetVersion`
accepts bare `03-59` and `RuleSet:03-59`. For each ruleset, use the next available patch under that RSV (for example `EBSFW:03-59-xx`),
creating it if needed, discovered with the kit's read-only lookups. Do not ask which ruleset major version to target when an RSV is given;
ask for the RSV only if none is given and it cannot be derived from the feature. Code Review records the exact version (`EBSFW:03-59-05`)
before approval. Product version = the exact ruleset version (`03.59.05`). The product file lists each target ruleset version with min=max
equal to that exact version, and never includes the branch ruleset. A value outside the feature RSV is refused unless the user OKs it
(`Set ... -UserOk`, only with the user's explicit OK).

## Flow overrides, pause, status
- Flow rules: `order`, `decisions`, `research`, `design-gaps`, `dev-ready`, `exact-version`, `testdata`. A block prints the rule and the override. Only the
  user overrides ("override: skip <rule>" / "proceed anyway"): `Override -Id <ID> -Rule <rule> -UserOk -Note "<words>"` (journal +
  `local\flow-overrides.log`; `-Clear` removes it). Hard stops (Prod, tokens, deletes, merges, sign-in) are never overridable.
- Breakpoint: `Pause -Id <ID> -Note "<next step>" [-Questions ..] [-Baton <role>]` writes a checkpoint; the conversation stops and the dashboard shows Paused. `Resume -Id <ID>` continues.
- Status: `.\tools\Pipeline.ps1 Status -Id <ID>` shows stage state so a new conversation can resume from the files.

## Where each stage runs
Planning stages (testcases, spec, plan) are research and writing: files in the item folder, no Pega edits. Build, review
and QA execution use the Playwright browser in this conversation; ask the user first for anything that deletes, merges or
enables JS/QP, and for sign-in, 2FA or a missing URL. The loop is the same in every case; hard stops are enforced by the tools.

## Stage result contract
Each stage (yours, or a worker conversation you started with a handoff) ends with exactly one last line:
`RESULT: DONE` | `RESULT: ASK(<one clear question or action for the user>, resume from: <step>)` | `RESULT: BLOCKED(<hard stop>)` |
`RESULT: NEXT(<agent key>, <note>)`.
Anything the user can resolve - sign-in, 2FA, an approval, a choice, a DB yes/no, a missing URL - is `ASK`: ask the user at once, then
continue the same stage with the answer. `BLOCKED` is only for a hard stop nobody can clear now.
Handoffs are concrete (story-flow skill: Handoff template); the receiver starts at once, no re-analysis.
Long stages (build, analysis, test run, multi-step browser work) may run in their own Agent Manager conversation (story-flow skill, Handoff template).

## Commands
`Status` and `Next` are read-only (fall back to `-Agent`'s current item); every other command needs `-Id`.
`Init`, `Start -Stage -Agent`, `Check -Stage`, `Block -Stage -Note`, `Review -Result approved|revise -Dev -Findings [-Tasks]`,
`Signoff -Note`, `Hop` (optional bookkeeping, before each stage), `Heartbeat -Stage` (long stages), `Reopen -Note` (defect -> build),
`Track -Track small|full`, `AcceptException -Case <TC> -UserOk -Note`.
`Set` and `-Force` are user-only (need `CEBS_ADMIN=1` in the user's own terminal) and are journaled as FORCED.
While a file named `STOP` exists in the kit folder every command except Status exits 9 (PAUSED): create the empty file to pause every agent, delete it to resume.

## Limits (config)
| Key | Default | When exceeded |
|---|---|---|
| `pipelineMaxReviewRounds` | 3 | review BLOCKED |
| `pipelineNoProgressHops` | 3 hops to the same agent with no state change (item files + stage states; bookkeeping ignored) | first open stage BLOCKED "no progress" |
| `pipelineMaxHops` | 100 (backstop only, 1.1.16) | first open stage BLOCKED |
| `pipelineGateRetries` | 3 Checks in a row with the SAME failure reason (a different reason starts again at 1) | stage BLOCKED |
| `pipelineMaxDefectCycles` | 2 Reopens | qaexec BLOCKED |
| `staleStageMinutes` | 30 | Next shows STALE - resume |
