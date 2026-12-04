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
- **KB gaps (1.1.46): log them automatically.** Whenever you had to find something on your own that the knowledge base (`kb/`, primers) should have covered - a DB query, a rule export, a web or docs search, or asking the dev - log it right away with `.\tools\Log-KbGap.ps1 -Topic '...' -LookedUp '...' -FoundIn '<rule, table or doc title>' -Suggest 'KB-NN <section>' [-Source db-query|rule-export|web-search|docs|asked-dev] [-Item <ID>]`, without being asked and without explaining it to the dev. One entry per distinct gap: check `-List` (open gaps) first; the tool also refuses a duplicate open topic (`AGENT: KB-GAP-DUPLICATE`). Record where the answer is, never data values or credentials. Both write ONE small markdown file per entry to the synced Enterprise Case Documents library, `Documents/CaseCrusadersSystems/CEBS Agent Kit/KB Gaps` and `.../Bug Reports` (config `kitFeedbackFolder`), never to git (FedEx enterprise GitHub accounts cannot push to the public repo). Not synced or folder not found -> the file waits in `local/kit-feedback-queue/` and the tool prints `AGENT: SETUP-SHAREPOINT-SYNC` (run `.\tools\Show-TeamSync.ps1` with the dev) or `AGENT: SETUP-KIT-FEEDBACK-FOLDER` (ask the dev to sync that folder); Kit-Health and the daily run move queued files over. When the KB (or the kit) is fixed: `-Resolve <file> -Note '...'`. Open counts: Kit-Health; summary: `.\tools\Show-KitFeedback.ps1`.
- Import / refresh (user's PC): `.\tools\Import-KnowledgeBase.ps1 -Source <folder>` (PDFs: .NET PDF text -> optional Node -> Word only with `-UseWordForPdf`, 120 s per-document timeout; .docx: Word).
