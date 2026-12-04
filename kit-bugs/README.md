# Kit bug reports

One file per bug: `<yyyy-MM-dd-HHmm>_<TEAM>_<initials>_<slug>.md`, written and published by `tools/Report-KitBug.ps1`
(automatic when a kit tool or workflow fails or misbehaves, or when the dev asks). Front matter: type, status (open /
resolved), date, team, initials, kitVersion, tool, title. Body: the tool or workflow, what happened, the expected result,
the error text and the steps. Secrets are stripped by the tool. When fixed:
`.\tools\Report-KitBug.ps1 -Resolve <file> -FixCommit <sha> -Note '...'`. Summary: `.\tools\Show-KitFeedback.ps1`.
