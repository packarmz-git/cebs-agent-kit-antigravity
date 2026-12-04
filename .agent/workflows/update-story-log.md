---
description: "Add or update a story in this team's public story log (team/<CODE>/STORIES.md), grouped by release month, and push it"
---

The story log lists the stories each team member worked, grouped by release (year and month only), with story ID, a short neutral title, dev and reviewer initials, PI, status, and which PPM docs are filed. `/file-ppm-docs` updates it for you; use this workflow only for a story that has no documents to file yet or to correct a row.

1. Draft the exact row: ID (B-123456 or D-123456), a short neutral title in sentence case, dev initials, reviewer initials, PI (for example `CY25 PI 05`), release month (`YYYY-MM`), status (In progress, Complete, L6 filed, Released). The repo is PUBLIC: IDs, neutral titles, initials, PI and month only. No names, employee IDs, user paths, host names, or customer data.
2. Show the dev the row and wait for OK. Then run `.\tools\Update-StoryLog.ps1 -Story <ID> -Title '<title>' -Release <YYYY-MM> -Pi '<PI>' -Dev <XX> -Reviewer <YY> -Status <status>` (use `-DryRun` first if unsure; `-Show -Member <initials>` lists a team member's stories).
3. `AGENT: STORY-LOG-PUSHED`: done. `AGENT: STORY-LOG-PR`: main could not be updated (no write access); give the dev the compare URL. `AGENT: STORY-LOG-BLOCKED`: shorten or rewrite the title and run again after the dev agrees.
