---
description: "Add, change, or remove an item in this team's SCOPE.md and push it so other clones get it on the next pull"
---

When the dev asks to add, change, or remove a team instruction, announcement, focus item, or regression defect list entry:

1. Draft the exact public-safe entry (IDs, short neutral titles, priority, owner as initials or a handle, short neutral instructions only; no secrets, customer data, hostnames, or logs).
2. Show the exact entry to the dev and wait for OK. Do not run the tool until they agree.
3. Run `.\tools\Update-TeamScope.ps1` with `-Add`, `-Remove`, or `-FromFile`, plus `-Section` and `-Message`. Use this clone's team code only. To edit another team's file, get an explicit OK and pass `-Team <CODE> -Confirm`.
4. If the script prints `AGENT: TEAM-SCOPE-BLOCKED`, fix or shorten the entry, show it again, and only re-run after the dev agrees. If it prints `AGENT: TEAM-SCOPE-PR`, tell the dev the compare URL and that main could not be updated (they need write access, or they can open the pull request). If it prints `AGENT: TEAM-SCOPE-PUSHED`, other agents will get the change on their next `/update-kit` or daily update.
