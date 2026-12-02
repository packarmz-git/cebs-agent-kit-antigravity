---
description: "Read-only check of the see-and-click browser loop on your playwright Edge window (MCP only)"
---

Role: Pega Dev Lead (`@role-pegadevlead`). If that role rule is not active in this conversation, read `.agent/rules/role-pegadevlead.md` first.
Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Read-only browser check (pega-portal-browser skill, see-and-click loop). Make no Pega edits: no checkout, save, check-in or case changes.
Use only the `playwright` MCP browser tools.
0. First call `browser_navigate`. If the call fails because the server is not running, or no browser tools are available in this conversation: stop and tell the user only this: refresh the `playwright` server in Antigravity's MCP settings (Agent panel > ... > MCP Servers > Manage MCP Servers; first time: `tools\Enable-PlaywrightMcp.ps1 -Check`), then say continue.
1. Prefer a fast open: `browser_navigate` to the saved env URL from the brief header (none saved = ask which env, then `tools\Memory.ps1 Pega-Url -Env <L?>`). Sign-in/SSO/MFA shown = ask the user to sign in in that Edge window and wait (`browser_wait_for`), then continue.
2. Look: `browser_snapshot` once and `browser_take_screenshot` once to find the Dev Studio header search box; report its label and position.
3. Term: `<term>` (empty = workbasket). Replay the saved flow `tools/browser-flows/devstudio-search.js` in ONE `browser_run_code_unsafe` call (wrapped as `async (page) => { ... }`), changing only its `args` line (`search` = the box's visible label, placeholder or `data-test-id`). It clicks, clears, types, presses Enter, waits for idle and returns the result count.
4. Verify: `browser_snapshot` read-back and `browser_take_screenshot`; report whether results for the term are shown, and how many. Never report success without a count: `ok:false` / no `count=N` = say what the screen shows instead.
5. If a step failed: retry it once with the other method (coordinates via `browser_mouse_click_xy` vs locator), then tell the user what was seen and ask. If the fixed version works, save it as `local/browser-flows/devstudio-search.js`. A recurring UI trap: `tools\Memory.ps1 Gotcha -Agent pegadevlead -Text "<trap> -> <do this>"`.
Report a table: step | method (locator / coordinates / snapshot ref) | result | time (the runner's `ms`). Read-only throughout.
