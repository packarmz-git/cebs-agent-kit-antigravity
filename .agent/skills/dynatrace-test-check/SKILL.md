---
name: dynatrace-test-check
description: "QA Lead (owner), Test Data, Defects: after every test run, one read-only call reports Dynatrace ERROR/WARN logs and problems for the test window on the target host (API when a token exists, else browser fallback). L1-L6 only."
---

# Dynatrace check after a test run
Read-only; no approval needed in L1-L6. Never Prod. Never create tokens or change Dynatrace settings.
Environment: NPE-FEC-FullStack https://luh09093.apps.dynatrace.com (config `dtBaseUrl`).

## Run it
1. Window: Api-Case / New-ApiCase mark it automatically. Browser / manual test: `Invoke-CebsDynatrace Start -Env L3 -Item <ID> -CaseId <case>` before, `Invoke-CebsDynatrace Stop -Env L3` after.
2. Right after the test: `Get-DtTestErrors -Env L3 -CaseId <case> -Item <ID>` (module `tools\CebsKit.psm1`; or `tools\Dynatrace.ps1 Check ...`). Defaults: last window +/- 2 min; host = `-HostName`, else `dtHosts.<env>`, else the Pega URL host.
3. **Token present** (DT_TOKEN classic API, or DT_PLATFORM_TOKEN / DT_CLIENT_ID+SECRET for Grail DQL): the summary prints directly.
4. **No token** (today): it prints BROWSER FALLBACK - the DQL (also in `<item>\dynatrace\dt-*.dql`), a Notebooks link and the rows file name. With your playwright browser (the user's SSO session): open the link (no query shown -> Notebooks or Logs app, paste the DQL, Run); download the table as CSV to the rows file, or write the rendered rows there (`timestamp,loglevel,content`); then `Get-DtTestErrors -Summarize <rows file> -Env L3 -CaseId <case> -Item <ID>`.
5. Read the summary: `!` lines match the test ids - related to the test. Problems and top error signatures follow. Cite `<item>\dynatrace\dt-*.md` as evidence when it explains a Fail; related errors on a Fail -> Defects with the report path.

## Credentials (the user / a Dynatrace admin; never in chat)
`tools\Setup-Tokens.ps1 -Name DT` (classic: entities.read, problems.read, logs.read, events.read) | `-Name DTPLATFORM` | `-Name DTOAUTH` (storage:logs:read, storage:events:read, storage:buckets:read). Exit 4 = rejected (401) or missing scope (403, named).
