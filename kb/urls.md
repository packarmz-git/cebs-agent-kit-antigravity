# CEBS URLs and API notes (no credentials here - ever)

## VersionOne
- Base: https://www19.v1host.com/FedEx/   (config.json `v1BaseUrl`)
- REST (XML): https://www19.v1host.com/FedEx/rest-1.v1/Data/Story?where=Number='B-1234567'&sel=Number,Name,Description,Custom_AcceptanceCriteriaBacklogItem,Status.Name,Timebox.Name
- Story / Defect AC field: `Custom_AcceptanceCriteriaBacklogItem`
- Epic / portfolio AC field: `Custom_AcceptanceCriteriaPortfolioItem`
- Field discovery (fast; meta.v1 is slow): https://www19.v1host.com/FedEx/rest-1.v1/Data/AttributeDefinition?where=AssetType.Name='Story'&sel=Name&find=Accept&findin=Name
- Timebox (sprint) name format: `CEBS - CY26 - PI.05.01`
- Personal access token: V1 -> avatar -> Applications (assumed location - confirm on first use). Stored ONLY as the user env var V1_TOKEN (tools\Setup-Tokens.ps1).
- Item page: https://www19.v1host.com/FedEx/assetdetail.v1?oid=Story:<oid>

## Pega (dev / test only - never Prod)
- Per environment (L1-L6), asked once and saved on your PC (1.1.14; nothing hardcoded): `tools\Memory.ps1 Pega-Url -Env <L?>` -> local\config.json `pegaUrls`
- Rule export: <env Pega URL up to /prweb>/app/<pegaApp>/?pyActivity=%40baseclass.ExportRuleXMLBatch&RuleList=<url-encoded Class|Name|RuleClass lines>
- Export-Rules builds that URL from any saved shape (`https://host:port`, `/prweb`, `/PRWeb/`, `/prweb/app/<alias>/...`,
  `/prweb/PRServlet`, `/prweb/PRAuth/...`, with query / hash): origin + `/prweb/app/<alias>/?pyActivity=...`; the alias is
  `-App`, else the one in the saved URL, else `pegaApp`. Fallback form (`exportUrlForm: "servlet"`): `<origin>/prweb/PRServlet?pyActivity=...`.

## ALM Octane (read-only lookups; untested until live access)
- Base: https://almoctane-ams.saas.microfocus.com   (config.json `octane.baseUrl`)
- Shared space 642011, workspace 6006 (`octane.sharedSpaceId`, `octane.workspaceId`): UI https://almoctane-ams.saas.microfocus.com/ui/?&p=642011/6006
- API key (client ID + secret): user env vars OCTANE_CLIENT_ID / OCTANE_CLIENT_SECRET only (tools\Setup-Tokens.ps1 -Name OCTANE). Lookups: tools\Octane.ps1.

## Other sites
- Registry of team URLs (Pega L1/L3/L6, Grafana, Jenkins, Swagger, ...): memory\shared\urls.json via tools\Memory.ps1 Url. Shared ones are appended below with -Share.

## Dynatrace
- Environment (non-prod): NPE-FEC-FullStack https://luh09093.apps.dynatrace.com (config `dtBaseUrl`; 3rd-gen platform, Grail logs; Logs app /ui/apps/dynatrace.logs/, Notebooks /ui/apps/dynatrace.notebooks/). Classic API host: https://luh09093.live.dynatrace.com. Per env override: URL list 'Dynatrace L1'..'Dynatrace L6'.
- Credentials (personal access tokens are disabled for now): classic DT_TOKEN (entities.read, problems.read, logs.read, events.read), platform DT_PLATFORM_TOKEN or OAuth client DT_CLIENT_ID + DT_CLIENT_SECRET (storage:logs:read, storage:events:read, storage:buckets:read) via tools\Setup-Tokens.ps1 -Name DT | DTPLATFORM | DTOAUTH. None -> browser fallback.
- Hosts per env (Dynatrace host names of the app servers): local\config.json `dtHosts` (not known yet - default is the Pega URL host).
- Test check: tools\Dynatrace.ps1 Check / `Get-DtTestErrors` (skill dynatrace-test-check).
