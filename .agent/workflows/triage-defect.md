---
description: "Triage a failure into a defect"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Triage <what>: reproduce, tracer, root cause, defect work item, tools\Pipeline.ps1 Reopen, then RESULT: NEXT(<dev>, ...) and, when coordinating, do the dev's part (read the role rule) or tell me which role to open. For Dynatrace, follow skill dynatrace-test-check (Playwright UI and login handoff; do not call the API). If you need Octane (look up defect info, add a comment, or update an item), follow skill octane-browser: open Octane in the kit Playwright browser, hand off sign-in, then do the work in the UI. Do not run Octane.ps1.

KB gap: before researching, check `.\tools\Log-KbGap.ps1 -Search '<words>'` and reuse earlier findings. Anything you then had to look up on your own that the KB should have covered -> `.\tools\Log-KbGap.ps1` at the point you have the answer, WITH the findings (-Findings, -HowFound, -Caveats, -Env, -AppliesTo, -KbTarget, -ProposedKbText; no asking, no explaining; an open gap on the same topic gets the new findings appended). A kit tool failed or misbehaved -> `.\tools\Report-KitBug.ps1`.
