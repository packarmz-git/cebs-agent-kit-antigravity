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
- **Story branch:** before the first save, create a Dev Studio branch named `<teamCode>_B<story number digits>` (team code from `.\tools\V1.ps1 Get-UserSettings` / `local\user.json`; never hardcode it). Add the story's target rulesets to the branch, add the branch to the user's `_Bot` operator / access group, save rules into the branch, and save the product file `EBS_<teamCode>_B<story>` on the branch before merge. Merges need the user's explicit OK.
- **Clone a case from a screenshot:** when the user supplies a screenshot or an on-screen case and says create another, copy, or like this, the screenshot is the source of truth. Read the visible field values, map them straight into a new request of the same case type (for example PR Delivery Issue), and submit it through the kit's case-creation path (`New-ApiCase.ps1` / `Api-Case.ps1` on the normal case API; not the DX API and not a `/Cases` path). Do not query the database or make discovery or lookup API calls to rebuild the data. If a required field is missing or unreadable, ask the user one short question, or reuse a value from the screenshot; do not investigate. Report the new case ID and the field values used. Target: about a minute.

## Fixes and workarounds

(none yet)

## Behavior tweaks

(none yet)
