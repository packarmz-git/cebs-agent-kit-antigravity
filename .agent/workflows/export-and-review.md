---
description: "Export every rule on the story branch and review the change"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Export all rules on the story branch for <ID> following the export-branch-rules skill (`Export-BranchRules.ps1`; not only dev/rule-list.txt). On `BRANCH: URL`, `browser_navigate` in Playwright, then `-WaitOnly`. Then review that export in this conversation following the code-review skill (same agent; no hand-off): check it against the story description and acceptance criteria, and record findings. When the review file is written or revised, attach or replace the AI code review on the VersionOne story (`tools\V1.ps1 Attach-StoryDocs -Number <ID> -Kind code-review`); report the names, and if the upload fails, report it and continue.

DB lookups: latest version only, one batched query for several rules, 20-row searches (skill `db-query`).
