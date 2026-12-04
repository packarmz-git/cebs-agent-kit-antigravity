---
description: "Export every rule in a Pega branch by branch id (BEFORE base + AFTER branch copies, or AfterOnly)"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Export all rules in the branch <branch> following the `export-branch-rules` skill (`Export-BranchRules.ps1`; BEFORE base and AFTER branch copies, or `-AfterOnly`). On `BRANCH: URL`, `browser_navigate` in Playwright, then re-run with `-WaitOnly`. Report the output folder from `_last_branch_export.txt`.

The tool batches its DB lookups (one query per step, BEFORE = latest base version per rule); never look rules up one query at a time.
