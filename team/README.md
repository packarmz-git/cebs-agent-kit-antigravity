# Team scope of work

Each team that uses this kit keeps a scope file at `team/<CODE>/SCOPE.md` (for example `team/PP/SCOPE.md` for Pega Pioneers). The kit owner or a team lead updates that file and pushes it before the daily call (announcements, regression defects, focus items, notes).

Start a new team's file by copying `templates/team-scope.template.md` to `team/<CODE>/SCOPE.md` and filling the team name, code, and date.

## Team code

The non-secret team code is kit config `team` (default `PP` in `config.example.json`). A clone can override it in `config.json`. If it is missing, the agent asks the dev to set it. The agent then reads only `team/<that code>/SCOPE.md` and ignores every other folder under `team/`.

## This repository is public

`SCOPE.md` is self-contained and is the source of team instructions (git/pull). Write the actual announcements, regression defect list entries, focus items, and short neutral instructions in the file. SharePoint links are optional references only. The agent works from SCOPE.md alone when no SharePoint sync is configured and does not block work waiting for sync. Put only IDs, short neutral titles, priority, owner, short neutral instructions, and optional links in `SCOPE.md`. Never put customer data, account numbers, or internal investigation detail in this repo.

Check with `.\tools\Show-TeamScope.ps1`. After summarizing new or changed items, run `.\tools\Show-TeamScope.ps1 -MarkRead`.

## Enterprise Case Documents (SharePoint)

SharePoint sync is optional. The library to sync is kit-wide, not per team: the TOP-LEVEL Documents library of the Enterprise Case SharePoint site. The public URL belongs in `config/enterprise-case-documents.md`: `https://myfedex.sharepoint.com/sites/EnterpriseCase/Shared%20Documents` (library root). Do not invent or change the URL without the kit owner. Devs who set it up click Sync on that Documents library at the top level, not a Pega Pioneers folder, not any other team folder, and not a subfolder. The agent records the local OneDrive path of that Documents library root in `local/enterprise-case-documents-sync.json` (gitignored; older `local/team-sync.json` files are still read) with `.\tools\Show-TeamSync.ps1 -Path '<folder>'` and verifies the folder exists. Paths in `team/<CODE>/SCOPE.md` are optional references inside that already-synced library. The agent never asks for credentials. If the folder is missing, the agent reminds the dev until sync is set up, but keeps using `team/<CODE>/SCOPE.md` and does not block work.
