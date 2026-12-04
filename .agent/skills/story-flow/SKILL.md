---
name: story-flow
description: "How a CEBS story moves through its stages in this single conversation: intake, test cases, spec, plan, build, review, test data, sign-off, QA execution. Use whenever a story ID should move forward."
keywords: story, pipeline, stages, intake, build, review, resume, run-story
---

# Story flow (single conversation)

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Prerequisites:** a work-item ID the user named; Windows PowerShell from the kit folder; Playwright MCP only if a stage needs the Pega browser.
**Tools:** `.\tools\Pipeline.ps1`, `.\tools\Memory.ps1`, `.\tools\V1.ps1`.
**KB:** KB-00 (index), KB-32 (glossary). Stage-specific skills add their own KB docs (see `docs/CONTEXT-MAP.md`).
**Workflows:** `/run-story`, `/resume-story`, `/file-ppm-docs`.

## Practice

You do every stage yourself in this conversation. There is no hand-off to another persona. Context stays in this chat; the user may open a new chat for a side task (that chat starts from the orientation rule, `GEMINI.md`, and this skill loaded cold).

Ask the user only for missing info or a hard stop (sign-in, an approval, a missing URL, delete / merge / JS-QP, Merged / Deployed).

## Feature RSV

Stories are assigned to a feature, and the feature is assigned a single RSV (release set version). A user-given RSV like `03-59` is the feature's release version for **all** rulesets, not one ruleset only.

- Record it with `.\tools\Pipeline.ps1 Set -Id <ID> -RulesetVersion 03-59` (bare `NN-NN` is the RSV; `RuleSet:NN-NN` is also accepted). Never invent an RSV.
- Do not ask which ruleset major version to target when an RSV is given.
- Ask for the RSV only if none is given and it cannot be derived from the feature (`.\tools\Pipeline.ps1 Phase -Id <ID>` defaults: V1 field, a sibling under the same feature, or last used).
- For each ruleset the story touches (EBS, EBSFW, and so on), use the next available patch version under that major-minor (for example `EBSFW:03-59-xx`), creating that version if it does not exist yet. Discover existing versions with the kit's normal read-only lookups (Dev Studio or `db-query` on the rule views).
- Exact `RuleSet:NN-NN-NN` versions are recorded at code review. Product version equals the exact ruleset version (`03-59-05` -> `03.59.05`).
- The product file lists each target ruleset version with min=max set to that exact version. Never put the branch ruleset on the product file.

## Feature toggles

Toggles are created at the feature level, not per story. When working a story, do not create a toggle. Reuse the parent feature's existing toggle if the change needs gating (look it up from the feature or epic, or ask if it can't be found). Create a toggle only when starting a new feature.

## Story branch (before build)

Create the story branch in Dev Studio via Playwright (`pega-portal-browser`) before the first save:

1. Read the team code from kit settings: `.\tools\V1.ps1 Get-UserSettings` (`local\user.json` `teamCode`). If it is missing, ask once and run `.\tools\V1.ps1 Set-Team -Code <XX>`. Never hardcode a team code.
2. Branch name = `<teamCode>_B<story number digits>` (drop the hyphen in the story id; for example team code `PP` and story `B-3143284` -> `PP_B3143284`).
3. Create that branch if it does not already exist. Add the story's target rulesets to the branch.
4. Add the branch to the user's `_Bot` operator / access group so check-ins land in the branch.
5. Save and check in rules into that branch.
6. Before merge, save the product file `EBS_<teamCode>_B<story>` (for example `EBS_PP_B3143284`) on the branch. It lists each target ruleset version with min=max equal to the exact version used; never include the branch ruleset.
7. Branch merges need the user's explicit OK.

When Pega asks for a password to lock or unlock a ruleset version or a branch, enter the default Pega password `install` (the same default used for the `_Bot` operator) without asking. Do not echo it in chat.

## Stages

Order: intake -> test cases + spec (can proceed once both exist) -> plan -> build -> review -> test data -> sign-off (if enabled) -> QA execution.

## VersionOne story docs (when written or revised)

Do not wait until the end of the flow. Attach each artifact to the VersionOne story when it is first written, and again whenever it is revised. Report the attachment names and confirm they are on the story. If the upload fails or a file is missing, report it and continue; do not block.

- Test cases (skill `qa-testing`, when the CSV is written or revised): `.\tools\V1.ps1 Attach-StoryDocs -Number <ID> -Kind test-cases`
- Design plan (skill `dev-build`, when `dev/design-plan.md` is written or revised): `.\tools\V1.ps1 Attach-StoryDocs -Number <ID> -Kind design-plan`
- AI code review (skill `code-review`, when `reviews/review-round-<n>.md` is written or revised, including a revise round): `.\tools\V1.ps1 Attach-StoryDocs -Number <ID> -Kind code-review`

