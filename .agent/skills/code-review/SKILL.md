---
name: code-review
description: "Export all rules on the story branch and review them, in this conversation, against the story description and acceptance criteria, the spec, toggle and guardrails. Findings table; exact ruleset version; approve or revise (max 3 rounds). The same agent that built the change runs this review."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** The story is in the review stage, or the user asks to review the change for a story. You run this review yourself in this conversation.
**Tools:** `.\tools\Export-BranchRules.ps1`, `.\tools\Export-Rules.ps1`, `.\tools\Review-RuleExport.ps1`, `.\tools\V1.ps1`
**KB:** KB-06, KB-09, KB-10, KB-11, KB-12, KB-25, KB-29
**Workflows:** `/export-and-review`, `/review-export`, `/export-branch-rules`

**Practice:** Do not edit rules during review. Approve or return a revision with findings. Flag unnecessary new rules, extra layers, or verbose step comments (minimal change). Flag missing toggle protection on new logic (reuse the parent feature's toggle; do not create a story toggle). Identify logic gaps, missing requirements, consistency problems and risks against the business requirements.

# Code review
The same agent that built the story runs this review in this conversation. There is no hand-off and no second reviewer.

## Stage `review`
Entry: build done (`.\tools\Pipeline.ps1 Next`).

1. Export **all** rules on the story branch (not only `dev/rule-list.txt`) with the **export-branch-rules** skill: `.\tools\Export-BranchRules.ps1 -Branch <branchId> -Env <L?> -Item <ID>` (branch id is `<teamCode>_B<story digits>` from the story-flow skill / `.\tools\V1.ps1 Get-UserSettings`; `-AfterOnly` is fine when a before/after pair is not needed). On `BRANCH: URL`, `browser_navigate` in Playwright, then re-run with `-WaitOnly`.
2. `.\tools\Review-RuleExport.ps1 -Path <after-export-or-latest> -Story <ID>` (add `-CompareTo <before>` when a BEFORE export exists).
3. Check the export against the **business requirements**: the story description and acceptance criteria from VersionOne (or Octane if that is where the story lives), or from the story notes in the item folder. If those are missing, fetch them before reviewing; do not invent requirements. Also check `architecture/spec.md` (if present), the feature toggle, and Pega guardrails (KB 06 09 10 11 12 25 29): logging, error handling, hard-coded values, performance, minimal change (flag unnecessary new rules / steps, extra layers, verbose step comments - never ask to drop a requirement). Identify possible issues: logic gaps, missing requirements, guardrail or consistency problems, and risks. Do not edit rules during review. Playwright is allowed only to complete the branch export.
4. Write `<item>/reviews/review-round-<n>.md`: findings table | Rule | Severity (blocker/major/minor) | Finding | Fix |. Cover every exported branch rule, plus any acceptance criterion that the change does not meet.

### Done when (review)
- [ ] every rule on the story branch has been exported and reviewed; findings have a rule (or AC item) + fix
- [ ] the change was checked against the story description and acceptance criteria; logic gaps, missing requirements and risks are in the findings
- [ ] exact ruleset version: the story holds the feature RSV (e.g. `03-59`); read the exact version of the checked-in rules from the export (review facts) and record it: `.\tools\Pipeline.ps1 Set -Id <ID> -RulesetVersion <EBSFW:03-59-05> -ProductVersion <03.59.05> -Note "exact version from export <folder>"` (must sit under the feature RSV; product version = ruleset version; approval is refused without an exact `RuleSet:NN-NN-NN` - flow rule `exact-version`). The product file lists each target ruleset version with min=max; never the branch ruleset.
- [ ] after writing `reviews/review-round-<n>.md` (approve or revise), attach or replace that AI code review on the VersionOne story: `.\tools\V1.ps1 Attach-StoryDocs -Number <ID> -Kind code-review`. Report the attachment names and confirm they are on the story. If the upload fails or a file is missing, report it and continue; do not block
- [ ] no blocker/major left -> `.\tools\Pipeline.ps1 Review -Id <ID> -Result approved -Findings reviews/review-round-<n>.md`
- [ ] otherwise -> `.\tools\Pipeline.ps1 Review -Id <ID> -Result revise -Findings reviews/review-round-<n>.md [-Tasks T2,T3] [-Dev <owner>]` (reopens the tasks; continue the fixes in this conversation; round 3 still failing -> BLOCKED: escalate to the user)

## Approval is bound to the export
`Pipeline.ps1 Review -Result approved` stores `- Approved export: <folder> sha256:<hash>` (content hash of the latest `exports\RuleExports_*` or branch export). With `exportHashGate` on, a newer/changed export invalidates approval (review -> todo). Lean default (`exportHashGate` false): drift is a note only - re-review if needed. Never approve an export you did not review.
