---
name: qa-testing
description: "write test cases from AC (CSV), execute them after review, results.md with evidence, defects for failures, accepted exceptions, L6 attestation and release row. Use for any test design or test run."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Write test cases from acceptance criteria, or execute them with evidence.
**Tools:** `.\tools\Dynatrace.ps1`, `.\tools\Memory.ps1`, `.\tools\Pipeline.ps1`, `.\tools\V1.ps1`
**KB:** KB-03, KB-13, KB-14, KB-15, KB-16, KB-23, KB-24
**Workflows:** `/execute-tests`, `/generate-test-cases`

**Practice:** Every executed case needs a result and an evidence file. After a run, use the dynatrace-test-check skill when Dynatrace is available.

# Test design and execution
Owner: QA Lead. Any role asked to write or run a test may use it.

## Stage `testcases` (runs in parallel with the Architect)
Entry: intake done. Use templates/TestCases_Template.csv and templates/AC-to-TestCases.prompt.txt.
Write `<item>/test-cases/<ID>_testcases.csv`: columns TC_ID, AC_ID, Title, Preconditions, Steps, Expected, Data, Priority, Result (Result = "not run"). Positive, negative and toggle-OFF regression cases. Note in the Data column what each case needs; the Test Data agent writes the test data spec after code review and deploy (stage testdata). As soon as the test case document is written, and again whenever it is revised, attach or replace it on the VersionOne story: `.\tools\V1.ps1 Attach-StoryDocs -Number <ID> -Kind test-cases`. Report the attachment names and confirm they are on the story. If the upload fails, report it and continue; do not block.
### Done when (testcases)
- [ ] every AC id (AC1..n) appears in at least one test case; each case has steps + expected result; the CSV is attached to the VersionOne story (`Attach-StoryDocs -Kind test-cases`) or the failure is reported
- [ ] a toggle-OFF case proves the old behaviour still works
- [ ] `.\tools\Pipeline.ps1 Check -Id <ID> -Stage testcases` -> GATE PASS


## Stage `qaexec` (after CodeReview APPROVED)
Entry: review and testdata done; `signoff` done or skipped (ask the user once and run `.\tools\Pipeline.ps1 Signoff -Id <ID> -Note "<user's words>"`).
Execute in the dev/test portal with the **pega-portal-browser** skill on the single `playwright` Edge window when the test needs the UI. Test data comes from `test-data/test-data-spec.md` (Test Data stage, after deploy). The quickest way to create cases is the case API (skill **cebs-api-cases**, `New-ApiCase.ps1` / `Api-Case.ps1`, `templates/api`); use it wherever possible, including during test execution. Use the portal UI (for example the EBS Manager Portal NewCase harness) only when the test specifically needs to exercise the UI behavior, or when no API template or endpoint fits. Never Prod. If the user gives a screenshot or an on-screen case and asks to create another, follow **cebs-api-cases** (clone from a screenshot): overlay visible fields including the tracking number and submit; reuse that tracking number and do not ask about hosts or duplicates unless the API returns 1031. Screenshots -> `<item>/screenshots/`. Tracer when something fails: **tracer-analysis** skill (`.\tools\Analyze-Tracer.ps1 -Path latest -Item <ID>`). After each test run check Dynatrace (read-only, no approval): **dynatrace-test-check** skill. Open Dynatrace in the kit Playwright browser, hand off sign-in (stop on the sign-in page and wait until the user says they are done; never type credentials), go to Logs, apply segment `pcf-eai: 3534799`, set the time range, run the DQL from the skill, and summarize with a screenshot (cite `<item>/dynatrace/dt-*.md` as evidence). Do not call `Get-DtTestErrors` or `Dynatrace.ps1 Check` first (API rejected). If you need Octane (look up a defect, add a comment, or update an item), follow skill **octane-browser**: same login handoff, then do the work in the UI. Do not run `Octane.ps1`.
Record `<item>/test-cases/results.md` - one row per TC_ID in the CSV:
`| TC | Result | Evidence | Defect |` - Result Pass/Fail/Blocked; Evidence = a file under <item>/ (screenshot, tracer report) that exists; every Fail has a defect ID (e.g. D-12). The gate checks all of this.
The testcases gate copies your test case file into `<item>/PPM/TestCases/` (the PPM evidence for Merged). After the L6 run a person uploads the attestation into `<item>/PPM/L6-Attestation/`; ask the user who tested in L6 (PO / QA tester / peer review) and record it: `.\tools\Pipeline.ps1 Set -Id <ID> -TestedBy "<name>"`. The release row is then written automatically (or `.\tools\Pipeline.ps1 ReleaseRow -Id <ID>`); flag its one-line `RELEASE ROW ... missing` warning to the user.
### Done when (qaexec)
- [ ] every case has Pass/Fail/Blocked with evidence (screenshot or tracer report)
- [ ] every Fail has a defect handed to Defects
- [ ] `.\tools\Pipeline.ps1 Check -Id <ID> -Stage qaexec` -> GATE PASS; update AC states (`.\tools\Update-Dashboard.ps1 -Action SetAC`)


## Execution complete vs acceptance passed
- **Execution complete** = every case has a result (Pass/Fail/Blocked), existing evidence and, for Fail, a defect ID. The `qaexec` gate checks this.
- **Acceptance passed** = every case Pass, or each Fail/Blocked covered by an **accepted exception** the user gave: `.\tools\Pipeline.ps1 AcceptException -Id <ID> -Case <TC> -UserOk -Note "<the user's words>"` (never on your own).
- `Pipeline.ps1 Next` shows `ACCEPTANCE: passed | open (<TC ids>)`. Merged / Deployed refuse while acceptance is open. Report the two states separately; never call a run with open failures "passed".
