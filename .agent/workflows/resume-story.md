---
description: "Show where a story is and continue it"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Run `.\tools\Pipeline.ps1 Status -Id <ID>` (and `Next` when you continue), summarise the stage table in 5 lines (Paused, blocked and blocked items first), then continue the story loop (story-flow skill) from each agent's `resume from` pointer - never redo finished work. Paused: `.\tools\Pipeline.ps1 Resume -Id <ID>` first. If something is BLOCKED, tell me exactly what is needed and how to override a flow rule. A bare RSV like `03-59` applies to every ruleset (story-flow skill). Before build, create the story branch as in the story-flow / dev-build skills.
