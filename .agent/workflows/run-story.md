---
description: "Run a story end to end as the coordinator"
---

Role: Business Lead (`@role-businesslead`). If that role rule is not active in this conversation, read `.agent/rules/role-businesslead.md` first.
Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Run story <ID> as the coordinator (story-flow skill). If it has no folder yet (`tools\Memory.ps1 List-Items`), set it up first with `tools\V1.ps1 To-WorkItem -Number <ID>` (only this ID). Then Set-CurrentItem -Agent businesslead and loop tools\Pipeline.ps1 Next -Agent businesslead -> Hop -> do the stage in the owning role (read its rule; your own stage first) -> RESULT until BLOCKED, a hard stop or DONE. The stages tick the phase tracker (`tools\Pipeline.ps1 Phase -Id <ID>`); Merged and Deployed only with my explicit OK. Ask me only for BLOCKED items. Pega browser stages run in this conversation. "pause" -> `tools\Pipeline.ps1 Pause`; "override: skip <rule>" -> `tools\Pipeline.ps1 Override`.
