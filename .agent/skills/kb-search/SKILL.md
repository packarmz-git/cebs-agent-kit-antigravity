---
name: kb-search
description: "Search the CEBS knowledge base (kb/, numbered docs 00-33) scoped to the agent's primary docs first, with page citations."
---

# KB search
- Your docs first: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Search-KB.ps1 -Agent <your key> -Query "auto assign"` (map: kb/kb-map.json; index: kb/_INDEX-<your key>.md).
- Not found -> widen: same command without `-Agent`. Exact phrase `-Phrase`, regex `-Regex`, one doc `-Doc 09`.
- Cite as [KB-NN p.N] plus the doc name (Search-KB prints both). If the KB does not say, say so - do not invent Pega behaviour.
- Import / refresh (user's PC): `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Import-KnowledgeBase.ps1 -Source <folder>` (PDFs: .NET PDF text -> optional Node -> Word only with `-UseWordForPdf`, 120 s per-document timeout; .docx: Word).
