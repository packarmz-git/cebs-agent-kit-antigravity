---
description: "Report a kit bug or request a feature (one file in the SharePoint CEBS Agent Kit folder, Report-KitBug.ps1)"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Report this kit problem: <problem>. Follow the kit-feedback skill: `.\tools\Report-KitBug.ps1 -Tool <tool or workflow> -Title "..." -Happened "..." -Expected "..." -ErrorText "..." -Steps "..." -DevAsked` (feature request: `-Title "Feature request: ..."`). It writes one file to `Documents/CaseCrusadersSystems/CEBS Agent Kit/Bug Reports` (queued in `local/kit-feedback-queue/` if the library is not synced; act on `AGENT: SETUP-SHAREPOINT-SYNC` / `AGENT: SETUP-KIT-FEEDBACK-FOLDER`). Reply with the file name.
