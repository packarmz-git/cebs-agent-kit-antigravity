---
name: kb-search
description: "Search the CEBS knowledge base (kb/, numbered docs 00-33) scoped to the agent's primary docs first, with page citations."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** A question the knowledge base or primers can answer.
**Tools:** `.\tools\Build-AppPrimer.ps1`, `.\tools\Search-KB.ps1`, `.\tools\Log-KbGap.ps1`
**KB:** KB-00, KB-32
**Workflows:** `/app-check`, `/kb-question`

# KB search
- Search the knowledge base: `.\tools\Search-KB.ps1 -Query "auto assign"` (index: kb/_INDEX.md>.md).
- Not found -> widen: same command without `-Agent`. Exact phrase `-Phrase`, regex `-Regex`, one doc `-Doc 09`.
- Cite as [KB-NN p.N] plus the doc name (Search-KB prints both). If the KB does not say, say so - do not invent Pega behaviour.
- **KB gaps (1.1.47): check first, then log WITH your findings, in the repo.** Before researching a topic, check `kb/gaps/` (`.\tools\Log-KbGap.ps1 -Search '<words>'`, then `-Show <file>`) and reuse earlier findings instead of redoing the work. Whenever you had to find something on your own that the knowledge base (`kb/`, primers) should have covered - a DB query, a rule export, a web or docs search, or asking the dev - log the gap at the point you have the answer (not a bare stub, no asking, no explaining to the dev): `.\tools\Log-KbGap.ps1 -Topic '...' -LookedUp '...' -Findings '<the answer>' -HowFound '<exact queries, rule names, classes, tables, file paths, steps>' -Caveats '...' -Env <L?> -AppliesTo '<app / ruleset version>' -KbTarget 'KB-NN <file, section>' -ProposedKbText '<text ready to paste into the KB>' [-FindingsFile <md>] [-Source db-query|rule-export|web-search|docs|asked-dev] [-Item <ID>]`. An open gap with the same topic gets your new findings APPENDED (dated, with initials; `AGENT: KB-GAP-UPDATED`) - add only what is new. Missing findings = `AGENT: KB-GAP-INPUT`. Never credentials or customer data; secrets are stripped. One file per gap in `kb/gaps/`, published to the kit repo (see Kit bugs for publishing). When the KB is updated: `-Resolve <file> -KbCommit <sha> -KbFile '<KB file, section>'`.
- Import / refresh (user's PC): `.\tools\Import-KnowledgeBase.ps1 -Source <folder>` (PDFs: .NET PDF text -> optional Node -> Word only with `-UseWordForPdf`, 120 s per-document timeout; .docx: Word).
