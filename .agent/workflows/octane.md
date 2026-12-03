---
description: "Open ALM Octane in the Playwright Edge window and do the named read, create or update in the UI (no API)"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Octane is UI-only (skill `octane-browser`). There is no API access: do not run the retired Octane API script and do not ask for an API key.

Use only the `playwright` MCP browser tools.

1. `browser_navigate` to `https://almoctane-ams.saas.microfocus.com/ui/?&p=642011/6006` (or the `config.json` `octane` baseUrl / sharedSpaceId / workspaceId if they differ). If browser tools are missing or the server is not running: tell the user to refresh the `playwright` server (Agent panel > ... > MCP Servers; first time: `.\tools\Enable-PlaywrightMcp.ps1 -Check`), then wait for continue.
2. **Login handoff (expected each session).** If a sign-in or SSO page is showing, stop. Tell the user: "Octane is on the sign-in page. Please log in in the Edge window, then tell me when you're done." Wait until they say they are done. Never type credentials, never click through SSO, never fill a password or token. Do not poll with `browser_wait_for` and continue on your own.
3. Prefer a screenshot and `browser_mouse_click_xy` (or a direct item URL). Do not take a full `browser_snapshot` before every action. Find the item or action the user named (look up a defect, add a comment, or update an item).
4. Do the requested read, comment, create or update in the UI (type into the focused field). Ask the user when only they can choose a value. Do not invent ids or field values.
5. Verify with a screenshot (snapshot only if you need an exact value). Report the id, title, status and URL that the UI now shows. If a work-item Octane id should be stored, ask the user to confirm it, then `.\tools\Pipeline.ps1 Set -Id <ID> -Octane <id> -Note "user confirmed <time>"`.
