---
description: "Export Pega rules as XML (Export-Rules) and review them, for an item or ad hoc"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Export the rules the user names (or the item's `dev/rule-list.txt` for <ID>) following the `rule-export` skill: `Export-Rules.ps1` prints `EXPORT: URL` (do not open the Windows default browser); `browser_navigate` it in Playwright, sign in with `pegaLogin` via Get-ConfigValue if a login page appears, navigate the export URL again, then `Export-Rules.ps1 -WaitOnly` -> `EXPORT: OK <folder>`; then `Review-RuleExport.ps1 -Path latest`. Read `_last_export.txt` for the newest path; do not search the disk.

Lookups (`-Resolve`, Db-Query) are latest version only and batched (one query for all names); older versions or branch copies only when the task needs them.

KB gap: before researching, check `.\tools\Log-KbGap.ps1 -Search '<words>'` and reuse earlier findings. Anything you then had to look up on your own that the KB should have covered -> `.\tools\Log-KbGap.ps1` at the point you have the answer, WITH the findings (-Findings, -HowFound, -Caveats, -Env, -AppliesTo, -KbTarget, -ProposedKbText; no asking, no explaining; an open gap on the same topic gets the new findings appended). A kit tool failed or misbehaved -> `.\tools\Report-KitBug.ps1`.
