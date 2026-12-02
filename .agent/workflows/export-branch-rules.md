---
description: "Export every rule in a Pega branch by branch id (BEFORE base + AFTER branch copies, or AfterOnly)"
---

Role: Code Review (`@role-codereview`). If that role rule is not active in this conversation, read `.agent/rules/role-codereview.md` first.
Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Export all rules in the branch <branch> following the `export-branch-rules` skill (`Export-BranchRules.ps1`; BEFORE base and AFTER branch copies, or `-AfterOnly`). Report the output folder from `_last_branch_export.txt`.
