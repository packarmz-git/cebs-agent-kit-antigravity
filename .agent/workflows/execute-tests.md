---
description: "Execute test cases after review approval"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Execute the test cases for <ID> (stage qaexec). Ask for the QA sign-off only if config.pipelineQaSignoff is true and it is not recorded yet. The quickest way to create cases is the case API (skill `cebs-api-cases`, `New-ApiCase.ps1` / `Api-Case.ps1`, `templates/api`); use it wherever possible during the run. Use the portal UI only when the test specifically needs to exercise the UI behavior, or when no API template or endpoint fits. After each case run the Dynatrace check (skill dynatrace-test-check): open Dynatrace in the kit Playwright browser, hand off sign-in, go to Logs, apply segment `pcf-eai: 3534799`, set the time range, run the DQL, and summarize with a screenshot. Do not call the Dynatrace API. If you need Octane (look up a defect, add a comment, or update an item), follow skill `octane-browser` (login handoff, then the UI). Do not run `Octane.ps1`. If you need to create a case and the user gave a screenshot or an on-screen example, follow skill `cebs-api-cases` (clone from a screenshot): reuse the screenshot tracking number and submit without asking about hosts or duplicates; ask once only if the API returns 1031.
