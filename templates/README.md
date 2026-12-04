# templates - starting files

| File | Used by |
|---|---|
| `SCOPE.template.md` | New work item / dashboard scope |
| `TestCases_Template.csv` | QA test case CSV columns |
| `AC-to-TestCases.prompt.txt` | Prompt text for AC -> test cases |
| `test-cases/TestCases-template.csv` | **PLACEHOLDER** (official QA template coming - see `test-cases/README.md`): downloadable test case file for `PPM/TestCases/` (the testcases gate also copies the QA CSV there) |
| `ppm/L6-Attestation-template.md` | L6 test attestation for `PPM/L6-Attestation/` (after the L6 deploy) |
| `ppm/ManualSteps-template.md` | Manual steps doc for `ManualSteps/` |
| `release-table.html` | Header/style template for the per-release table (`.\tools\Pipeline.ps1 ReleaseRow`) |
| `rules-inventory.template.md` | Architect: `architecture/rules-inventory.md` (spec gate) |
| `daily-kit-update.automation.md` | Daily 07:00 Antigravity Automation prompt (marker `CEBS-KIT-DAILY-UPDATE`); `Setup-Workspace.ps1` copies it to `local/` and prints create steps if the automation is missing |
| `team-scope.template.md` | Starting file for `team/<CODE>/SCOPE.md` (self-contained announcements, regression defects, focus items, notes, and short neutral instructions). Public repo: IDs, short neutral titles, priority, owner, short neutral instructions, and optional links only. SharePoint paths are optional references. |
| `design-plan.template.md` | Pega Dev Lead: `dev/design-plan.md` with the gap checklist (plan gate) |
| `test-data-spec.template.md` | Test Data: `test-data/test-data-spec.md` (testdata gate) |
