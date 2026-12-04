---
name: kit-feedback
description: "Kit bug reports (automatic when a kit tool fails or misbehaves, or when the dev asks) and feature requests: Report-KitBug.ps1 writes one file per report to the SharePoint CEBS Agent Kit folder; summary with Show-KitFeedback.ps1 (/report-issue)."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Update the kit from git, or audit that skills and the context map still match the files; Report a kit bug or a feature request.
**Tools:** `.\tools\Report-KitBug.ps1`, `.\tools\Show-KitFeedback.ps1`, `.\tools\Log-KbGap.ps1`, `.\tools\Audit-Skills.ps1`, `.\tools\Build-AppPrimer.ps1`, `.\tools\Build-KitIndex.ps1`, `.\tools\New-KitIssue.ps1`, `.\tools\Update-Kit.ps1`
**KB:** use `Search-KB.ps1` / the primers as needed.
**Workflows:** `/report-issue`, `/update-kit`

# Kit feedback (bugs and feature requests)

**Kit bugs (1.1.46): report them automatically.** When a kit tool or workflow fails or misbehaves (parser error, exception, wrong or missing result, a step that contradicts the instructions), file it without the dev asking - and also when the dev asks - with `.\tools\Report-KitBug.ps1 -Tool <tool or workflow> -Title '...' -Happened '...' -Expected '...' -ErrorText '...' (or -ErrorFile) -Steps '...' [-DevAsked]`. Same tool + title already open = `AGENT: KIT-BUG-DUPLICATE` (nothing written). Secrets are stripped; never paste a password or token. Both write ONE small markdown file per entry to the synced Enterprise Case Documents library, `Documents/CaseCrusadersSystems/CEBS Agent Kit/KB Gaps` and `.../Bug Reports` (config `kitFeedbackFolder`), never to git (FedEx enterprise GitHub accounts cannot push to the public repo). Not synced or folder not found -> the file waits in `local/kit-feedback-queue/` and the tool prints `AGENT: SETUP-SHAREPOINT-SYNC` (run `.\tools\Show-TeamSync.ps1` with the dev) or `AGENT: SETUP-KIT-FEEDBACK-FOLDER` (ask the dev to sync that folder); Kit-Health and the daily run move queued files over. When the KB (or the kit) is fixed: `-Resolve <file> -Note '...'`. Open counts: Kit-Health; summary: `.\tools\Show-KitFeedback.ps1`.

Feature requests (when the dev asks) go the same way: `Report-KitBug.ps1 -Tool <area> -Title 'Feature request: ...' -Happened '<need>' -Expected '<benefit>' -DevAsked`. The GitHub issue flow below (`New-KitIssue.ps1`) is only for an account that can post to the repo, and still only after the user's explicit yes.
Use when the user (or you) hits a kit problem or wants a kit improvement. Report the kit, never FedEx data. Agents do not change kit code themselves - this is the way to get it fixed.

1. **Draft** from the template fields: Title, Summary, then Steps + Expected (bug) or Need + Benefit (feature). Auto-fill: your agent key, kit version (`kitVersion` in config), work ID if relevant, last error text.
2. **Sanitize** (always, draft only - nothing is posted): `.\tools\New-KitIssue.ps1 -Type bug|feature -Agent <you> -Title "..." -Summary "..." [-Steps/-Expected | -Need/-Benefit] [-Item <ID>] [-ErrorText "..."]`
 - Strips tokens, passwords, cookies, session IDs; replaces names, emails, phones, addresses, tracking/AWB and account numbers with placeholders. C-######## case IDs and work IDs stay.
 - Never put a token in an issue. If the error text needs a value to make sense, describe it instead.
3. **Show** the full sanitized draft (repo, title, body) and ask: "Post this issue? (yes/no)". **Wait for an explicit yes.**
4. **After yes only**:
 a. GitHub MCP issue-create tool, if available: use the JSON from `-DraftOnly` (owner, repo, title, body, labels, assignees).
 b. Otherwise the same command + `-Confirm`: posts with `gh issue create` if gh is signed in.
 c. If gh is missing or signed out, it is queued in `feedback/outbox/`; later `.\tools\New-KitIssue.ps1 -Flush -Confirm` (again only after the user's yes).
 No / no answer: keep the draft, post nothing.
5. Reply with the issue URL (or the outbox file) and log it: `.\tools\Memory.ps1 Add-Note -Kind decision -Story <ID>`.

Repo: `feedback.repo` in config (`marshal-packard_fedex/cebs_agent_kit`). Labels: `bug` or `enhancement`, `agent:<key>`, `from-agent`. Assignee: `feedback.assignee`, else the CODEOWNERS owner.
