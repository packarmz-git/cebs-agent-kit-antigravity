# Team scope of work

Each team that uses this kit keeps a scope file at `team/<CODE>/SCOPE.md` (for example `team/PP/SCOPE.md` for Pega Pioneers). The kit owner or a team lead updates that file and pushes it before the daily call (announcements, regression defects, focus items, notes).

Start a new team's file by copying `templates/team-scope.template.md` to `team/<CODE>/SCOPE.md` and filling the team name, code, and date.

## Team code

The non-secret team code is kit config `team` (default `PP` in `config.example.json`). A clone can override it in `config.json`. If it is missing, the agent asks the dev to set it. The agent then reads only `team/<that code>/SCOPE.md` and ignores every other folder under `team/`.

## This repository is public

Put only IDs, short neutral titles, priority, owner, and links in `SCOPE.md`. Never put customer data, account numbers, or internal investigation detail in this repo. Keep richer detail in SharePoint. The agent asks the dev to open a link only when that detail is needed.

Check with `.\tools\Show-TeamScope.ps1`. After summarizing new or changed items, run `.\tools\Show-TeamScope.ps1 -MarkRead`.

## SharePoint library

Each SCOPE.md file has a SharePoint library section (library URL and optional document names, public links only). Devs open that library and click Sync on the TOP-LEVEL folder of the library, not a subfolder. The agent records the local OneDrive path in `local/team-sync.json` (gitignored) with `.\tools\Show-TeamSync.ps1 -Path '<folder>'`, verifies the folder exists, and reads team documents such as the regression defects list from there. It never asks for credentials. If the folder is missing, the agent reminds the dev until sync is set up.
