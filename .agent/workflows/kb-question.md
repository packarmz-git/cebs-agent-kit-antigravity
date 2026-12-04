---
description: "Answer from the knowledge base with citations"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Answer: <question>. Search your docs first (Search-KB -Agent <you>), widen if not found, cite [KB-NN p.N], say clearly if the KB does not cover it. Before researching outside the KB, check `.\tools\Log-KbGap.ps1 -Search '<words>'` (earlier findings in `kb/gaps/`). If you then had to find the answer elsewhere (DB, rule export, web, asking the dev), log the gap with your findings at that point: `.\tools\Log-KbGap.ps1 -Topic ... -LookedUp ... -Findings ... -HowFound ... -KbTarget ... -ProposedKbText ...` (no asking, no explaining; same open topic = appended).
