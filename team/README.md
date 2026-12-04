# Team scope of work

Each team that uses this kit keeps a scope file at `team/<CODE>/SCOPE.md` (for example `team/PP/SCOPE.md` for Pega Pioneers). The kit owner, a team lead, or a developer (through the agent) can add, change, or remove announcements, regression defects, focus items, and instructions, then push the file so other clones get it on the next pull.

Start a new team's file by copying `templates/team-scope.template.md` to `team/<CODE>/SCOPE.md` and filling the team name, code, and date.

## Team code

The non-secret team code is kit config `team` (default `PP` in `config.example.json`). A clone can override it in `config.json`. If it is missing, the agent asks the dev to set it. The agent then reads only `team/<that code>/SCOPE.md` and ignores every other folder under `team/`.

## This repository is public

`SCOPE.md` is self-contained and is the source of team instructions (git/pull). Write the actual announcements, regression defect list entries, focus items, and short neutral instructions in the file. SharePoint links are optional references only. The agent works from SCOPE.md alone when no SharePoint sync is configured and does not block work waiting for sync. Put only IDs, short neutral titles, priority, owner, short neutral instructions, and optional links in `SCOPE.md`. Never put customer data, account numbers, or internal investigation detail in this repo.

Check with `.\tools\Show-TeamScope.ps1`. After summarizing new or changed items, run `.\tools\Show-TeamScope.ps1 -MarkRead`.

## Pushing a change (agent)

When a dev asks to add, change, or remove an item, the agent shows the exact public-safe entry and gets the dev's OK, then runs `.\tools\Update-TeamScope.ps1` (`-Add`, `-Remove`, or `-FromFile`, with `-Section` and `-Message`). The tool edits only this clone's `team/<CODE>/SCOPE.md` (another team requires `-Team` and `-Confirm`), keeps the template structure, stamps new entries with the date and `git user.name`, safety-checks the diff, commits that path only (never `config.json` or `local/`), and pushes to main. If the push is rejected, it pushes `scope/<CODE>-<date>` and prints a compare URL; tell the dev. Developers need write access to the repo to update main directly; otherwise use the PR. Workflow: `/update-team-scope`. Other agents pick up the change on their next `/update-kit` or daily update.

## Enterprise Case Documents (SharePoint)

SharePoint sync is optional. The library to sync is kit-wide, not per team: the TOP-LEVEL Documents library of the Enterprise Case SharePoint site. The public URL belongs in `config/enterprise-case-documents.md`: `https://myfedex.sharepoint.com/sites/EnterpriseCase/Shared%20Documents` (library root). Do not invent or change the URL without the kit owner. Devs who set it up click Sync on that Documents library at the top level, not a Pega Pioneers folder, not any other team folder, and not a subfolder. The agent records the local OneDrive path of that Documents library root in `local/enterprise-case-documents-sync.json` (gitignored; older `local/team-sync.json` files are still read) with `.\tools\Show-TeamSync.ps1 -Path '<folder>'` and verifies the folder exists. Paths in `team/<CODE>/SCOPE.md` are optional references inside that already-synced library. The agent never asks for credentials. If the folder is missing, the agent reminds the dev until sync is set up, but keeps using `team/<CODE>/SCOPE.md` and does not block work.

## Story log (STORIES.md)

`team/<CODE>/STORIES.md` lists the stories each team member worked, grouped by release month (`## 2025-10 (Oct 2025)`), one row per story or defect: ID, short neutral title, dev and reviewer initials, PI, status, and whether the CR, TC, Manual Steps and L6 documents are filed. The agent updates it with `.\tools\Update-StoryLog.ps1` (usually through `/file-ppm-docs`) when a story completes and again when the L6 results are filed; the file is committed and pushed like SCOPE.md (safety check, rebase on a newer main, pull-request branch when main is protected). The repo is public: IDs, neutral titles, initials, PI and month only. Do not edit the tables by hand.
