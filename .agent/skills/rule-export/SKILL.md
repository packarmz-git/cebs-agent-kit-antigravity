---
name: rule-export
description: "Export Pega rules as XML and review them (Export-Rules + Review-RuleExport). Use for any export request, after rule changes, for review."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** A design question, rules inventory, or writing the architecture spec (read-only in Pega); Design plan, task list, or building and checking in Pega rules in L1-L6.
**Tools:** `tools\Api-Spec.ps1`, `tools\Export-BranchRules.ps1`, `tools\Export-Rules.ps1`, `tools\Memory.ps1`, `tools\Open-PegaSession.ps1`, `tools\Pipeline.ps1`, `tools\Review-RuleExport.ps1`, `tools\Search-KB.ps1`
**KB:** KB-01, KB-02, KB-04, KB-05, KB-06, KB-09, KB-10, KB-11, KB-12, KB-14, KB-19, KB-20, KB-25, KB-26, KB-29
**Workflows:** `/app-check`, `/browser-check`, `/export-and-review`, `/export-branch-rules`, `/review-export`, `/rule-export`, `/split-dev-tasks`, `/write-spec`

# Rule export
**Explicit request wins:** an export request runs `Export-Rules.ps1` first (not browser-first). + review
## "Export rule X": run the script first, nothing before it
`powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Export-Rules.ps1 -Env <L?> [-Item <ID> | -NoItem] -Rules "<Class>|<Name>|<Type>" -Review [-TimeoutSec 90]`
- It opens the export URL in the default browser, prints `Export URL (opened): <url>`, and returns as soon as the zip is
 complete (Downloads and `.playwright-mcp\`, checked every 2 s; progress line about every 10 s). Branch on the result line:
 - `EXPORT: OK <folder>` - read the XML / review report and answer.
 - `EXPORT: NEEDS-SIGNIN env=<env> signin=<url>` (exit 4) - say "Export needs a Pega sign-in, opening the browser for you",
 run `tools\Export-Rules.ps1 -Env <env> -SignIn`, wait for the user's "signed in / continue", then re-run the same export at once.
 - `EXPORT: TIMEOUT env=<env> url=<export URL>` (exit 5, 1.1.15) - NOT a sign-in: never say "needs a sign-in" and never
 run `-SignIn` for it. Check the export tab (or ask in one line what it shows): zip saved elsewhere -> `-ZipPath <file>`;
 still downloading -> `-WaitOnly`; a Pega sign-in page -> the user signs in in that same window, re-run; an error page
 ("Resource Requested ...") -> report the printed URL (config `exportUrlForm: "servlet"` is the fallback form).
 - Run `-SignIn` ONLY after `EXPORT: NEEDS-SIGNIN` (the script saw Pega's sign-in page come back instead of the zip).
 - `EXPORT: NEEDS-URL env=<env>` (exit 3) - ask the user that env's Pega URL once (`Memory.ps1 Pega-Url`), re-run.
- No browsing, Dev Studio search, inbox or status first; every Pega role (Dev Lead, Dev, Architect, Code Review,
 Defects) runs it the same way.

## Details
Rule list format: `Class|RuleName|RuleClass|RuleSet|Version` (`*` = any class), one per line in `<item>/dev/rule-list.txt`.
Several rules in one call: `-Rules "A|B|Rule-X","C|D|Rule-Y"` (or one string with commas / a `-RulesFile`). Do not add
`-WaitOnly` to a call with `-Rules` - that call builds, opens and waits by itself; `-WaitOnly` alone is only for a URL you
opened yourself (`-UrlOnly` + browser_navigate).

RuleName = the rule's name key part, per type (the class is the Apply-to class):
| Rule type | RuleClass | RuleName example |
|---|---|---|
| Activity / Flow / Flow Action / Section / Harness | Rule-Obj-Activity / Rule-Obj-Flow / Rule-Obj-FlowAction / Rule-HTML-Section / Rule-HTML-Harness | `RunAutoAssignQueued` |
| Data Transform / When / Validate | Rule-Obj-Model / Rule-Obj-When / Rule-Obj-Validate | `SetCreateStageData` |
| Property | Rule-Obj-Property | `OverallSLAGoalTime` (NO leading period) |
| Declare Expression | Rule-Declare-Expressions (plural) | the name as pxInsName holds it - try `OverallSLAGoalTime`; NOT FOUND -> `-Resolve` |
| Decision Table / Tree / Map Value | Rule-Declare-DecisionTable / Rule-Declare-DecisionTree / Rule-Obj-MapValue | `GetRouting` |
| Data Page / Report Definition / SLA | Rule-Declare-Pages / Rule-Obj-Report-Definition / Rule-Obj-ServiceLevel | `D_Shipment` |
Names pass through as given (1.1.16; only a Property's leading period is dropped, and `Rule-Declare-Expression` becomes the plural).
How ExportRuleXMLBatch finds a rule: pxObjClass = RuleClass exactly and UPPER(pxInsName) LIKE `CLASS!NAME` (or `CLASS!NAME-%` /
`CLASS!NAME(%`; class `*` also `%!NAME`) - by pxInsName only, never pyRuleName, pzInsKey or pyPurpose. A Declare Expression's
pxInsName part can differ from the target property shown in Dev Studio.
**NOT FOUND** in `_summary.txt` (the tool prints `NOT FOUND: n - NEXT: ...`): run
`tools\Export-Rules.ps1 -Resolve -Item <ID> -DbEnv <L?>` (or `-NoItem`). One read-only Db-Query per name (LIKE on pxInsName / pyRuleName
in `pr4_rule_vw`, config `ruleLookupView`) gives the real pxObjClass / pyClassName / pxInsName (`RESOLVED: old -> new` lines), then
the export runs again with those keys. Passing `-DbEnv` to the export runs this by itself. DB env: `-DbEnv`, else `-Env`, else the env
whose saved Pega URL has the export host; unknown -> `EXPORT: NEEDS-DBENV` + ASK (KB doc 01 names each L env's server: the 23212 dev server is L1).
`EXPORT: NOT-RESOLVED` / `STILL NOT FOUND` = no such rule in the DB: check the name in Dev Studio and tell the user in one line.
- URL: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Export-Rules.ps1 -Env <L?> -Item <ID> -UrlOnly`; `browser_navigate` to it in your own playwright window (signed in to that env); then `tools\Export-Rules.ps1 -Item <ID> -WaitOnly -Review` (or `-ZipPath <file>` when Playwright names the saved file).
- When: during analysis (current rules, before designing) and again after check-in to verify what was saved.
- Or `tools\Export-Rules.ps1 -Item <ID> -Agent <you> -External -Review` (separate Edge window as a fallback), or `-ZipPath <zip>` for a zip you already have.
- Review: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Review-RuleExport.ps1 -Path latest -Story <ID>` -> reviews/ (report + `.facts.json`: found/not found, checked out, saved time - the build gate reads it).
Architect (read-only research, 1.1.8): rules in `<item>/architecture/rules-to-export.txt`, then `tools\Export-Rules.ps1 -Item <ID> -RulesFile <item>\architecture\rules-to-export.txt -UrlOnly` / `-WaitOnly`; the export lands in `<item>/exports/` and is listed in `architecture/pega-notes.md`. Rules marked `new` in `architecture/rules-inventory.md` are skipped (nothing to export yet).
Story version is a major version (`RS:01-02`): the export URL fills the ruleset name only; the exact version comes from the export at code review.
Every rule change ends with an export plus a CodeReview handoff.


## Where the zip and extract land
- Raw zip may land in `%USERPROFILE%\Downloads`, `<kit>\.playwright-mcp\`, `%TEMP%\.playwright-mcp\`, or `%TEMP%\playwright*` (e.g. `playwright-artifacts-*`). Names: `RuleExports_*.zip`, `RuleExports-*.zip` (hyphen), or a GUID with no `.zip` (PK zip bytes). `Export-Rules` copies/renames to `RuleExports_<stamp>.zip` then extracts.
- Extract: `work\<ID>\exports\<zipname>\` (or `work\_shared\exports\` with `-NoItem`).
- **Newest path pointer:** `work\_shared\exports\_last_export.txt` (also `work\<ID>\exports\_last_export.txt`). Read that first; never search the disk. `EXPORT: OK <folder>` prints the same path.

## Whole branch
"Export branch <id>" / before-after validation: use the **export-branch-rules** skill (`tools\Export-BranchRules.ps1`), not a hand-built rule list.
