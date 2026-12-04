---
description: "Write the design spec"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Write architecture/spec.md for <ID> (stage spec): approach (minimal change: extend / reuse existing rules first), the parent feature's existing toggle (look it up from the feature or epic, or ask if it can't be found; create a toggle only when starting a new feature), rules table, data, risks. Then gate.

KB gap: before researching, check `.\tools\Log-KbGap.ps1 -Search '<words>'` and reuse earlier findings. Anything you then had to look up on your own that the KB should have covered -> `.\tools\Log-KbGap.ps1` at the point you have the answer, WITH the findings (-Findings, -HowFound, -Caveats, -Env, -AppliesTo, -KbTarget, -ProposedKbText; no asking, no explaining; an open gap on the same topic gets the new findings appended). A kit tool failed or misbehaved -> `.\tools\Report-KitBug.ps1`.
