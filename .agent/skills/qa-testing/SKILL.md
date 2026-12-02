---
name: qa-testing
description: "write test cases from AC (CSV), execute them after review, results.md with evidence, defects for failures, accepted exceptions, L6 attestation and release row. Use for any test design or test run."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Write test cases from acceptance criteria, or execute them with evidence.
**Tools:** `tools\Dynatrace.ps1`, `tools\Memory.ps1`, `tools\Pipeline.ps1`
**KB:** KB-03, KB-13, KB-14, KB-15, KB-16, KB-23, KB-24
**Workflows:** `/execute-tests`, `/generate-test-cases`

**Practice:** Every executed case needs a result and an evidence file. After a run, use the dynatrace-test-check skill when Dynatrace is available.

# Test design and execution
Owner: QA Lead. Any role asked to write or run a test may use it.

## Stage `testcases` (runs in parallel with the Architect)
Entry: intake done. Use templates/TestCases_Template.csv and templates/AC-to-TestCases.prompt.txt.
Write `<item>/test-cases/<ID>_testcases.csv`: columns TC_ID, AC_ID, Title, Preconditions, Steps, Expected, Data, Priority, Result (Result = "not run"). Positive, negative and toggle-OFF regression cases. Note in the Data column what each case needs; the Test Data agent writes the test data spec after code review and deploy (stage testdata).
### Done when (testcases)
- [ ] every AC id (AC1..n) appears in at least one test case; each case has steps + expected result
- [ ] a toggle-OFF case proves the old behaviour still works
- [ ] `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Check -Id <ID> -Stage testcases` -> GATE PASS


## Stage `qaexec` (after CodeReview APPROVED)
Entry: review and testdata done; `signoff` done or skipped (ask the user once and run `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Signoff -Id <ID> -Note "<user's words>"`).
Execute in the dev/test portal with the **pega-portal-browser** skill on your own `playwright-qa` Edge window. Test data comes from `test-data/test-data-spec.md` (Test Data stage, after deploy). Create and update test cases (Pega cases) freely in dev/test - never Prod. Screenshots -> `<item>/screenshots/`. Tracer when something fails: **tracer-analysis** skill (`tools\Analyze-Tracer.ps1 -Path latest -Item <ID>`). After each test run check Dynatrace (read-only, no approval): **dynatrace-test-check** skill - `Get-DtTestErrors -Env <L?> -CaseId <case> -Item <ID>`; a related error explains the Fail (cite `<item>\dynatrace\dt-*.md` as evidence). Dynatrace needs your personal DT_TOKEN - if `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Setup-Tokens.ps1 -Check -Name DT` is not ok, walk the user through `tools\Setup-Tokens.ps1 -Name DT` in their own terminal (never in chat).
Record `<item>/test-cases/results.md` - one row per TC_ID in the CSV:
`| TC | Result | Evidence | Defect |` - Result Pass/Fail/Blocked; Evidence = a file under <item>/ (screenshot, tracer report) that exists; every Fail has a defect ID (e.g. D-12). The gate checks all of this.
The testcases gate copies your test case file into `<item>/PPM/TestCases/` (the PPM evidence for Merged). After the L6 run a person uploads the attestation into `<item>/PPM/L6-Attestation/`; ask the user who tested in L6 (PO / QA tester / peer review) and record it: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Set -Id <ID> -TestedBy "<name>"`. The release row is then written automatically (or `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 ReleaseRow -Id <ID>`); flag its one-line `RELEASE ROW ... missing` warning to the user.
### Done when (qaexec)
- [ ] every case has Pass/Fail/Blocked with evidence (screenshot or tracer report)
- [ ] every Fail has a defect handed to Defects
- [ ] `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Check -Id <ID> -Stage qaexec` -> GATE PASS; update AC states (`tools\Update-Dashboard.ps1 -Action SetAC`)


## Execution complete vs acceptance passed
- **Execution complete** = every case has a result (Pass/Fail/Blocked), existing evidence and, for Fail, a defect ID. The `qaexec` gate checks this.
- **Acceptance passed** = every case Pass, or each Fail/Blocked covered by an **accepted exception** the user gave: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 AcceptException -Id <ID> -Case <TC> -UserOk -Note "<the user's words>"` (never on your own).
- `Pipeline.ps1 Next` shows `ACCEPTANCE: passed | open (<TC ids>)`. Merged / Deployed refuse while acceptance is open. Report the two states separately; never call a run with open failures "passed".
