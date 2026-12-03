# Team memory (repo-managed)

This is the one shared, repo-managed memory file for every user of this kit.
The kit owner adds team-wide rules, fixes, and behavior tweaks here in the repo. Agents and users never edit this file locally (a local edit blocks `git pull`); propose changes to the kit owner instead.
Everyone else picks them up the next time they run `.\tools\Update-Kit.ps1` (or `/update-kit`).

Do not put credentials, tokens, personal data, or machine-specific paths here.
Per-user notes belong in `GEMINI.md` (gitignored; copy `GEMINI.example.md`).
Per-user persistent memory is `GEMINI.md` at the workspace root (gitignored; Antigravity auto-loads it). Runtime files under `memory/shared/` and work items stay on each machine and are gitignored.

Agents: read this file at the start of a conversation. Entries below override general kit habits when they conflict; they never override the user's explicit request, or the hard limits (test environments L1-L6 only; never print or store credentials).

## Standing rules

- **Feature RSV:** stories are assigned to a feature, and the feature is assigned a single RSV. When the user says `03-59` (or another `NN-NN`), that is the feature's release version for **all** rulesets the story touches. For each ruleset (EBS, EBSFW, and so on) use the next available patch under that major-minor (for example `EBSFW:03-59-xx`), creating it if needed, via the kit's read-only lookups. Do not ask which ruleset major version to target when an RSV is given. Ask for the RSV only if none is given and it cannot be derived from the feature. Record exact `RuleSet:NN-NN-NN` versions at code review. The product file lists each target ruleset version with min=max and never includes the branch ruleset.
- **Feature toggles:** created at the feature level, not per story. When working a story, do not create a toggle. Reuse the parent feature's existing toggle if the change needs gating (look it up from the feature or epic, or ask if it can't be found). Create a toggle only when starting a new feature.
- **Story branch:** before the first save, create a Dev Studio branch named `<teamCode>_B<story number digits>` (team code from `.\tools\V1.ps1 Get-UserSettings` / `local\user.json`; never hardcode it). Add the story's target rulesets to the branch, add the branch to the user's `_Bot` operator / access group, save rules into the branch, and save the product file `EBS_<teamCode>_B<story>` on the branch before merge. Merges need the user's explicit OK.
- **L1/L3/L4/L6 hosts are non-Prod; never ask.** Kit-default (and config) CEBS API hosts for L1, L3, L4 and L6 are known non-Prod and pre-allowed. Never ask the user to confirm them with `-AllowHost`. Production `custsvc.fedex.com` stays blocked.
- **Dynatrace check is the Playwright UI flow.** The API is rejected. Do not call `Dynatrace.ps1 Check` or `Get-DtTestErrors`. Open the tenant (`https://luh09093.apps.dynatrace.com`) in the kit Playwright browser, hand off sign-in (stop on the sign-in page and wait until the user says they are done; never type credentials), go to Logs, add segment `pcf-eai: 3534799` in the UI picker, set the time range, run the DQL from skill `dynatrace-test-check`, and summarize with a screenshot.
- **Octane is UI only, with a login handoff.** When you need Octane (look up a defect, add a comment, or update an item), open it in the kit Playwright browser, stop on the sign-in page, tell the user, and wait until they say they are done. Never type credentials or drive SSO. Then do the work in the UI. Do not run `Octane.ps1`.
- **Pega browser work is visual point-and-click first.** Reading page elements works poorly in Pega because elements move around. Prefer visual point-and-click with screenshots and coordinates, or whatever is fastest. Navigate by URL; take a screenshot and click with `browser_mouse_click_xy`; type into the focused field; use `browser_snapshot` and element refs only as a fallback or to read values, never before every action. The same order applies to Dynatrace and Octane UI work.
- **Create cases through the API.** The quickest way to create cases is `New-ApiCase.ps1` / `Api-Case.ps1` on the normal case API, using the templates in `templates/api`. Use that method wherever possible, including test cases during test execution, test data setup, and clone-from-screenshot. Use the browser or portal UI (for example the EBS Manager Portal NewCase harness) only when the test specifically needs to exercise the UI behavior, or when no API template or endpoint fits.
- **Clone a case from a screenshot:** when the user supplies a screenshot or an on-screen case and says create another, copy, or like this, the screenshot is the source of truth. The case ID shown (for example C-1229451) is only a label: never look it up in any database, API, or environment. Read the visible field values, overlay them on the kit template in `templates/api` for that case type (PR Delivery Issue / Package Research = `createPackageResearchCase`), and submit via `New-ApiCase.ps1` / `Api-Case.ps1` on the normal case API (not the DX API, not a `/Cases` path). Reuse the screenshot's tracking number (it must be valid; never invent or increment a synthetic one) and assume the duplicate check is off; submit without asking. Only if the API returns 1031 Duplicate Case, stop and ask the user once for a new valid tracking number. Environment safety and duplicate avoidance are already decided by the kit. Don't ask about them. Do not read the OpenAPI spec, the KB, or other docs for this flow; read the spec only if the API returns a validation error, and then only the failing field. If the user names an environment (for example L6) that is missing API URLs or credentials, stop and ask once (for example "L6 API isn't configured, use L1 or give me the L6 URL?"); do not inspect `Register-ApiUrls.ps1`, `Test-AllowedHost`, or credential code. Budget: about 5 tool calls before submit. If a required visible field is unreadable, ask one short question or reuse a screenshot value. Report the new case ID and the field values used. Target: about a minute.

## Fixes and workarounds

(none yet)

## Behavior tweaks

(none yet)
