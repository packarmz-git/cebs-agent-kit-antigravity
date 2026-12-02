---
description: "Report a kit bug or request a feature (sanitized issue on the team repo, posted only after you say yes)"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Report this to the kit repo: <problem>. Follow the kit-feedback skill: draft (bug or feature), sanitize with `.\tools\New-KitIssue.ps1` (no `-Confirm` = draft only), show me the full sanitized draft and ask "Post this issue? (yes/no)". Post only after I answer yes (same command + `-Confirm`, or the GitHub MCP issue tool with the `-DraftOnly` JSON); otherwise keep it as a draft. Reply with the URL.
