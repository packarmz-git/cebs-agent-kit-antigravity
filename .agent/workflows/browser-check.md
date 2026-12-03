---
description: "Read-only check of the see-and-click browser loop on your playwright Edge window (MCP only)"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Read-only browser check (pega-portal-browser skill, fastest path). Make no Pega edits: no checkout, save, check-in or case changes.
Use only the `playwright` MCP browser tools. Reading page elements works poorly in Pega because elements move around. Prefer visual point-and-click with screenshots and coordinates, or whatever is fastest.
0. Antigravity starts the `playwright` MCP server itself. First call `browser_navigate` (the Edge window opens maximized). If no playwright tools are available, or the call fails because the server is not running: stop and tell the user to run `.\tools\Enable-PlaywrightMcp.ps1 -Install` and refresh MCP servers (Agent panel > ... > MCP Servers > Manage MCP Servers), then say continue. Do not bring the window to the front or ask the user to look at it except for an MFA or SSO device prompt.
1. Prefer a fast open: `browser_navigate` to the saved env URL from the brief header (none saved = ask which env, then `.\tools\Memory.ps1 Pega-Url -Env <L?>`). A Pega username/password sign-in page = fill `config.json` `pegaLogin` with `.\tools\Get-ConfigValue.ps1` (do not ask first; never echo the values) and submit, then `browser_wait_for`. An MFA or SSO device prompt = ask the user to complete it in that Edge window and wait (`browser_wait_for`), then continue.
2. Look: `browser_take_screenshot` to find the Dev Studio header search box; report its label and position. Do not take a full `browser_snapshot` first.
3. Term: `<term>` (empty = workbasket). Click the box with `browser_mouse_click_xy`, type the term into the focused field, press Enter. Or replay the saved flow `tools/browser-flows/devstudio-search.js` in ONE `browser_run_code_unsafe` call if that is faster. Do not re-snapshot after the click. Wait only on visible results text with a short timeout.
4. Verify with a screenshot (snapshot only if you need an exact count and cannot read it from the image); report whether results for the term are shown, and how many. Never report success without a count: `ok:false` / no `count=N` = say what the screen shows instead.
5. If a step failed: retry it once with the other method (coordinates via `browser_mouse_click_xy` vs locator), then tell the user what was seen and ask. If the fixed version works, save it as `local/browser-flows/devstudio-search.js`. A recurring UI trap: `.\tools\Memory.ps1 Gotcha -Agent pegadevlead -Text "<trap> -> <do this>"`.
Report a table: step | method (coordinates / locator / snapshot ref) | result | time. Read-only throughout.
