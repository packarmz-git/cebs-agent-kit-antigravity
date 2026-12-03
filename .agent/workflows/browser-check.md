---
description: "Read-only check of the see-and-click browser loop on your playwright Edge window (MCP only)"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Read-only browser check (pega-portal-browser skill, see-and-click loop). Make no Pega edits: no checkout, save, check-in or case changes.
Use only the `playwright` MCP browser tools.
0. Antigravity starts the `playwright` MCP server itself. First call `browser_navigate` (the Edge window opens maximized). If no playwright tools are available, or the call fails because the server is not running: stop and tell the user to run `.\tools\Enable-PlaywrightMcp.ps1 -Install` and refresh MCP servers (Agent panel > ... > MCP Servers > Manage MCP Servers), then say continue. Do not bring the window to the front or ask the user to look at it except for an MFA or SSO device prompt.
1. Prefer a fast open: `browser_navigate` to the saved env URL from the brief header (none saved = ask which env, then `.\tools\Memory.ps1 Pega-Url -Env <L?>`). A Pega username/password sign-in page = fill `config.json` `pegaLogin` with `.\tools\Get-ConfigValue.ps1` (do not ask first; never echo the values) and submit, then `browser_wait_for`. An MFA or SSO device prompt = ask the user to complete it in that Edge window and wait (`browser_wait_for`), then continue.
2. Look: `browser_snapshot` once and `browser_take_screenshot` once to find the Dev Studio header search box; report its label and position.
3. Term: `<term>` (empty = workbasket). Replay the saved flow `tools/browser-flows/devstudio-search.js` in ONE `browser_run_code_unsafe` call (wrapped as `async (page) => { ... }`), changing only its `args` line (`search` = the box's visible label, placeholder or `data-test-id`). It clicks, clears, types, presses Enter, waits for idle and returns the result count.
4. Verify: `browser_snapshot` read-back and `browser_take_screenshot`; report whether results for the term are shown, and how many. Never report success without a count: `ok:false` / no `count=N` = say what the screen shows instead.
5. If a step failed: retry it once with the other method (coordinates via `browser_mouse_click_xy` vs locator), then tell the user what was seen and ask. If the fixed version works, save it as `local/browser-flows/devstudio-search.js`. A recurring UI trap: `.\tools\Memory.ps1 Gotcha -Agent pegadevlead -Text "<trap> -> <do this>"`.
Report a table: step | method (locator / coordinates / snapshot ref) | result | time (the runner's `ms`). Read-only throughout.
