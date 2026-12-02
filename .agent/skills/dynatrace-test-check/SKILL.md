---
name: dynatrace-test-check
description: "after every test run, one read-only call reports Dynatrace ERROR/WARN logs and problems for the test window on the target host (API when a token exists, else browser fallback). L1-L6 only."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Write test cases from acceptance criteria, or execute them with evidence; Reproduce a failure, analyse a tracer, or raise a defect.
**Tools:** `.\tools\Analyze-Tracer.ps1`, `.\tools\Dynatrace.ps1`, `.\tools\Get-LatestTracer.ps1`, `.\tools\Memory.ps1`, `.\tools\Pipeline.ps1`, `.\tools\V1.ps1`
**KB:** KB-03, KB-04, KB-05, KB-06, KB-12, KB-13, KB-14, KB-15, KB-16, KB-23, KB-24
**Workflows:** `/analyze-tracer`, `/execute-tests`, `/generate-test-cases`, `/triage-defect`

# Dynatrace check after a test run
Read-only; no approval needed in L1-L6. Never Prod. Never create tokens or change Dynatrace settings.
Environment: NPE-FEC-FullStack https://luh09093.apps.dynatrace.com (`credentials.json` `dynatrace.tenantUrl`, else config `dtBaseUrl`). The pcf-fedex-eai segment (`lwSJGCYMwZt` / `label` / `3534799`) is a kit default when the file leaves those fields blank. `Dynatrace.ps1` sends it as `filterSegments` on `query:execute`.

## Run it
1. Window: Api-Case / New-ApiCase mark it automatically. Browser / manual test: `Invoke-CebsDynatrace Start -Env L3 -Item <ID> -CaseId <case>` before, `Invoke-CebsDynatrace Stop -Env L3` after.
2. Right after the test: `Get-DtTestErrors -Env L3 -CaseId <case> -Item <ID>` (module `tools\CebsKit.psm1`; or `.\tools\Dynatrace.ps1 Check ...`). Defaults: last window +/- 2 min; host = `-HostName`, else `dtHosts.<env>`, else the Pega URL host.
3. **Token present** (DT_TOKEN classic API, or DT_PLATFORM_TOKEN / DT_CLIENT_ID+SECRET for Grail DQL): the summary prints directly.
4. **No token** (today): it prints BROWSER FALLBACK - the DQL (also in `<item>\dynatrace\dt-*.dql`), a Notebooks link and the rows file name. With your playwright browser (the user's SSO session): open the link (no query shown -> Notebooks or Logs app, paste the DQL, Run); download the table as CSV to the rows file, or write the rendered rows there (`timestamp,loglevel,content`); then `Get-DtTestErrors -Summarize <rows file> -Env L3 -CaseId <case> -Item <ID>`.
5. Read the summary: `!` lines match the test ids - related to the test. Problems and top error signatures follow. Cite `<item>\dynatrace\dt-*.md` as evidence when it explains a Fail; related errors on a Fail -> Defects with the report path.

## Credentials (the user / a Dynatrace admin; never in chat)
Preferred: the user fills `credentials.json` `dynatrace.platformToken` (optional `classicToken` / OAuth client). Tenant URL and segment are kit defaults. That file is gitignored; never read it into chat. Optional fallback: `.\tools\Setup-Tokens.ps1 -Name DT` (classic: entities.read, problems.read, logs.read, events.read) | `-Name DTPLATFORM` | `-Name DTOAUTH` (storage:logs:read, storage:events:read, storage:buckets:read). Exit 4 = rejected (401) or missing scope (403, named).
