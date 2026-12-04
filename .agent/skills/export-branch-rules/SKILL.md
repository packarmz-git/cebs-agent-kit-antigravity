---
name: export-branch-rules
description: "Export all rules in a Pega branch by branch id (BEFORE base + AFTER branch copies, or -AfterOnly). Use when asked to export a branch, dump branch rules, or before/after-validate branch changes (e.g. PP_B2950259, B2950259_Fix)."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Export Pega rules as XML, or export every rule in a branch.
**Tools:** `.\tools\Export-BranchRules.ps1`, `.\tools\Export-Rules.ps1`, `.\tools\Review-RuleExport.ps1`
**KB:** KB-01, KB-11, KB-12, KB-29
**Workflows:** `/export-and-review`, `/export-branch-rules`, `/rule-export`

# Export all rules in a Pega branch
Owner: the same agent working the story (any Pega role may also run it). Branch rulesets are named `<Base>_Branch_<BranchID>` (KB 01 / 11).

## When to use
User says any of: "export branch PP_B2950259", "export all rules in branch B2950259_Fix", "before/after for branch X", "dump branch B-2950259".

## One command
```
.\tools\Export-BranchRules.ps1 -Branch <id> -Env <L?> -DbEnv <L?> [-Item <ID> | -NoItem] [-AfterOnly] [-ListOnly] [-Review] [-MaxRules 500]
```
- `-Branch` = the branch id only (or a full `..._Branch_<id>` ruleset name - the suffix is taken). Examples: `PP_B2950259`, `B2950259_Fix`, `B-2950259`.
- `-Env` = Pega env for ExportRuleXMLBatch (L1..L6). `-DbEnv` = read-only DB for the rule list (defaults to `-Env`). Ask once when the user did not name an env.
- Default = **BEFORE + AFTER**. BEFORE = same rule key in the base ruleset (`_Branch_*` stripped), highest version. No base copy = **NEW**. `-AfterOnly` skips BEFORE.
- `-ListOnly` = DB list + `rules-after.txt` / `rules-before.txt` + `index.md` only (no browser). Use to confirm the branch before exporting.
- `-Review` = also run `Review-RuleExport.ps1 -Path <after> -CompareTo <before>` when both exports exist.
- Large branches: `-MaxRules` (default 500) + batched `-BatchSize` (40) so the export URL stays short.

## Result folder
`work\<ID>\exports\branch-<id>-<stamp>\` (or `work\_shared\exports\...` with `-NoItem`):
- `index.md` - table: rule, type, status (`NEW` / `CHANGED` / `UNCHANGED` / `AFTER-ONLY` / `MISSING-*`), diff bytes, folder
- `rules\<Class__Name__Type>\after.xml` and `before.xml` (or `NEW.txt` / `MISSING-*.txt`)
- `rules-after.txt` / `rules-before.txt` - Export-Rules rule-list lines
- Raw `Export-Rules` batch folders kept alongside
- **Pointer:** `work\<ID|_shared>\exports\_last_branch_export.txt` holds the newest folder. Read that first; never search the disk. Raw batch zips use the same Downloads / `tmp\downloads` / `.playwright-mcp` / `%TEMP%\playwright*` finder as `Export-Rules` (GUID / extension-less PK names OK).

## Branch on the script lines
- `BRANCH: OK ...` - done; open `index.md`.
- `BRANCH: NOT-FOUND` - wrong id / env; check Dev Studio App Explorer > Branches, or `-ListOnly` after fixing `-DbEnv`.
- `BRANCH: EMPTY` - ruleset exists but no Rule-* rows visible in `ruleLookupView`.
- `BRANCH: NEEDS-ENV` - ask L1..L6 once, re-run.
- `BRANCH: URL` / `EXPORT: URL` - `browser_navigate` the printed URL in Playwright (sign in with `config.json` `pegaLogin` via Get-ConfigValue if a login page appears, then navigate the export URL again). Then re-run the printed `Export-BranchRules.ps1 ... -WaitOnly` command (do not call `Export-Rules -WaitOnly` yourself; the branch script waits and continues the next batch, which may print another URL). Do not launch the Windows default browser (no `-OpenDefaultBrowser` unless the user asked for it).
- `EXPORT: NEEDS-SIGNIN` / `EXPORT: TIMEOUT` / `EXPORT: NEEDS-APP` / `BRANCH: DB-FAIL` - same handling as the **rule-export** skill (TIMEOUT is not a missing sign-in; NEEDS-APP means the user gets an updated `config.json` from Marshal Packard with `pegaApp` set).

## Reuses
- `.\tools\Db-Query.ps1` (list branch rules / base versions on `config.ruleLookupView`, default `pr4_rule_vw`). 1.1.46: batched -
  one query for the branch spellings, one for all branch rulesets (every branch copy), and one per 200 rules for the BEFORE base
  rules (latest base version of each rule only). Never one query per rule.
- `.\tools\Export-Rules.ps1` (ExportRuleXMLBatch zip per batch)
- `.\tools\Review-RuleExport.ps1 -CompareTo` (optional overall diff when `-Review`)

## Do not
- Invent table names or query Prod.
- Browse Dev Studio to harvest the list when the DB path works (fastest-source: DB before browser).
- Skip BEFORE unless the user asked for after-only or passed `-AfterOnly`.
