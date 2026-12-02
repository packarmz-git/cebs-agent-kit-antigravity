---
name: work-item
description: "Work item folders work/<Team>/<PI>/Stories|Defects|Features/<ID> (stories B-, defects D-, features E-): create only for IDs the user names, switch, read the layout, pipeline.md stage state and the phase tracker. Use when a story, defect or feature ID is mentioned."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** First-run setup, V1 token or team, or intake of a VersionOne story or defect.
**Tools:** `tools\Memory.ps1`, `tools\Pipeline.ps1`, `tools\Setup-Tokens.ps1`, `tools\V1.ps1`
**KB:** KB-00, KB-07, KB-13, KB-17, KB-18, KB-32
**Workflows:** `/new-work-item`, `/setup-tokens`, `/story-intake`, `/sync-sprint-from-v1`

# Work items
Layout (owned by Business Lead; `work/` stays local, never committed):
```
work/<Team>/<PI>/Features/E-xxxxx/ feature: README, feature-context.md, ac/ (v1-item.json, feature-children.json; no pipeline, no phases - a group header on the dashboard)
work/<Team>/<PI>/Stories/B-xxxxx/ story
work/<Team>/<PI>/Defects/D-xxxxx/ defect
```
- `work/<Team>/` exists only after the team is validated in V1. No team saved yet: `To-WorkItem` takes it from the item's own V1 Team (an Epic: the one team its children are on), validates it and saves it like Set-Team. Only when V1 has no team or the items are on several teams, ask with the numbered list: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\V1.ps1 List-Teams` -> the user picks -> `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\V1.ps1 Set-Team -Pick <n>`.
- `<Team>` is the team's display name when one is set (`Set-Team -DisplayName "Pega Pioneers"` for V1 `COM-CE-CEBS-PEGAPIONEERS`; the V1 name and oid stay in local\user.json). Setting or changing it renames / merges the old team folder; no user file is ever deleted.
- Every kit writer goes through the layout resolver: nothing is ever written to a top-level `work/<ID>/`. Old flat folders are merged into the nested one automatically on the next To-WorkItem / Migrate-Work (state kept; a file that differs on both sides is kept and warned about).
- `<PI>` comes ONLY from the item's own V1 attributes (1.1.6 order). Feature (Epic): its PI field (`config.v1PiFields`), then its **Planning Level** (`Scope.Name`, e.g. `CEBS - CY26 - PI.05` -> `CY26-PI.05`). Story/defect: its PI field, then its sprint (`Timebox.Name`, `CEBS - CY26 - PI.05.01` -> `CY26-PI.05`), then the parent feature's PI field, then the parent feature's Planning Level (`Super.Scope.Name`). Else `NoPI`. Never the team's current PI. ac/v1-item.json records `piSource`. An item in NoPI that later gets a PI is moved when its folder holds only kit-generated files; otherwise a warning says to move it by hand.
- Images and files in the V1 description / AC and the item's V1 attachments are downloaded to `ac/files/<oid number>-<name>.<ext>` (`ac/files/index.md` lists them; max 50 MB each, max 20 per context-only feature child; re-runs add no duplicates). `ac/v1-ac.md` is the V1 HTML as Markdown with the images in place (same wording and order); `ac/v1-ac.html` is the raw HTML. Files that could not be downloaded are listed with their V1 URL for the browser fallback.
- Folders are created ONLY for IDs the user names: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\V1.ps1 To-WorkItem -Number B-1234567[,D-7654321]` (max 25). A feature `E-` also creates a folder for each child story/defect (all non-deleted children, max 100, each under its own PI). A story/defect with a parent feature also pulls the feature and every child (all statuses): siblings are filed **context only** (README `Pipeline: context only`, no pipeline.md, phases 'not started'; `Pipeline.ps1` refuses to run them - exit 4) and `Features/E-x/feature-context.md` is (re)written. Read it (Get-Context shows it as FEATURE CONTEXT) before analyzing the item. To work on a sibling the user asks for it: `To-WorkItem -Number <ID>` makes it active. Re-adding refreshes the context and files new children.
- `Get-OpenWork` / `Sync-Sprint` only LIST (numbered, max 25 rows with the total, `-Filter`); they never create folders. Show the list, let the user reply with numbers or IDs, then To-WorkItem just those.
- Manual item (no V1): `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 New-WorkItem -Story <ID> -Title .. -AcText .. -PI <PI>` (needs a saved team).
- Old flat `work/<ID>/` folders (1.1.0 and earlier): `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Memory.ps1 Migrate-Work` moves them (Setup-Workspace.ps1 runs it; without a saved team they stay put with a warning).
- Tools find an item by ID wherever it is; Get-Context prints its folder on the `Work item:` line.

| Folder / file | Owner | Content |
|---|---|---|
| README.md, ac/ | BusinessLead | V1 scope, AC (ac.md is synced from the dashboard SCOPE), ac/v1-ac.md (V1 text as Markdown), ac/v1-ac.html (raw), ac/v1-item.json (PI, piSource, parent, team) |
| ac/files/ | tools (To-WorkItem) | images and attachments from V1 + index.md - BL, QA and Architect view every one |
| pipeline.md | all | shared stage state - read it, continue from it (`powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Next -Id <ID>`) |
| status.json | tools | phase tracker (below) - change it only with `tools\Pipeline.ps1 Phase` |
| architecture/ | Architect | spec.md, design checks |
| test-cases/ | QA | <ID>_testcases.csv, results.md |
| test-data/ | TestData | synthetic data only |
| dev/ | Dev Lead + Dev | plan.md, tasks.md, rule-list.txt |
| exports/, reviews/ | Dev / CodeReview | rule exports, review reports |
| tracers/, defects/, screenshots/ | QA / Defects / all | tracer reports, defect notes, screenshots |
| journal.md, notes.md | all | every change / note (tools write these) |

## Phase tracker (stories and defects, not features)
Phases: V1 info retrieved -> Analyzed (Business, QA test cases, Architect spec) -> Development started -> Development complete (incl. code review passed) -> Test data (spec after deploy) -> Testing started -> Testing complete -> Merged -> Deployed. Each has status (not-started / in-progress / done / blocked), time, agent and a one-line note.
- Pipeline stages tick them automatically (intake -> Business, testcases -> QA test cases, spec -> Architect spec, plan/build/review -> Development, testdata -> Test data, signoff/qaexec -> Testing).
- Show: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Phase -Id <ID>`. Set: `-Set <phase> [-Status in-progress|done|blocked|not-started] -Note "..." -Agent <you>`. Keys: v1info, analyzed, analyzed.business, analyzed.qacases, analyzed.archspec, devstarted, devcomplete, testdata, teststarted, testcomplete, merged, deployed.
- **merged** and **deployed** are hard stops: only after the user's explicit OK, with `-UserOk -Note "user OK <time>"`.
- Views: `dashboard/items/<ID>.md` per item; the dashboard groups Team > PI > feature with a row of phase checkmarks per story/defect.

