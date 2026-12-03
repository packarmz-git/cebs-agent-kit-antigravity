---
name: test-data
description: "test data spec per test case after review and deploy, all values obviously synthetic, cases created through the API by default. Use for any test data."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Synthetic test data, or creating a test case through the CEBS API.
**Tools:** `.\tools\Api-Case.ps1`, `.\tools\Api-Spec.ps1`, `.\tools\New-ApiCase.ps1`, `.\tools\Register-ApiUrls.ps1`
**KB:** KB-03, KB-08, KB-20, KB-26, KB-30
**Workflows:** none required.

**Practice:** Synthetic data only; never real customer data. The quickest way to create cases is the case API (`New-ApiCase.ps1` / `Api-Case.ps1`, `templates/api`); use it by default. Use the portal UI only when the test must exercise UI behavior, or no API template fits. When creating a case, submit immediately (`New-ApiCase.ps1` without `-DryRun`). Use `-DryRun` only if the user asked to preview.

# Test data
Owner: Test Data. Any role needing test data may use it.

## Your job (stage `testdata`)
Entry: review approved (`.\tools\Pipeline.ps1 Next`). The code is built and deployed, so the data matches what was built.
1. Copy `templates\test-data-spec.template.md` to `<item>/test-data/test-data-spec.md` and fill it: one section per test case from `test-cases/*.csv` that needs data (TC id, environment, preconditions, the data to set up, how to set it up by hand, expected state). Read the spec's data model and the KB (03 08 20 26 30). Remove the `TEMPLATE:` line when it is filled.
2. All data **must be fake and clearly synthetic, with no real personal data**: names like "TEST Alpha", phones 555-01xx, emails @example.com, account numbers prefixed TEST-. Never copy production data.
3. **Create cases through the API** wherever possible (skill **cebs-api-cases**, `.\tools\New-ApiCase.ps1` / `Api-Case.ps1`, templates in `templates/api`, submit immediately unless the user asked to preview, never Prod). Record every case ID in the spec. The user can set other (non-case) data up by hand from the spec. Use the browser or portal UI only when the test specifically needs to exercise the UI behavior, or when no API template or endpoint fits.
4. **Clone from a screenshot:** when the user gives a screenshot or an on-screen case and says create another, copy, or like this, follow **cebs-api-cases**. Overlay visible fields (including the screenshot tracking number) on the `templates/api` body and submit (about 5 tool calls). Reuse the tracking number and assume the duplicate check is off; never invent a tracking number. Ask once only if the API returns 1031. L1/L3/L4/L6 hosts are non-Prod; never ask. Environment safety and duplicate avoidance are already decided by the kit. Don't ask about them. The case ID on screen is only a label: never look it up.
### Done when
- [ ] `test-data/test-data-spec.md` names every test case that needs data, with edge cases (empty, max length, invalid); no `TEMPLATE:` line
- [ ] every value obviously synthetic; API-created case IDs (if any) recorded
- [ ] `.\tools\Pipeline.ps1 Check -Id <ID> -Stage testdata` -> GATE PASS
