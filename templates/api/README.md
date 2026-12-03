# Known-good synthetic API request templates

Used by `.\tools\New-ApiCase.ps1` for "create X case in Ln" without re-reading the OpenAPI spec. When the user asks to create a case, run it without `-DryRun` (submit immediately). Use `-DryRun` only if the user asked to preview.

- File name = operationId + `.json` (e.g. `createServiceChangeCase.json`, `createPackageResearchCase.json` for PR Delivery Issue / Package Research).
- Synthetic only: `TEST-` ids, `@example.com` emails, phones = **exactly 10 digits** (no hyphens; API error 1004 otherwise).
- Defaults: `ClientDetails.ApplicationID = CEBS`, `Data.CaseOrigin = Manual`.
- On a successful create, New-ApiCase overwrites the template with the payload that worked.

Never put real customer data or credentials here.
