---
description: "List my team's current sprint items (numbered) and set up folders only for the ones I pick"
---

Role: Business Lead (`@role-businesslead`). If that role rule is not active in this conversation, read `.agent/rules/role-businesslead.md` first.
Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Run `tools\V1.ps1 Test-Auth` (no token: run `tools\Setup-Tokens.ps1 -Name V1` yourself - a secure popup appears; never ask for a token in chat). If `tools\V1.ps1 Get-UserSettings` says no team is saved: run `tools\V1.ps1 List-Teams` (add `-Name <part>` if I give part of a name), show me the numbered list (use the chat question/options UI if you have it) and after I pick run `tools\V1.ps1 Set-Team -Pick <n>` with the same filter - never type the team name yourself. Then `tools\V1.ps1 Sync-Sprint` (timebox <timebox>; add `-Filter <text>` if I ask). It only LISTS: a numbered table (#, ID, type, title, PI, status), max 25 rows with the total, and creates NO folders. First run: `tools\V1.ps1 Get-Meta -Asset Story -Find Accept` to discover/cache the AC and PI fields. Show me the list and ask which ones to set up; when I reply with numbers or IDs, run `tools\V1.ps1 To-WorkItem -Number <ID>[,<ID>...]` for exactly those. Do not change the current item and do not start any pipeline.
