# KB gaps

One file per gap: `<yyyy-MM-dd-HHmm>_<TEAM>_<initials>_<slug>.md`, written and published by `tools/Log-KbGap.ps1` (do not
hand-edit the front matter). Each gap holds the agent's findings, ready to drop into the KB: what it had to look up, the
answer, how it was found (exact queries, rule names, classes, tables, file paths, steps), caveats, the env and version it
applies to, and a proposed KB text block with the target KB file and section. Later findings on the same open topic are
appended as dated `## Update` sections. When the KB is updated, run
`.\tools\Log-KbGap.ps1 -Resolve <file> -KbCommit <sha> -KbFile '<KB file, section>'`. Summary: `.\tools\Show-KitFeedback.ps1`.
No credentials; secrets are stripped by the tool. Not indexed by Search-KB (only the numbered KB docs are).
