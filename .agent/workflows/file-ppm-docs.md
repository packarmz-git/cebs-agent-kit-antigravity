---
description: "File a story's PPM docs (CR, TC, manual steps, L6 results) in the team SharePoint folder, update the release workbook and the team story log"
---

Manual override. Filing normally happens on its own (part of done): `tools\Pipeline.ps1`, Kit-Health and the daily run file the docs when they are due (`tools\Invoke-PpmFiling.ps1`). Use this workflow when the dev asks for it, or to file documents from outside the story folder. Values in angle brackets come from what the dev typed after the command; ask once if one is missing. Never ask for SharePoint or OneDrive credentials.

1. Run `.\tools\Show-TeamPpmFolder.ps1`. If it prints `AGENT: SETUP-TEAM-PPM-FOLDER`, walk the dev through it (sync their team's SharePoint library with OneDrive, then give you the local folder that contains `PPM - TC + CR`; record it with `-Path`), then continue. Do not invent a URL.
2. Collect (from the story folder, `Pipeline.ps1`, or ask): the story or defect ID, the release month (year and month only, for example `2025-10`; default is the story's target release date), the PI (for example `CY25 PI 05`; if you cannot derive it, ask and confirm it with the dev), dev initials (the dev), reviewer initials (who did the human code review), and a short neutral title in sentence case for the public story log (IDs, no names, no customer data, no hosts).
3. Show the dev the plan with `.\tools\File-PpmDocs.ps1 -Story <ID> -Release <YYYY-MM> -Pi '<PI>' -Dev <XX> -Reviewer <YY> -Check` (writes nothing): the target folders, the file names and what is already filed. Get the dev's OK.
4. File the documents:
   - Story complete: `.\tools\File-PpmDocs.ps1 -Story <ID> -Release <YYYY-MM> -Pi '<PI>' -Dev <XX> -Reviewer <YY> -Title '<neutral title>'` (add `-CrPath`, `-TcPath`, `-ManualPath` when the files are not in the story's own folder). It files CR, TC and Manual Steps if present.
   - After the story is deployed to L6 (never before): `.\tools\File-PpmDocs.ps1 -Story <ID> -Stage L6` (add `-L6Path` if needed). It files `B123456_L6_Results` in `Test Attestation`.
   - Defects: the same command with a `D-` ID. Defect docs go straight into the PI folder's `Defects` folder (no release folder, no per-defect folder, no workbook row).
5. Read the output:
   - Names: `B123456_CR_<reviewer initials>`, `B123456_TC_<dev initials>`, `B123456_Manual_Steps`, `B123456_L6_Results` (original extension kept, no hyphen after the B). Release folder = `Mon YYYY` (for example `Oct 2025`), never a day.
   - `[PPM] MISSING: ...` lines: tell the dev what is missing (the human code review is written by a person; never write or fake it).
   - `AGENT: CONFIRM-PI`, `AGENT: CONFIRM-RELEASE-FOLDER`, `AGENT: ASK-INITIALS`, `AGENT: ASK-RELEASE`, `AGENT: CONFIRM-DEFECTS-FOLDER`: ask the dev, then re-run with the answer (`-Pi`, `-ReleaseFolder '<existing name>'` or `-CreateRelease`, `-Dev` / `-Reviewer`, `-Release`). Never create a PI folder unless the dev says so (`-CreatePi`). Never rename or move existing folders.
   - `EXISTS-DIFFERENT` / `EXISTS-OTHER-NAME`: a different file is already filed. Ask the dev; use `-Replace` only after they agree. Nothing is ever deleted.
   - `AGENT: RELEASE-WORKBOOK-LOCKED`: the master workbook (one row per story, in the release folder) is open in Excel or syncing. It was NOT changed. Ask the dev to close it, then re-run with `-XlsxOnly`. `AGENT: CONFIRM-RELEASE-WORKBOOK` (several workbooks, unreadable file): ask which one is the master and re-run with `-Workbook '<name>'`. `AGENT: RELEASE-WORKBOOK-CSV`: the xlsx could not be written and a CSV was written instead; tell the dev.
   - `RELEASE ROW <ID>: missing ...`: those cells stay blank (never invent values). Ask the dev, record them with `Pipeline.ps1 Set`, then run `File-PpmDocs.ps1 -Story <ID> -XlsxOnly`.
   - Story log: `AGENT: STORY-LOG-PUSHED` (done), `AGENT: STORY-LOG-PR` (no write access: give the dev the compare URL), `AGENT: STORY-LOG-BLOCKED` (the public-repo safety check; shorten the title, sentence case, no names or hosts, and run `.\tools\Update-StoryLog.ps1 -Story <ID> -Title '<title>'`), `AGENT: STORY-LOG-GIT`.
6. Tell the dev in a few lines: which files were filed and where, what is missing, the workbook result, and the story log result.
