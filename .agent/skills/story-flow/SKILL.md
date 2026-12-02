---
name: story-flow
description: "How a CEBS story moves through its stages in this single conversation: intake, test cases, spec, plan, build, review, test data, sign-off, QA execution. Use whenever a story ID should move forward."
keywords: story, pipeline, stages, intake, build, review, resume, run-story
---

# Story flow (single conversation)

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Prerequisites:** a work-item ID the user named; Windows PowerShell from the kit folder; Playwright MCP only if a stage needs the Pega browser.
**Tools:** `tools\Pipeline.ps1`, `tools\Memory.ps1`, `tools\V1.ps1`.
**KB:** KB-00 (index), KB-32 (glossary). Stage-specific skills add their own KB docs (see `docs/CONTEXT-MAP.md`).
**Workflows:** `/run-story`, `/resume-story`.

## Practice

You do every stage yourself in this conversation. There is no hand-off to another persona. Context stays in this chat; the user may open a new chat for a side task (that chat starts from the orientation rule, `GEMINI.md`, and this skill loaded cold).

Ask the user only for missing info or a hard stop (sign-in, an approval, a missing URL, delete / merge / JS-QP, Merged / Deployed).

## Stages

Order: intake -> test cases + spec (can proceed once both exist) -> plan -> build -> review -> test data -> sign-off (if enabled) -> QA execution.

Loop:

1. `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Pipeline.ps1 Next -Id <ID>`
2. Do the work of that stage using the matching skill (intake, qa-testing, pega-research, dev-build, code-review, test-data).
3. End the stage with exactly one last line: `RESULT: DONE` or `RESULT: ASK(<one clear question>, resume from: <step>)` or `RESULT: BLOCKED(<hard stop>)` or `RESULT: NEXT(<note>)`.
4. `tools\Pipeline.ps1 Check -Id <ID> -Stage <stage>` when the gate should pass. Repeat until BLOCKED, a hard stop, or DONE.

If the item has no folder yet (`tools\Memory.ps1 List-Items`), set it up first with `tools\V1.ps1 To-WorkItem -Number <ID>` (only that ID) and follow the `intake` skill.

Pega browser stages use the Playwright MCP tools (`pega-portal-browser`). If those tools are missing, ask the user to refresh the `playwright` server, then continue.

"pause" -> `tools\Pipeline.ps1 Pause -Id <ID> -Note "<next step>"`. "override: skip <rule>" -> `tools\Pipeline.ps1 Override` (user only, with `-UserOk`). Merged and Deployed only with the user's explicit OK.

Long work can stay in this conversation, or the user can start a new chat and `/resume-story <ID>` (files on disk are the source of truth; the new chat will not have this chat's messages).

Details of gates and limits: `docs/pipeline.md`.
