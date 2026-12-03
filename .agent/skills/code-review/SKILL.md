---
name: code-review
description: "review a rule export against the spec, toggle and guardrails; findings table; exact ruleset version; approve (bound to the export content hash) or revise (max 3 rounds). Use for any independent review."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Independent review of a rule export against the spec, toggle and Pega practices.
**Tools:** `.\tools\Export-BranchRules.ps1`, `.\tools\Export-Rules.ps1`, `.\tools\Review-RuleExport.ps1`
**KB:** KB-06, KB-09, KB-10, KB-11, KB-12, KB-25, KB-29
**Workflows:** `/export-and-review`, `/review-export`

**Practice:** Do not edit rules during review. Approve or return a revision with findings. Flag unnecessary new rules, extra layers, or verbose step comments (minimal change). Flag missing toggle protection on new logic (reuse the parent feature's toggle; do not create a story toggle).

# Code review
Owner: Code Review. Any role asked for an independent review may use it - never review your own change.

## Stage `review`
Entry: build done (`.\tools\Pipeline.ps1 Next`). Use the **rule-export** skill.
1. `.\tools\Review-RuleExport.ps1 -Path <<item>/exports/RuleExports_...> -Story <ID>` (add `-Path latest` for the last export).
2. Check against architecture/spec.md, the toggle, Pega guardrails (KB 06 09 10 11 12 25 29), logging, error handling, hard-coded values, performance, minimal change (flag unnecessary new rules / steps, extra layers, verbose step comments - never ask to drop a requirement). No browser and no edit tools: you review the export only.
3. Write `<item>/reviews/review-round-<n>.md`: findings table | Rule | Severity (blocker/major/minor) | Finding | Fix | Owner dev |. Owner = the task owner in dev/tasks.md.
### Done when (review)
- [ ] every rule in dev/rule-list.txt reviewed; findings have rule + fix + owner
- [ ] exact ruleset version: the story holds the feature RSV (e.g. `03-59`); read the exact version of the checked-in rules from the export (review facts) and record it: `.\tools\Pipeline.ps1 Set -Id <ID> -RulesetVersion <EBSFW:03-59-05> -ProductVersion <03.59.05> -Note "exact version from export <folder>"` (must sit under the feature RSV; product version = ruleset version; approval is refused without an exact `RuleSet:NN-NN-NN` - flow rule `exact-version`). The product file lists each target ruleset version with min=max; never the branch ruleset.
- [ ] no blocker/major left -> `.\tools\Pipeline.ps1 Review -Id <ID> -Result approved -Findings reviews/review-round-<n>.md`
- [ ] otherwise -> `.\tools\Pipeline.ps1 Review -Id <ID> -Result revise -Dev <owner> -Findings reviews/review-round-<n>.md [-Tasks T2,T3]` (reopens the tasks, notifies the dev; round 3 still failing -> BLOCKED: escalate to the user)


## Approval is bound to the export
`Pipeline.ps1 Review -Result approved` stores `- Approved export: <folder> sha256:<hash>` (content hash of the latest `exports\RuleExports_*`). With `exportHashGate` on, a newer/changed export invalidates approval (review -> todo). Lean default (`exportHashGate` false): drift is a note only - re-review if needed. Never approve an export you did not review.
