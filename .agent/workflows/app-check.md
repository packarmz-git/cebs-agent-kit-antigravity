---
description: "Quiz: 5 questions on the application from the primer, to check the agent knows it"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Check that you know the CEBS application from the **application primer** and **Pega fundamentals primer** (read `local\instructions\app-primer.instructions.md` and `pega-primer.instructions.md` first; `Setup-Workspace.ps1` generates them from the KB).
Do not open other files or run other tools first. Answer these 5 questions from the primers only, each in 1-3 lines, citing the primer
section (and [KB-NN] when the primer names one):
1. Which case types does the application have, which class holds each, and what do two glossary terms mean?
2. Name the main flows; how do assignments, routing and data pages (vs activities / data transforms) fit in?
3. Which rulesets matter most, how do rule resolution and branches / ruleset versions decide which rule runs, and what naming conventions apply?
4. What are environments L1-L6 used for, and how do you reach each (browser, API, read-only DB)? Which is Prod?
5. Pick a feature from the primer's entry-point list: where would you start to analyse it (which entry-point rule, what you trace
 next, which references you follow), and when - if ever - would you use the Dev Studio search bar?
Then score yourself: for each answer, "from primer" or "primer lacks it". For anything the primer lacks, name the KB file from its
links index you would open, and tell the user: "rebuild with tools\Build-AppPrimer.ps1" if the primer is missing or empty,
or "add it to kb\app-primer-notes.md (maintainer)" if the KB itself lacks it.

KB gap: before researching, check `.\tools\Log-KbGap.ps1 -Search '<words>'` and reuse earlier findings. Anything you then had to look up on your own that the KB should have covered -> `.\tools\Log-KbGap.ps1` at the point you have the answer, WITH the findings (-Findings, -HowFound, -Caveats, -Env, -AppliesTo, -KbTarget, -ProposedKbText; no asking, no explaining; an open gap on the same topic gets the new findings appended). A kit tool failed or misbehaved -> `.\tools\Report-KitBug.ps1`.
