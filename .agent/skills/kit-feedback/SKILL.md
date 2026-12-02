---
name: kit-feedback
description: "File a kit bug report or feature request from any agent chat as a sanitized issue on the team repo (/report-issue). Posts only after the user's explicit yes."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Update the kit from git, or audit that skills and the context map still match the files; Report a kit bug or a feature request.
**Tools:** `tools\Audit-Skills.ps1`, `tools\Build-AppPrimer.ps1`, `tools\Build-KitIndex.ps1`, `tools\New-KitIssue.ps1`, `tools\Update-Kit.ps1`
**KB:** use `Search-KB.ps1` / the primers as needed.
**Workflows:** `/report-issue`, `/update-kit`

# Kit feedback (bugs and feature requests)
Use when the user (or you) hits a kit problem or wants a kit improvement. Report the kit, never FedEx data. Agents do not change kit code themselves - this is the way to get it fixed.

1. **Draft** from the template fields: Title, Summary, then Steps + Expected (bug) or Need + Benefit (feature). Auto-fill: your agent key, kit version (`kitVersion` in config), work ID if relevant, last error text.
2. **Sanitize** (always, draft only - nothing is posted): `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\New-KitIssue.ps1 -Type bug|feature -Agent <you> -Title "..." -Summary "..." [-Steps/-Expected | -Need/-Benefit] [-Item <ID>] [-ErrorText "..."]`
 - Strips tokens, passwords, cookies, session IDs; replaces names, emails, phones, addresses, tracking/AWB and account numbers with placeholders. C-######## case IDs and work IDs stay.
 - Never put a token in an issue. If the error text needs a value to make sense, describe it instead.
3. **Show** the full sanitized draft (repo, title, body) and ask: "Post this issue? (yes/no)". **Wait for an explicit yes.**
4. **After yes only**:
 a. GitHub MCP issue-create tool, if available: use the JSON from `-DraftOnly` (owner, repo, title, body, labels, assignees).
 b. Otherwise the same command + `-Confirm`: posts with `gh issue create` if gh is signed in.
 c. If gh is missing or signed out, it is queued in `feedback/outbox/`; later `tools\New-KitIssue.ps1 -Flush -Confirm` (again only after the user's yes).
 No / no answer: keep the draft, post nothing.
5. Reply with the issue URL (or the outbox file) and log it: `tools\Memory.ps1 Add-Note -Kind decision -Story <ID>`.

Repo: `feedback.repo` in config (`marshal-packard_fedex/cebs_agent_kit`). Labels: `bug` or `enhancement`, `agent:<key>`, `from-agent`. Assignee: `feedback.assignee`, else the CODEOWNERS owner.
