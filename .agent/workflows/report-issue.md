---
description: "Report a kit bug or request a feature (one file in kit-bugs/ in the kit repo, Report-KitBug.ps1)"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Report this kit problem: <problem>. Follow the kit-feedback skill: `.\tools\Report-KitBug.ps1 -Tool <tool or workflow> -Title "..." -Happened "..." -Expected "..." -ErrorText "..." -Steps "..." -DevAsked` (feature request: `-Title "Feature request: ..."`). It writes one file to `kit-bugs/` in the kit repo and pushes it (`AGENT: KIT-FEEDBACK-PR` = give the dev the PR link; `AGENT: KIT-FEEDBACK-QUEUED` = waits in `local/kit-feedback-queue/` for Kit-Health or the daily run; `AGENT: KIT-REPO-ACCESS` = FedEx GitHub sign-in via SSO plus collaborator access from Marshal). Reply with the file name.
