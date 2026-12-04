---
name: rule-export
description: "Export Pega rules as XML and review them (Export-Rules + Review-RuleExport). Use for any export request, after rule changes, for review."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** A design question, rules inventory, or writing the architecture spec (read-only in Pega); Design plan, task list, or building and checking in Pega rules in L1-L6.
**Tools:** `.\tools\Api-Spec.ps1`, `.\tools\Export-BranchRules.ps1`, `.\tools\Export-Rules.ps1`, `.\tools\Get-ConfigValue.ps1`, `.\tools\Memory.ps1`, `.\tools\Open-PegaSession.ps1`, `.\tools\Pipeline.ps1`, `.\tools\Review-RuleExport.ps1`, `.\tools\Search-KB.ps1`
**KB:** KB-01, KB-02, KB-04, KB-05, KB-06, KB-09, KB-10, KB-11, KB-12, KB-14, KB-19, KB-20, KB-25, KB-26, KB-29
**Workflows:** `/app-check`, `/browser-check`, `/export-and-review`, `/export-branch-rules`, `/review-export`, `/rule-export`, `/split-dev-tasks`, `/write-spec`

# Rule export
**Explicit request wins:** an export request runs `Export-Rules.ps1` first (not browser-first). + review
## "Export rule X": run the script first, nothing before it
`.\tools\Export-Rules.ps1 -Env <L?> [-Item <ID> | -NoItem] -Rules "<Class>|<Name>|<Type>" -Review`
- It prints the export URL (`EXPORT: URL <url>`) and does **not** open the Windows default browser (that browser is not
 signed in; exports would TIMEOUT). Then:
  1. `browser_navigate` the printed URL in the Playwright Edge window.
  2. If a Pega login appears, sign in yourself with `config.json` `pegaLogin` (`.\tools\Get-ConfigValue.ps1 -Path pegaLogin.username` / `pegaLogin.password`; never echo the values). MFA / SSO device prompts still go to the user. Then `browser_navigate` the export URL again.
  3. Run `.\tools\Export-Rules.ps1 -Item <ID> -WaitOnly -Review` (or `-ZipPath <file>`). Downloads may have GUID names with no extension; `-ZipPath` accepts those if the first bytes are `PK\x03\x04`.
- Branch on the result line:
 - `EXPORT: OK <folder>` - read the XML / review report and answer.
 - `EXPORT: URL <url>` - open it in Playwright as above, then `-WaitOnly`.
 - `EXPORT: NEEDS-SIGNIN` / `EXPORT: SIGNIN-URL` - sign in in Playwright with `pegaLogin` (Get-ConfigValue), then `browser_navigate` the export URL and `-WaitOnly`. Do not launch the Windows default browser (no `-OpenDefaultBrowser` unless the user asked for it).
 - `EXPORT: TIMEOUT env=<env> url=<export URL>` (exit 5) - NOT proof of a missing sign-in. Check the Playwright tab: zip or GUID file elsewhere -> `-ZipPath <file>`; still downloading -> `-WaitOnly`; a Pega sign-in page -> fill `pegaLogin` in that window, then `browser_navigate` the export URL again and `-WaitOnly`; an error page ("Resource Requested ...") -> report the printed URL, or, if the URL used `/PRServlet` because the app alias was missing, tell the user to get an updated config.json from Marshal Packard with `pegaApp` set.
 - `EXPORT: NEEDS-URL env=<env>` (exit 3) - ask the user that env's Pega URL once (`Memory.ps1 Pega-Url`), re-run.
 - `EXPORT: NEEDS-APP` (exit 3) - tell the user to get an updated config.json from Marshal Packard with `config.json` `pegaApp` set (their Pega application alias, the part after `/prweb/app/` in the Dev Studio URL; never contact Marshal yourself). Exports need it.
- No browsing, Dev Studio search, inbox or status first; every Pega role (Dev Lead, Dev, Architect, Code Review,
 Defects) runs it the same way.

## Details
Rule list format: `Class|RuleName|RuleClass|RuleSet|Version`, one per line in `<item>/dev/rule-list.txt`. Use the exact Applies-To class; do not use `*` for class (ExportRuleXMLBatch returns INVALID ENTRY).
Several rules in one call: `-Rules "A|B|Rule-X","C|D|Rule-Y"` (or one string with commas / a `-RulesFile`). The first
call prints the URL; after `browser_navigate`, run `-WaitOnly` alone. Do not pass `-OpenDefaultBrowser` in Antigravity.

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
**Class matching:** `ExportRuleXMLBatch` matches the exact Applies-To class (no inheritance). A wildcard `*` returns `INVALID ENTRY`. If the result is **NOT FOUND**, find the defining class (Dev Studio search, or a DB lookup on `pr4_rule` / the rule tables by `pyRuleName` with the `db-query` skill) and retry with that class. Example: `EBSCreateCase` is defined on `FedEx-EBS-Work`, not on the PackageResearch class.

