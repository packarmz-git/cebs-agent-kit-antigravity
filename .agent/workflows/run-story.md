---
description: "Run a story end to end in this conversation"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Run story <ID> using the story-flow skill, in this conversation. If it has no folder yet (`.\tools\Memory.ps1 List-Items`), set it up first with `.\tools\V1.ps1 To-WorkItem -Number <ID>` (only this ID). Then Set-CurrentItem -Agent businesslead and loop tools\Pipeline.ps1 Next -Agent businesslead -> Hop -> do the stage (load the matching skill) -> RESULT until BLOCKED, a hard stop or DONE. The stages tick the phase tracker (`.\tools\Pipeline.ps1 Phase -Id <ID>`); Merged and Deployed only with my explicit OK. Confirm the feature RSV (bare `NN-NN` like `03-59` covers every ruleset; do not ask which ruleset major version when an RSV is given). Ask me only for BLOCKED items. Pega browser stages run in this conversation. Before build, create the story branch as in the story-flow / dev-build skills. "pause" -> `.\tools\Pipeline.ps1 Pause`; "override: skip <rule>" -> `.\tools\Pipeline.ps1 Override`.
