---
description: "Business Lead: first-run checks, intake of a VersionOne story or defect (AC, files, confirmed decisions), then the intake gate"
---

Role: Business Lead (`@role-businesslead`). If that role rule is not active in this conversation, read `.agent/rules/role-businesslead.md` first.
Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Intake <ID> (stage intake): follow the `intake` skill end to end - first-run checklist (V1 token, team), `tools\V1.ps1 To-WorkItem -Number <ID>` for exactly the item named, the AC check, the user-confirmed decisions, then `tools\Pipeline.ps1 Check -Id <ID> -Stage intake`. Report in a few lines.
