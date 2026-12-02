---
description: "Show where a story is and continue it"
---

Role: Business Lead (`@role-businesslead`). If that role rule is not active in this conversation, read `.agent/rules/role-businesslead.md` first.
Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Run `tools\Pipeline.ps1 Next -Id <ID> -Agent businesslead` and `tools\Agent-Status.ps1 -Item <ID>`, summarise the stage table in 5 lines (Paused, blocked and stale agents first), then continue the story loop (story-flow skill) from each agent's `resume from` pointer - never redo finished work. Paused: `tools\Pipeline.ps1 Resume -Id <ID>` first. If something is BLOCKED, tell me exactly what is needed and how to override a flow rule.
