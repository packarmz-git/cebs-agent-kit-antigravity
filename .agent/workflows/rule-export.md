---
description: "Export Pega rules as XML (Export-Rules) and review them, for an item or ad hoc"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Export the rules the user names (or the item's `dev/rule-list.txt` for <ID>) following the `rule-export` skill: `Export-Rules.ps1` prints `EXPORT: URL` (do not open the Windows default browser); `browser_navigate` it in Playwright, sign in with `pegaLogin` via Get-ConfigValue if a login page appears, navigate the export URL again, then `Export-Rules.ps1 -WaitOnly` -> `EXPORT: OK <folder>`; then `Review-RuleExport.ps1 -Path latest`. Read `_last_export.txt` for the newest path; do not search the disk.
