---
description: "Export Pega rules as XML (Export-Rules) and review them, for an item or ad hoc"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Export the rules the user names (or the item's `dev/rule-list.txt` for <ID>) following the `rule-export` skill: `Export-Rules.ps1` -> `EXPORT: OK <folder>` (open the printed URL with `browser_navigate` in the Playwright browser when asked), then `Review-RuleExport.ps1 -Path latest`. Read `_last_export.txt` for the newest path; do not search the disk.