The command replaces the existing same-name attachment when V1 allows it; otherwise it uploads a new file with a `-rev-N` suffix.

Loop:

1. `.\tools\Pipeline.ps1 Next -Id <ID>`
2. Do the work of that stage using the matching skill (intake, qa-testing, pega-research, dev-build, code-review, test-data).
3. End the stage with exactly one last line: `RESULT: DONE` or `RESULT: ASK(<one clear question>, resume from: <step>)` or `RESULT: BLOCKED(<hard stop>)` or `RESULT: NEXT(<note>)`.
4. `.\tools\Pipeline.ps1 Check -Id <ID> -Stage <stage>` when the gate should pass. Repeat until BLOCKED, a hard stop, or DONE.

If the item has no folder yet (`.\tools\Memory.ps1 List-Items`), set it up first with `.\tools\V1.ps1 To-WorkItem -Number <ID>` (only that ID) and follow the `intake` skill.

Pega browser stages use the Playwright MCP tools (`pega-portal-browser`). If those tools are missing, ask the user to refresh the `playwright` server, then continue.

"pause" -> `.\tools\Pipeline.ps1 Pause -Id <ID> -Note "<next step>"`. "override: skip <rule>" -> `.\tools\Pipeline.ps1 Override` (user only, with `-UserOk`). Merged and Deployed only with the user's explicit OK.

Long work can stay in this conversation, or the user can start a new chat and `/resume-story <ID>` (files on disk are the source of truth; the new chat will not have this chat's messages).

## PPM docs and the team story log (part of done; automatic)

- **Filing is part of done and automatic; nobody asks for it.** `Pipeline.ps1` (Status, Next, Check, Review, Signoff, Phase) files the docs on its own once development or testing is complete and the CR / TC (/ manual steps) files exist, and files the L6 results once they appear in `PPM\L6-Attestation`. You never ask "should I file the docs?". When the output says `PPM FILING due` with `AGENT: ASK-INITIALS`, `CONFIRM-PI` or `ASK-RELEASE`, ask the dev that ONE value in one short question, then `.\tools\Invoke-PpmFiling.ps1 -Id <ID> -Reviewer <YY>` (or `-Pi`, `-Release`); it is remembered in `<item>\ppm-filing.json`. When it says `waiting for: human code review`, ask the dev for the CR file and save it in `PPM\CodeReview`. `PPM FILING due` blocks Signoff and Merged (like `RELEASE ROW due`) until filed or the dev explicitly defers (`-Defer Complete -UserOk -Note "user: .."`). `AGENT: STORY-LOG-TITLE`: write a short neutral title yourself and run `.\tools\Update-StoryLog.ps1 -Story <ID> -Title '...'`. A locked workbook is retried on the next run (do not hand it to the dev).
- Manual override (`/file-ppm-docs`): `.\tools\File-PpmDocs.ps1 -Story <ID> -Release <YYYY-MM> -Pi '<PI>' -Dev <XX> -Reviewer <YY> -Title '<short neutral title>'`. It files `B<nnn>_CR_<reviewer>`, `B<nnn>_TC_<dev>` and `B<nnn>_Manual_Steps` (if present) in the team SharePoint folder (`PPM - TC + CR\<CODE> CY<yy> PI <nn>\<Mon YYYY>\CR | TC | Manual Steps`), adds the story to the release's master workbook, and adds the story to `team/<CODE>/STORIES.md`. Defects (`D-` IDs) go straight into the PI folder's `Defects` folder.
- After the L6 deploy, once the L6 attestation is in `PPM\L6-Attestation`, the kit runs `-Stage L6` on its own (files `B<nnn>_L6_Results` in `Test Attestation`, updates the workbook row and the story log).
- The release month is year and month only. Confirm the PI and the release month with the dev if they cannot be derived. If the team folder is not set up, the tool prints `AGENT: SETUP-TEAM-PPM-FOLDER` (`.\tools\Show-TeamPpmFolder.ps1`). Details: workflow `/file-ppm-docs`.

## Review (after build)

The same agent runs the review in this conversation (skill `code-review`). Export **all** rules on the story branch (`export-branch-rules` / `Export-BranchRules.ps1`), not only `dev/rule-list.txt`. Check the export against the story description and acceptance criteria (VersionOne / Octane or the story notes), and record logic gaps, missing requirements, consistency problems and risks. There is no hand-off and no second reviewer.

Details of gates and limits: `docs/pipeline.md`.
