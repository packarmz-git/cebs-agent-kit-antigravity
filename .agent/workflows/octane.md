---
description: "Open ALM Octane in the Playwright Edge window and do the named read, create or update in the UI (no API)"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Octane is UI-only (skill `octane-browser`). There is no API access: do not run the retired Octane API script and do not ask for an API key.

Use only the `playwright` MCP browser tools.

1. `browser_navigate` to `https://almoctane-ams.saas.microfocus.com/ui/?&p=642011/6006` (or the `config.json` `octane` baseUrl / sharedSpaceId / workspaceId if they differ). If browser tools are missing or the server is not running: tell the user to refresh the `playwright` server (Agent panel > ... > MCP Servers; first time: `.\tools\Enable-PlaywrightMcp.ps1 -Check`), then wait for continue.
2. SSO / MFA shown: ask the user to complete it in that Edge window (Octane has no password in `config.json`; never invent one). `browser_wait_for` until the sign-in text is gone, then continue.
3. `browser_snapshot` (and a screenshot if the next target is unclear). Find the item or action the user named.
4. Do the requested read, create or update in the UI. Ask the user when only they can choose a value. Do not invent ids or field values.
5. Verify with a fresh `browser_snapshot` (screenshot at checkpoints or on failure). Report the id, title, status and URL that the UI now shows. If a work-item Octane id should be stored, ask the user to confirm it, then `.\tools\Pipeline.ps1 Set -Id <ID> -Octane <id> -Note "user confirmed <time>"`.
