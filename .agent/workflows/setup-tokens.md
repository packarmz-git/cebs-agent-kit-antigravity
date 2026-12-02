---
description: "Check personal V1 / Dynatrace / Octane tokens"
---

Values in angle brackets (<ID>, <term>, ...) come from what the user typed after the command; ask once if one is missing.

Run `.\tools\Kit-Health.ps1 -Config` and `.\tools\Setup-Tokens.ps1 -Check`. For a missing or invalid VersionOne token, ask the user to run `.\tools\Set-Credentials.ps1` in their own terminal (V1 > avatar > Applications > Personal Access Token; never ask for the token in chat). For Dynatrace, prefer filling `credentials.json` `dynatrace.platformToken` (or `.\tools\Setup-Tokens.ps1 -Name DTPLATFORM`). Octane is optional: fill `credentials.json` or `.\tools\Setup-Tokens.ps1 -Name OCTANE`. Never read or print a token variable. Report only the setup-check / tool result (no secret values).
