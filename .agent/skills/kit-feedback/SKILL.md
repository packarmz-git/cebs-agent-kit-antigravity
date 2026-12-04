---
name: kit-feedback
description: "Kit bug reports (automatic when a kit tool fails or misbehaves, or when the dev asks) and feature requests: Report-KitBug.ps1 writes one file per report to kit-bugs/ in the kit repo; summary with Show-KitFeedback.ps1 (/report-issue)."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Update the kit from git, or audit that skills and the context map still match the files; Report a kit bug or a feature request.
**Tools:** `.\tools\Report-KitBug.ps1`, `.\tools\Show-KitFeedback.ps1`, `.\tools\Log-KbGap.ps1`, `.\tools\Audit-Skills.ps1`, `.\tools\Build-AppPrimer.ps1`, `.\tools\Build-KitIndex.ps1`, `.\tools\Update-Kit.ps1`
**KB:** use `Search-KB.ps1` / the primers as needed.
**Workflows:** `/report-issue`, `/update-kit`

# Kit feedback (bugs and feature requests)

**Kit bugs (1.1.47): report them automatically, in the repo.** When a kit tool or workflow fails or misbehaves (parser error, exception, wrong or missing result, a step that contradicts the instructions), file it without the dev asking - and also when the dev asks - with `.\tools\Report-KitBug.ps1 -Tool <tool or workflow> -Title '...' -Happened '...' -Expected '...' -ErrorText '...' (or -ErrorFile) -Steps '...' [-DevAsked]`. Same tool + title already open = `AGENT: KIT-BUG-DUPLICATE` (nothing written). Secrets are stripped; never paste a password or token. KB gaps and bugs are ONE markdown file per entry in the kit repo (`kb/gaps/`, `kit-bugs/`), published like Update-TeamScope: only that file is committed and pushed to main; a rejected push goes to a branch (`AGENT: KIT-FEEDBACK-PR`: give the dev the PR link). Offline or no access -> `AGENT: KIT-FEEDBACK-QUEUED` (waits in `local/kit-feedback-queue/`; Kit-Health and the daily run publish it); `AGENT: KIT-REPO-ACCESS` = tell the dev to sign into GitHub with the FedEx account via SSO and ask Marshal for collaborator access; `AGENT: KIT-FEEDBACK-BLOCKED` = reword without the flagged value. When the kit is fixed: `-Resolve <file> -FixCommit <sha> -Note '...'`. Open counts: Kit-Health; summary (gaps by proposed KB target, bugs by tool): `.\tools\Show-KitFeedback.ps1`.

Feature requests (when the dev asks) go the same way: `Report-KitBug.ps1 -Tool <area> -Title 'Feature request: ...' -Happened '<need>' -Expected '<benefit>' -DevAsked`.
Use when the user (or you) hits a kit problem or wants a kit improvement. Report the kit, never FedEx data. Agents do not change kit code themselves - this is the way to get it fixed. Reply to the dev with the file name (or the PR link) and log it: `.\tools\Memory.ps1 Add-Note -Kind decision -Story <ID>` when it relates to a story.

Repo (1.1.47): the kit lives in the private repo `https://github.com/marshal-packard_fedex/cebs-agent-kit-antigravity`. Devs push with their FedEx GitHub account (sign in through FedEx SSO, `https://github.com/enterprises/fedex/sso`) after Marshal Packard adds them as collaborators. There is no GitHub-issue path any more; bug reports and feature requests are files in `kit-bugs/`.
