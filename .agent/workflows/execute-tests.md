---
description: "Execute test cases after review approval"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Execute the test cases for <ID> (stage qaexec). Ask for the QA sign-off only if config.pipelineQaSignoff is true and it is not recorded yet. After each case run the Dynatrace check (skill dynatrace-test-check: `Get-DtTestErrors -Env <L?> -CaseId <case> -Item <ID>`). If you need to create a case and the user gave a screenshot or an on-screen example, follow skill `cebs-api-cases` (clone from a screenshot): overlay visible fields on the `templates/api` body and submit (about 5 tool calls); never look up the source case ID or read the spec first.
