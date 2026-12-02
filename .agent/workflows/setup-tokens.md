---
description: "Check personal V1 / Dynatrace / Octane tokens"
---

Role: Business Lead (`@role-businesslead`). If that role rule is not active in this conversation, read `.agent/rules/role-businesslead.md` first.
Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Run `tools\Setup-Tokens.ps1 -Check`. If there's no token (or it is invalid), run Setup-Tokens yourself: `powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Setup-Tokens.ps1 -Name V1` (or `-Name DT`; Octane is optional: `-Name OCTANE` opens two popups, client ID then secret). A secure popup appears; tell me to create MY personal token (V1: avatar > Applications; Dynatrace: Access tokens, read-only scopes; Octane: an API access key - skip it if I don't have Octane access yet), paste it in the popup and press Save. Never ask for a token in chat, and never read or print a token variable. Report only the tool's one-line result (`V1_TOKEN saved and verified (ends ...xxxx)` or the error).
