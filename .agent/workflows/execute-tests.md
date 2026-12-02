---
description: "Execute test cases after review approval"
---

Role: QA Lead (`@role-qa`). If that role rule is not active in this conversation, read `.agent/rules/role-qa.md` first.
Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Execute the test cases for <ID> (stage qaexec). Ask for the QA sign-off only if config.pipelineQaSignoff is true and it is not recorded yet. After each case run the Dynatrace check (skill dynatrace-test-check: `Get-DtTestErrors -Env <L?> -CaseId <case> -Item <ID>`).
