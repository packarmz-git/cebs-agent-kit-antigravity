---
description: "Analyze the latest Pega tracer"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Build/query the condensed log first (`.\tools\Analyze-Tracer.ps1 -Path latest -Item <ID>`<query>). Prefer `-Find` for property names (e.g. addressToBeClassified). Summarise errors, soft flags and slow rules, with sequence numbers; propose the root-cause rule. Do not rescan the full XML when a fresh condensed log already answers the question.
