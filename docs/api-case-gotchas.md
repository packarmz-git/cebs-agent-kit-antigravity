# CEBS API case gotchas

- **Phone fields**: exactly 10 numeric digits (e.g. `2025550101`). Hyphenated values (`202-555-0101`) make the API return HTTP 200 with `HighestSeverity: ERROR` and code **1004** - no case is created. `.\tools\Api-Case.ps1` treats that as failure and prints field messages.
- **ApplicationID / CaseOrigin**: for CEBS agents use `CEBS` and `Manual` (not the ICD sample `3534442` / `ACM`).
- **URLs**: `Setup-Workspace.ps1` runs `.\tools\Register-ApiUrls.ps1` so L1-L6 base + token URLs come from the local OpenAPI servers. Prod hosts (including bare `custsvc.fedex.com`) are skipped.
- **Fast path**: `.\tools\New-ApiCase.ps1 -Operation createServiceChangeCase -Env L3` (dry-run first).
- **Clone from a screenshot**: overlay visible fields on `templates/api/<operation>.json` (PR Delivery Issue = `createPackageResearchCase`) and submit with `New-ApiCase.ps1` (normal case API, not DX, not `/Cases`). The case ID on screen is only a label: never look it up in any env. Do not read the OpenAPI spec or KB first; read the spec only if the dry-run fails validation, and then only the failing field. If the named env is missing URLs or credentials, ask once (for example "L6 API isn't configured, use L1 or give me the L6 URL?") and do not inspect `Register-ApiUrls.ps1`. About 5 tool calls before submit.
