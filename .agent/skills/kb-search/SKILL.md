---
name: kb-search
description: "Search the CEBS knowledge base (kb/, numbered docs 00-33) scoped to the agent's primary docs first, with page citations."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** A question the knowledge base or primers can answer.
**Tools:** `tools\Build-AppPrimer.ps1`, `tools\Search-KB.ps1`
**KB:** KB-00, KB-32
**Workflows:** `/app-check`, `/kb-question`

# KB search
- Search the knowledge base: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Search-KB.ps1 -Query "auto assign"` (index: kb/_INDEX.md>.md).
- Not found -> widen: same command without `-Agent`. Exact phrase `-Phrase`, regex `-Regex`, one doc `-Doc 09`.
- Cite as [KB-NN p.N] plus the doc name (Search-KB prints both). If the KB does not say, say so - do not invent Pega behaviour.
- Import / refresh (user's PC): `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Import-KnowledgeBase.ps1 -Source <folder>` (PDFs: .NET PDF text -> optional Node -> Word only with `-UseWordForPdf`, 120 s per-document timeout; .docx: Word).
