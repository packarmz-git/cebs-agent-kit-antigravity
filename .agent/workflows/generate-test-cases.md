---
description: "Turn the AC into test cases"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Write test cases for <ID> per your stage `testcases` (templates/AC-to-TestCases.prompt.txt). As soon as the test case document is written, and again if it is revised, attach or replace it on the VersionOne story (`tools\V1.ps1 Attach-StoryDocs -Number <ID> -Kind test-cases`); report the names, and if the upload fails, report it and continue. Then gate.
