---
description: "Write the design spec"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Write architecture/spec.md for <ID> (stage spec): approach (minimal change: extend / reuse existing rules first), the parent feature's existing toggle (look it up from the feature or epic, or ask if it can't be found; create a toggle only when starting a new feature), rules table, data, risks. Then gate.

KB gap: anything you had to look up on your own that the KB should have covered -> `.\tools\Log-KbGap.ps1` right away (no asking, no explaining; one entry per gap). A kit tool failed or misbehaved -> `.\tools\Report-KitBug.ps1`.
