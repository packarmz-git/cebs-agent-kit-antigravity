# feedback

Kit issues that could not be posted yet (gh missing or signed out).

- `outbox/` - queued issues (sanitized, gitignored). Post them: `.\tools\New-KitIssue.ps1 -Flush`
- `sent/` - posted from the outbox (gitignored).

Legacy (1.1.47): agents no longer file GitHub issues. Kit bugs and feature requests are files in `kit-bugs/`
(`/report-issue`, `tools/Report-KitBug.ps1`); KB gaps with findings are files in `kb/gaps/` (`tools/Log-KbGap.ps1`).
