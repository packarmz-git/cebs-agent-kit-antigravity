# kb - knowledge base

A core part of the kit: `docs\` (numbered source documents), the generated `NN-*.txt|md` text, `_INDEX*.md`,
`manifest.json`, `kb-map.json`, `urls.md` and this file. To refresh it from a folder of source documents:

    powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Import-KnowledgeBase.ps1 -Source "C:\path\to\CEBS KB" -Commit

- Incremental: each document is hashed (SHA-256); only new or changed ones are converted and re-indexed; removed ones
  have their text and index entries dropped. `-Full` reconverts everything. No database.
- `manifest.json`: per document `file`, `sha256`, `pages`, `imported` (plus title, keywords, output file).
- Writes `kb\NN-*.txt|md`, `kb\_INDEX.md` and `kb\_INDEX-<key>.md` (role key, e.g. `_INDEX-qa.md`) (per `kb-map.json`).
- `kb-map.json`: primary docs per agent (00 and 32 are shared) and keyword `rules` that auto-assign NEW docs (matched on
  title, file name and top keywords). The run prints an UNASSIGNED list - map those by hand.
- `urls.md`: V1 / Pega / Dynatrace URLs and field names (no credentials).
- Search: `tools\Search-KB.ps1 -Agent <key> -Query "..."` - each hit shows `[KB-NN p.N]`, the doc name and page.
