---
description: "Set up a work item from VersionOne for the ID(s) I name"
---

Role: Business Lead (`@role-businesslead`). If that role rule is not active in this conversation, read `.agent/rules/role-businesslead.md` first.
Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Set up the work item(s) <ID>. Run `tools\V1.ps1 Test-Auth` (no token: run `tools\Setup-Tokens.ps1 -Name V1` yourself - a secure popup appears; never ask for a token in chat). If `tools\V1.ps1 Get-UserSettings` says no team is saved: run `tools\V1.ps1 List-Teams` (add `-Name <part>` if I give part of a name), show me the numbered list (use the chat question/options UI if you have it) and after I pick run `tools\V1.ps1 Set-Team -Pick <n>` with the same filter - never type the team name yourself. No id given: `tools\V1.ps1 Get-OpenWork` (numbered list, max 25, creates nothing), show it and let me reply with numbers or IDs. Then `tools\V1.ps1 To-WorkItem -Number <ID>[,<ID>...]` for exactly the items I named (browser fallback per the versionone skill); a feature E- also sets up its child stories/defects. Folders go to work/<Team>/<PI>/Stories|Defects|Features/<ID>, with the PI from the item's own V1 fields (or its parent feature's) - never the team's current PI. Check the AC are testable, meet your Done-when list, run the intake gate (stories/defects), then keep going with the story loop (story-flow skill) until BLOCKED or DONE.
