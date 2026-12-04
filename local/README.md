# local/ - your personal overrides

Everything here is yours: the kit never overwrites it, and it is not meant to be shared (keep it out of git).

| Put here | Picked up by |
|---|---|
| `local/applied-version` | `Apply-KitActions.ps1` - the last kit version whose Actions for agents were carried out (written by `-MarkApplied`) |
| `local/last-team-scope` | `Show-TeamScope.ps1 -MarkRead` - hash of the last `team/<code>/SCOPE.md` the agent summarized |
| `local/enterprise-case-documents-sync.json` | `Show-TeamSync.ps1 -Path` - local OneDrive path of the TOP-LEVEL synced Enterprise Case Documents library (optional; team instructions stay in `team/<CODE>/SCOPE.md`) |
| `local/team-sync.json` | older stamp still read by `Show-TeamSync.ps1` if the new file is missing |
| `local/team-ppm-folder.json` | `Show-TeamPpmFolder.ps1 -Path` - local OneDrive path of YOUR team's SharePoint folder that contains `PPM - TC + CR` (where `File-PpmDocs.ps1` files the PPM docs) |
| `local/daily-kit-update.automation.md` | `Setup-Workspace.ps1` - copy of the daily update automation prompt and schedule (from `templates/daily-kit-update.automation.md`) |
| `local/config.json` | the kit tools (loaded after config.example.json and config.json) |
| `local/instructions/*.instructions.md` | generated primers (`app-primer`, `pega-primer`) from `.\tools\Build-AppPrimer.ps1`; agents read them first (`/app-check`) |
| `local/user.json` | `.\tools\V1.ps1 Set-Team` - your V1 team (validated in V1), team code (`-Code PP`) and optional scope; your work folders go under `work\<Team>` (written by the tool) |
| `local/last-decisions.json` | `.\tools\Pipeline.ps1 Set` - the decisions you confirmed last (offered as defaults for the next item; written by the tool) |
| `local/display-names.json` | optional display names for roles on the dashboard |
| `local/api-spec` | `.\tools\Sync-ApiPortal.ps1` - link (junction) to the API portal's `openapi\` folder so agents read the CEBS API spec in the workspace (the spec stays on your PC) |
| `local/flow-overrides.log` | `.\tools\Pipeline.ps1 Override` - flow rules you overrode (written by the tool) |
| `local/browser-flows/<name>.js` | the pega-portal-browser skill - saved see-and-click flows; agents save and re-learn them; they win over `tools/browser-flows/` |
| `local/config.json` `localOverrides` | optional personal URL or host overrides for testing (`.\tools\Memory.ps1 Pega-Url -Url`). Shared URLs live in `config/environments.json`; do not put them here as top-level keys. |

A host an agent needs that is not on the allow list is added only after you confirm it (`.\tools\Memory.ps1 Url -AllowHost`).