## Decisions, PPM evidence, release row
- Decisions in `<item>/status.json`, confirmed by the user (offer the default `Phase -Id <ID>` shows; never invent one): `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Set -Id <ID> -RulesetVersion <RS:01-02> -TargetRelease <yyyy-MM-dd> [-ReleaseName "<name>"] [-ProductVersion 01.02.03] [-PpmNumber <n>] [-ManualSteps yes|no] [-DependentProduct "No|Yes - <what>"] [-SystemDependency "..."] [-Developer "<name>"] [-TestedBy "<name>"] [-Octane <id>] [-Description "..."] -Note "user confirmed <time>"`. Ruleset version + target release are required before plan/build. The story holds the **major** version (`RS:01-02`: next available version in it); Code Review records the exact version (`RS:01-02-03`) before approval. Product version = ruleset version (`01.02.03`); a value outside the story version is refused unless the user OKs it (`-UserOk`).
- Evidence folders: `PPM/CodeReview/` (human review - a person uploads it; never write or fake it), `PPM/TestCases/` (copied at the testcases gate), `PPM/L6-Attestation/` (after the L6 deploy), `ManualSteps/` (when manual steps = yes). Merged needs CodeReview + TestCases (+ ManualSteps); Deployed needs L6-Attestation.
- Flag `MISSING for <ID>: ...` and `RELEASE ROW ...: missing ...` lines to the user in one line.
- Release row: automatic after Testing complete + L6 attestation (or Deployed); by hand `tools\Pipeline.ps1 ReleaseRow -Id <ID>` -> `work/<Team>/Releases/<yyyy-MM-dd>_<name>/release-table.html|.csv|release.json`. Never email it - the user pastes it.
- URL unknown? Ask once, save with `tools\Memory.ps1 Url -Set -Name "<site>" -Url https://...`, reuse with `tools\Memory.ps1 Url -Name "<site>"`.

Switch: `tools\Memory.ps1 Set-CurrentItem -Agent <you> -Story <ID>` (each chat/agent has its own current item); list: `tools\Memory.ps1 List-Items` (Team, PI, kind).
Pipeline commands (all need `-Id <ID>`): `Next | Status | Start -Stage s -Agent a | Check -Stage s | Review -Result approved/revise -Dev d -Findings f | Signoff | Block -Stage s -Note why | Hop -Agent a | Heartbeat -Stage s | Reopen -Note why | Phase [-Set p]`. `Set -Stage/-Status` and `-Force` are for the user only (decision flags are fine); `ReleaseRow` writes the release table row.
