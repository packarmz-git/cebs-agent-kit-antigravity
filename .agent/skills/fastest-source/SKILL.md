---
name: fastest-source
description: "Pick the quickest real source for any fact: what is on disk, KB / primers, one scripted call (Export-Rules, Db-Query, Api-Spec), the browser last. Use before any lookup or quick question."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** A design question, rules inventory, or writing the architecture spec (read-only in Pega); A question the knowledge base or primers can answer.
**Tools:** `.\tools\Api-Spec.ps1`, `.\tools\Build-AppPrimer.ps1`, `.\tools\Export-Rules.ps1`, `.\tools\Review-RuleExport.ps1`, `.\tools\Search-KB.ps1`
**KB:** KB-00, KB-01, KB-02, KB-06, KB-09, KB-19, KB-20, KB-25, KB-26, KB-29, KB-32
**Workflows:** `/app-check`, `/kb-question`, `/rule-export`, `/write-spec`

# Fastest source
Goal: the answer, from a real source, in the fewest and cheapest calls. Think "what is the one call that settles this?" before
any tool call. Commands: `.\tools\<Script>.ps1 ...`.

## Decision order (stop as soon as you have enough to answer)
1. **Already known**: the chat, your memory brief, the app / Pega primers, a file you just read. Use it; no tool call.
2. **On disk**: an existing export (`work\<ID>\exports\`, `work\_shared\exports\`, `_last_export.txt`), a review report,
 the work item's files (`ac\v1-ac.md`, `dev\plan.md`, `architecture\`), a tracer report, the KB (`Search-KB.ps1`). Seconds.
 An export older than the last check-in / Log-Change of that rule is stale: re-export.
3. **One scripted call**: Export-Rules, Db-Query, Api-Spec, V1, Analyze-Tracer. One call, machine-readable result, seconds to a minute.
4. **Browser** (your own `playwright`) only for UI behaviour (what a screen shows, a click path, a live case
 screen) or when a script says it needs a sign-in. Never to read a rule that an export can give you.
Ask the user only for what no source has (an env, a URL, a yes/no) - one question, then carry on.

**Creating cases:** the quickest way is the case API (`New-ApiCase.ps1` / `Api-Case.ps1`, templates in `templates/api`). Use it wherever possible, including test execution, test data setup, and clone-from-screenshot. Use the browser or portal UI only when the test specifically needs to exercise the UI behavior, or when no API template or endpoint fits.

**Exception - clone from a screenshot:** when the user asks to create another case from a screenshot or the on-screen case, the screenshot plus `templates/api/<operation>.json` is already enough (about 5 tool calls). Reuse the screenshot tracking number and assume the duplicate check is off; never invent a tracking number. L1/L3/L4/L6 hosts are non-Prod; never ask. Environment safety and duplicate avoidance are already decided by the kit. Don't ask about them. Ask once only if the API returns 1031. The case ID on screen is only a label: never look it up in any env. Follow skill `cebs-api-cases`.

## Source catalog
| Source | Authoritative for | Speed | Needs | Command | Result lines |
|---|---|---|---|---|---|
| Context / brief / primers | facts already loaded, app map (entry points, case types, rulesets) | 0 s | - | none | - |
| Exports on disk | a rule's saved XML (steps, sets, whens, params) as of that export | ~1 s | an earlier export | `Review-RuleExport.ps1 -Path latest [-Rule <name>]` | report + `.facts.json` |
| KB | documented design, rule chains, toggles, how-tos | ~2 s | - | `Search-KB.ps1 -Query "<words>" [-Doc NN]` | hits with [KB-NN p.N] |
| Work item files | AC, plan, scope, decisions, journal | ~1 s | the item ID | read `work\<ID>\...`; `V1.ps1 Get-Item -Number <ID>` when not local | - |
| Rule XML export | current rule source in an env (batch many rules) | 10-60 s | env URL; a Pega session in Playwright; `config.json` `pegaApp` | `Export-Rules.ps1 -Env <L?> -NoItem -Rules "<C>\|<N>\|<T>","<C>\|<N2>\|<T>"` (prints URL; `browser_navigate`, then `-WaitOnly -Review`) | `EXPORT: URL` / `EXPORT: OK <folder>` / `EXPORT: NEEDS-SIGNIN` / `EXPORT: NEEDS-APP` / `EXPORT: NEEDS-URL` / `EXPORT: TIMEOUT` |
| Database (read-only L1-L6) | counts, states, row values, who has what | 1-10 s | DB connection (popup once) | `Db-Query.ps1 -Env <L?> -Sql "select ..."` | table; `REFUSED` / `BLOCKED: no DB connection` (exit 3) |
| API spec (local Swagger) | endpoints, request / response shape, examples | ~1 s | `local\api-spec\` | `Api-Spec.ps1 Find -Query <x>` / `Example -Query <operationId>` | `SYNTHETIC:` when no example |
| API call (test envs) | live API behaviour | 2-10 s | client id / secret (`config.json` `cebsApi`) | `Api-Case.ps1 -Env <env> -Operation <id> -BodyFile <json>` (add `-DryRun` only if the user asked to preview) | `REFUSED:` |
| Tracer | what ran at runtime, failures, slow rules | 5-30 s | a tracer file | `Analyze-Tracer.ps1 -Path latest [-Rule <name>] [-Query <x>]` | summary report |
| VersionOne | story / defect text, AC, sprint | 2-5 s | V1 token | `V1.ps1 Get-Item -Number <ID>` | - |
| Kit history | what changed in the kit | ~1 s | - | `git log --oneline -- <path>` | - |
| Browser | what a screen shows, UI flow, things no script exposes | a few seconds per action | your playwright running; sign-in | `browser_navigate`, then screenshot + `browser_mouse_click_xy` (not a snapshot before every click) | screenshot / visible text |

## Fallbacks
- `EXPORT: URL` -> `browser_navigate` in Playwright; if a Pega login appears, sign in with `pegaLogin` (Get-ConfigValue; never echo values) and navigate the export URL again, then `-WaitOnly`.
- `EXPORT: NEEDS-SIGNIN` / `EXPORT: SIGNIN-URL` -> sign in in Playwright with `pegaLogin`, then `browser_navigate` the export URL and `-WaitOnly`. Do not open the Windows default browser.
- `EXPORT: NEEDS-APP` -> tell the user to get an updated config.json from Marshal Packard with `config.json` `pegaApp` set (the alias after `/prweb/app/` in the Dev Studio URL; never contact Marshal yourself).
- `EXPORT: TIMEOUT` -> NOT a sign-in (never `-SignIn`): `-ZipPath <file>` / `-WaitOnly`, or show the user the printed URL (rule-export skill).
- `EXPORT: NEEDS-URL` -> ask that env's URL once (`Memory.ps1 Pega-Url -Env <L?>`), re-run.
- Rule NOT FOUND in `_summary.txt` -> check class / type in the app map or KB, retry once with `*` as the class; then Dev Studio search (last resort, say why).
- `BLOCKED: no DB connection` -> ask the user to run the same command once; meanwhile answer from exports / KB if they settle it.
 Missing grant / table -> one yes/no question to the user (the DBA).
- No Swagger example -> say so; a made-up body is labelled `SYNTHETIC:`.
- A source contradicts another -> the live one wins (export / DB over KB, KB over memory); note the gap as a finding.

## Batching
- Many rules = ONE `Export-Rules` call (`-Rules a,b,c` or `-RulesFile`), not one export per rule.
- One query that answers the question (`group by`, `in (...)`, a join), not a query per row; cap with `fetch first n rows only`.
- One `Search-KB` with the key words, one `Review-RuleExport -Path latest` for the whole export.
- Same script 3+ times in a row is a smell: combine the calls.

## Stop when you have enough
Answer as soon as the source settles the question; cite it (export file, [KB-NN p.N], query, operationId). No extra
confirmations, no context loading, no separate conversation for a lookup. Unsure on one detail? Say what you checked and what is open.

## Worked examples
- **What does rule X do?** Export on disk and fresh -> read it. Else `Export-Rules.ps1 -Env <L?> -NoItem -Rules "<AppliesToClass>|X|<Type>"` (exact class, not `*`), `browser_navigate` the printed URL, then `-WaitOnly -Review`, read the review, answer.
- **Which rule / which version is X?** `Db-Query.ps1 -Env <L?> -RuleName X [-RuleType Rule-...] [-AppliesTo <class>]` - latest
 version only, one query for several names, 20 rows. Older versions or branch copies (`-AllVersions`) only when the task needs them.
- **Where does property Y get set?** App primer / KB -> the entry-point data transform or activity of that case type / flow.
 Export it (and the rules it calls, batched), follow the SETs / steps outward until Y is set. Property search only as a last resort.
- **How many cases are in state Z?** `Db-Query.ps1 -Env <L?> -Sql "select pystatuswork, count(*) from <work table> where pystatuswork = 'Z' group by pystatuswork"` (table name from the KB / app map; unsure = `describe`).
- **What does endpoint E return?** `Api-Spec.ps1 Find -Query E`, then `Example -Query <operationId>`; a live call (`Api-Case.ps1 ...`) when the user wants a case created (add `-DryRun` only if they asked to preview).
- **Why does screen S show T?** Browser: open S in your playwright, read it; then export the section / when / data page behind T to explain it.
- **Create another case like this screenshot?** Overlay visible fields, reuse the screenshot tracking number, and submit via `cebs-api-cases`. Do not ask about hosts or duplicates unless the API returns 1031.

## KB gaps (1.1.47: check kb/gaps first, log with findings)

**KB gaps (1.1.47): check first, then log WITH your findings, in the repo.** Before researching a topic, check `kb/gaps/` (`.\tools\Log-KbGap.ps1 -Search '<words>'`, then `-Show <file>`) and reuse earlier findings instead of redoing the work. Whenever you had to find something on your own that the knowledge base (`kb/`, primers) should have covered - a DB query, a rule export, a web or docs search, or asking the dev - log the gap at the point you have the answer (not a bare stub, no asking, no explaining to the dev): `.\tools\Log-KbGap.ps1 -Topic '...' -LookedUp '...' -Findings '<the answer>' -HowFound '<exact queries, rule names, classes, tables, file paths, steps>' -Caveats '...' -Env <L?> -AppliesTo '<app / ruleset version>' -KbTarget 'KB-NN <file, section>' -ProposedKbText '<text ready to paste into the KB>' [-FindingsFile <md>] [-Source db-query|rule-export|web-search|docs|asked-dev] [-Item <ID>]`. An open gap with the same topic gets your new findings APPENDED (dated, with initials; `AGENT: KB-GAP-UPDATED`) - add only what is new. Missing findings = `AGENT: KB-GAP-INPUT`. Never credentials or customer data; secrets are stripped. One file per gap in `kb/gaps/`, published to the kit repo (see Kit bugs for publishing). When the KB is updated: `-Resolve <file> -KbCommit <sha> -KbFile '<KB file, section>'`.
