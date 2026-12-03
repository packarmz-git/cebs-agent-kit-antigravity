---
name: dynatrace-test-check
description: "after every test run, open Dynatrace in the kit Playwright browser, hand off sign-in, query Logs with the pcf-eai segment, and summarize ERROR/WARN results. L1-L6 only. API is rejected."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** After a test run, or when reproducing a failure and you need Dynatrace ERROR/WARN logs for the test window.
**Tools:** the kit's own `playwright` MCP (`.\tools\Enable-PlaywrightMcp.ps1` if no playwright tools), `.\tools\Memory.ps1`, `.\tools\Pipeline.ps1`
**KB:** KB-23, KB-24
**Workflows:** `/execute-tests`, `/triage-defect`, `/analyze-tracer`

# Dynatrace check after a test run (UI only)

Read-only; L1-L6 only; never Prod. Never create tokens or change Dynatrace settings.

The Dynatrace **API is rejected**. Do not call `.\tools\Dynatrace.ps1 Check` or `Get-DtTestErrors` first, and do not use a platform or classic token. If those commands are run, they print `API rejected; use the UI flow` and stop. The only path is the Playwright UI flow below. (`Dynatrace.ps1 Start` / `Stop` / `Window` may still mark the test window.)

Tenant URL (kit default): `https://luh09093.apps.dynatrace.com` (`config.json` `dynatrace.tenantUrl`, else `dtBaseUrl`). Environment name: NPE-FEC-FullStack. Use the kit's own `playwright` Microsoft Edge window (the same server as other kit browser work). If no playwright tools are available, tell the user to run `.\tools\Enable-PlaywrightMcp.ps1 -Install` and refresh MCP servers. Never use a built-in browser.

After sign-in, use the fastest UI path: navigate by URL when you can; `browser_take_screenshot` then `browser_mouse_click_xy` to open Logs, pick the segment, set the time range, and run the query. Type into the focused query box. Do not take a full `browser_snapshot` before every action; use a snapshot only to read results if a screenshot is not enough.

## UI flow

1. Open Dynatrace: `browser_navigate` to the tenant URL above.
2. **Login handoff (expected each session).** If a sign-in or SSO page is showing, stop. Tell the user: "Dynatrace is on the sign-in page. Please log in in the Edge window, then tell me when you're done." Wait until they say they are done. Never type credentials, never click through SSO, never fill a password or token.
3. Go to **Logs** (Logs and events). In the **segment picker** (UI control, not part of the DQL), add the segment `pcf-eai: 3534799` (kit default `dynatrace.segmentName` `pcf-fedex-eai`, value `3534799`).
4. Set the **time range** in the UI picker to the test window (from the test run start to now). If the window is unknown, use the last 30 minutes. Prefer the UI time picker (Dynatrace recommends this) rather than a `from:` in the query.
5. Paste and run a Grail DQL query in the Logs query box (syntax: `fetch logs` then `| filter ...`). See the example below. Then read the results and summarize: count of errors, top messages, and timestamps. Save a screenshot under `<item>/dynatrace/` or `<item>/screenshots/` and write a short summary to `<item>/dynatrace/dt-<stamp>.md`. Cite that file as evidence. Related errors on a Fail go to Defects with the report path.

## Example query (a test run)

Apply the segment and time range in the UI first, then run:

```
fetch logs
| filter loglevel == "ERROR" or loglevel == "WARN" or loglevel == "SEVERE" or matchesPhrase(content, "exception")
| filter matchesPhrase(content, "C-1229451") or matchesPhrase(content, "385550588291")
| fields timestamp, loglevel, log.source, content
| sort timestamp desc
| limit 200
```

Replace `C-1229451` and `385550588291` with the case IDs, tracking numbers, or rule names under test. Use `or matchesPhrase(content, "...")` for each extra id. If you have no id yet, drop the second `filter` line and review ERROR/WARN rows in the window.

Optional counts by level (same filters, after the segment and time range are set):

```
fetch logs
| filter loglevel == "ERROR" or loglevel == "WARN" or loglevel == "SEVERE" or matchesPhrase(content, "exception")
| filter matchesPhrase(content, "C-1229451") or matchesPhrase(content, "385550588291")
| summarize count = count(), by: { loglevel }
```

These use documented Grail DQL: `fetch logs`, `| filter` with `loglevel ==` and `matchesPhrase(content, "...")`, `| fields`, `| sort`, `| limit`, and `| summarize` / `by:`. Because no `from:` is set, the UI time range applies. Do not put the `pcf-eai: 3534799` segment in the query; the segment picker applies it.