**NOT FOUND** in `_summary.txt` (the tool prints `NOT FOUND: n - NEXT: ...` and this hint): run
`.\tools\Export-Rules.ps1 -Resolve -Item <ID> -DbEnv <L?>` (or `-NoItem`). ONE batched read-only query for all names (1.1.46; chunks of 200; LIKE on pxInsName / pyRuleName
in `pr4_rule_vw`, config `ruleLookupView`; latest version of each rule only, `-AllVersions` when the task needs older ones) gives the real pxObjClass / pyClassName / pxInsName (`RESOLVED: old -> new` lines), then
the export runs again with those keys. Passing `-DbEnv` to the export runs this by itself. DB env: `-DbEnv`, else `-Env`, else the env
whose saved Pega URL has the export host; unknown -> `EXPORT: NEEDS-DBENV` + ASK (KB doc 01 names each L env's server: the 23212 dev server is L1).
`EXPORT: NOT-RESOLVED` / `STILL NOT FOUND` = no such rule in the DB: check the name in Dev Studio and tell the user in one line.
**Versions (1.1.46):** Rule lookups and exports return only the LATEST version of each rule (highest `pyRuleSetVersion` per rule type, class, rule name and ruleset, or the version the app stack resolves). Use judgement to pull older versions or branch copies when the task actually needs them (version comparison, regression hunting, rollback, what is deployed to an env, a branch copy); no justification or asking needed. Prefer exact `pyRuleName` / `pyClassName` (`=` or `IN`) when the name is known; fragment `LIKE` searches are fine. Searches are capped at 20 rows by default; if a search hits the cap, narrow it (exact name, class, ruleset, latest version) rather than raising the limit; raise `-MaxRows` only when a full list is genuinely needed. Look up several rules or rows in one batched query (`IN` list / `OR` / join), never one query per item.
- URL: the default `Export-Rules` run already prints the URL. `browser_navigate` it in the playwright window; sign in with `pegaLogin` if needed; then `.\tools\Export-Rules.ps1 -Item <ID> -WaitOnly -Review` (or `-ZipPath <file>` for a GUID / extension-less PK download).
- When: during analysis (current rules, before designing) and again after check-in to verify what was saved.
- Or `.\tools\Export-Rules.ps1 -Item <ID> -Agent <you> -External -Review` (separate Edge window as a fallback), or `-ZipPath <zip>` for a zip you already have.
- Review: `.\tools\Review-RuleExport.ps1 -Path latest -Story <ID>` -> reviews/ (report + `.facts.json`: found/not found, checked out, saved time - the build gate reads it).
Architect (read-only research, 1.1.8): rules in `<item>/architecture/rules-to-export.txt`, then `.\tools\Export-Rules.ps1 -Item <ID> -RulesFile <item>\architecture\rules-to-export.txt` (prints the URL; `browser_navigate`, then `-WaitOnly`); the export lands in `<item>/exports/` and is listed in `architecture/pega-notes.md`. Rules marked `new` in `architecture/rules-inventory.md` are skipped (nothing to export yet).
Story version is a major version (`RS:01-02`): the export URL fills the ruleset name only; the exact version comes from the export at code review.
Every rule change ends with an export plus a CodeReview handoff.


## Where the zip and extract land
- Raw zip may land in `%USERPROFILE%\Downloads`, `<kit>\.playwright-mcp\`, `%TEMP%\.playwright-mcp\`, or `%TEMP%\playwright*` (e.g. `playwright-artifacts-*`). Names: `RuleExports_*.zip`, `RuleExports-*.zip` (hyphen), or a GUID with no `.zip` (PK zip bytes). `Export-Rules` copies/renames to `RuleExports_<stamp>.zip` then extracts.
- Extract: `work\<ID>\exports\<zipname>\` (or `work\_shared\exports\` with `-NoItem`).
- **Newest path pointer:** `work\_shared\exports\_last_export.txt` (also `work\<ID>\exports\_last_export.txt`). Read that first; never search the disk. `EXPORT: OK <folder>` prints the same path.

## Whole branch
"Export branch <id>" / before-after validation: use the **export-branch-rules** skill (`.\tools\Export-BranchRules.ps1`), not a hand-built rule list.
