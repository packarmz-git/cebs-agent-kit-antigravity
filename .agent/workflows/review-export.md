---
description: "Review the change for a story (all branch rules, in this conversation)"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Review the change for <ID> (stage review) following the code-review skill, in this conversation (same agent; no hand-off). Export all rules on the story branch if a full branch export is not already current, then check the export against the story description and acceptance criteria. Approve or revise with tools\Pipeline.ps1 Review. When the review file is written or revised, attach or replace the AI code review on the VersionOne story (`tools\V1.ps1 Attach-StoryDocs -Number <ID> -Kind code-review`); report the names, and if the upload fails, report it and continue.

DB lookups: latest version only, one batched query for several rules, 20-row searches (skill `db-query`).
