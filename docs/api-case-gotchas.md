# CEBS API case gotchas

- **Phone fields**: exactly 10 numeric digits (e.g. `2025550101`). Hyphenated values (`202-555-0101`) make the API return HTTP 200 with `HighestSeverity: ERROR` and code **1004** - no case is created. `.\tools\Api-Case.ps1` treats that as failure and prints field messages.
- **ApplicationID / CaseOrigin**: for CEBS agents use `CEBS` and `Manual` (not the ICD sample `3534442` / `ACM`).
- **URLs**: `Setup-Workspace.ps1` runs `.\tools\Register-ApiUrls.ps1` so L1-L6 base + token URLs come from the local OpenAPI servers. Prod hosts (including bare `custsvc.fedex.com`) are skipped.
- **Fast path**: `.\tools\New-ApiCase.ps1 -Operation createServiceChangeCase -Env L3` (dry-run first).
