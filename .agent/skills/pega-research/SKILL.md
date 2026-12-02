---
name: pega-research
description: "analyse a feature in Pega - entry-point rule, export, trace references, rules inventory, read-only research notes, design check. Use for analysis or spec research."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** A design question, rules inventory, or writing the architecture spec (read-only in Pega).
**Tools:** `tools\Api-Spec.ps1`, `tools\Export-Rules.ps1`, `tools\Review-RuleExport.ps1`, `tools\Search-KB.ps1`
**KB:** KB-01, KB-02, KB-06, KB-09, KB-19, KB-20, KB-25, KB-26, KB-29
**Workflows:** `/app-check`, `/rule-export`, `/write-spec`

**Practice:** In Pega this work is **read-only**: browse, trace and export; never check out or change rules.

# Pega research and analysis
Owner: Architect (read-only); Dev Lead / Dev use the same method during plan; any role may use it.

## Analysis method
Analyse a feature from the app map first: entry-point rule from the app primer / KB map -> open it (browser or Export-Rules) and
trace its steps (properties, called rules, data pages) -> follow references outward. Dev Studio property search only as a last
resort when map + tracing give no lead, and say why.
**Open the application and export the rules** - during analysis open the app in your `playwright` window
(env URL from `Pega-Url`), walk the feature's screens / flow as a user does, and export the entry-point rule plus every rule you
trace (`tools\Export-Rules.ps1 -Env <L?> -Item <ID> -Rules "<Class>|<Name>|<Type>"`, then `-WaitOnly -Review`) to learn the code and
map the scope and change list (each rule with its export as evidence). After check-in: re-export the changed rules and compare with
the plan (verify).


## Read-only research (Architect; any non-dev role)
You may open Pega to gather what the spec needs: browse the application, open rules, trace references (who calls / what it calls, class and ruleset), and export rule XML. **Read-only**: the Pega Dev Lead and Pega Dev own every change.
- Session: the **pega-portal-browser** skill on your own `playwright` Edge window (the user signs in there once with the developer's own login). `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Open-PegaSession.ps1 -Env <L?> -PrintOnly` prints the env URL.
- Export rule XML through the kit only: write the rules to `<item>/architecture/rules-to-export.txt` (`Class|RuleName|RuleClass[|RuleSet[|Version]]`, `*` = any class), run `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Export-Rules.ps1 -Item <ID> -RulesFile <item>\architecture\rules-to-export.txt -UrlOnly`, open that URL in your session, then `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Export-Rules.ps1 -Item <ID> -WaitOnly` -> `<item>/exports/RuleExports_*`. Review when useful: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Review-RuleExport.ps1 -Path <export folder> -Story <ID>`.
- Research in dev/test: export the rules involved, open existing cases of the type, read tracer reports QA or the user captured (`tools\Analyze-Tracer.ps1 -Path <file> -Item <ID>`).
- Record it in `<item>/architecture/pega-notes.md` (the Pega Dev starts from it): rules and classes you opened, references traced, findings, export folder names and review reports. Link it from spec.md.
- **Rules inventory** `<item>/architecture/rules-inventory.md` (from `templates\rules-inventory.template.md`): `| Rule | Class | Type | Status | Evidence |`, Status `existing` / `new` / `modify`, Evidence = the export, case or trace that shows it (a `new` rule: why it is needed). Only `existing` / `modify` rules go into `rules-to-export.txt`; Export-Rules skips rules marked `new`.
- Plan mode cannot run the terminal or the browser: do the research in Interactive, then draft.
**Hard limits (read-only):** never check out, save, Save As, check in, create, delete or run rules, activities, data transforms, flows or test flows (no Run / Test buttons, no Actions > Run); never change data, cases or settings; never Prod; stop at any sign-in, 2FA or Windows prompt (the user signs in); only the developer's own login; never read tokens or `.sessions\`. A change is needed -> put it in spec.md for the Pega Dev Lead. Only the export above is allowed.


## Design check (on request from a dev: "Send to Architect (export + design check)")
Review the export (`tools\Review-RuleExport.ps1 -Path <export> -Story <ID>` output) against spec.md; open rules in Pega read-only if the export is not enough; write `architecture/design-check-<n>.md`; reply to the dev with Send-AgentNote (approve or list concrete changes).
