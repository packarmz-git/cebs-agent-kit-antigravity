<#
.SYNOPSIS
  Check or record the local OneDrive path of the TEAM SharePoint folder that holds the PPM docs.
.DESCRIPTION
  PPM docs (human code review, test case file, manual steps, L6 test attestation) are filed in the team's
  own SharePoint folder, for example "Enterprise Case - Pega Pioneers", inside the subfolder
  "PPM - TC + CR". The dev syncs that team library or folder with OneDrive ("Sync" in SharePoint). This tool
  records the LOCAL synced folder that CONTAINS "PPM - TC + CR" in local\team-ppm-folder.json (gitignored).
  It is separate from the kit-wide Enterprise Case Documents sync (Show-TeamSync.ps1).
  If the path is missing or the folder no longer has "PPM - TC + CR", it prints AGENT: SETUP-TEAM-PPM-FOLDER with
  the steps. If the dev passes the "PPM - TC + CR" folder itself, its parent is recorded. Never asks for credentials
  and never invents a URL.
  -Path <folder>  record that local path (must exist and contain "PPM - TC + CR").
.EXAMPLE
  .\tools\Show-TeamPpmFolder.ps1
  .\tools\Show-TeamPpmFolder.ps1 -Path 'C:\Users\you\OneDrive - Contoso\Enterprise Case - Pega Pioneers'
#>
param([string]$Path)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
. "$PSScriptRoot\_Ppm.ps1"

function Write-Msg([string]$t) { Write-Output $t }

function Write-PpmFolderPrompt {
    Write-Msg 'AGENT: SETUP-TEAM-PPM-FOLDER'
    Write-Msg 'Walk the dev through these plain steps. Never ask for SharePoint or OneDrive credentials. Do not invent a URL; the dev opens their own team site. Do not block other work if the dev is not ready: story docs can be filed later with /file-ppm-docs.'
    Write-Msg '1. In the browser, open your team''s SharePoint folder (for example "Enterprise Case - Pega Pioneers") and click Sync, so OneDrive keeps it on this PC. If you already sync it, skip this.'
    Write-Msg '2. Tell the agent the local path of that synced team folder. It is the folder that contains "PPM - TC + CR" (with the PI folders such as "PP CY25 PI 05" inside that).'
    Write-Msg '3. The agent records it with: .\tools\Show-TeamPpmFolder.ps1 -Path ''<local folder>'' (stored in local\team-ppm-folder.json, gitignored) and checks that "PPM - TC + CR" is inside.'
    Write-Msg 'Remind the dev on later chats until this is recorded. This is your team''s folder, separate from the kit-wide Enterprise Case Documents sync.'
}

if ($Path) {
    $folder = $Path.Trim().Trim('"').Trim("'")
    if (-not $folder -or -not (Test-Path -LiteralPath $folder -PathType Container)) {
        Write-Msg ('[Kit] That folder does not exist: ' + $folder)
        Write-PpmFolderPrompt
        exit 0
    }
    $full = [System.IO.Path]::GetFullPath($folder).TrimEnd('\', '/')
    if ((Split-Path -Leaf $full).Equals($script:PpmRootName, [System.StringComparison]::OrdinalIgnoreCase)) {
        $full = Split-Path -Parent $full
        Write-Msg ('[Kit] You gave the "' + $script:PpmRootName + '" folder itself; recording its parent: ' + $full)
    }
    $root = Get-PpmRoot $full
    if (-not $root) {
        Write-Msg ('[Kit] "' + $script:PpmRootName + '" was not found inside: ' + $full)
        $subs = @(Get-ChildItem -LiteralPath $full -Directory -ErrorAction SilentlyContinue | Select-Object -First 12 | ForEach-Object { $_.Name })
        if ($subs.Count) { Write-Msg ('[Kit] Folders found there: ' + ($subs -join ', ')) }
        Write-Msg '[Kit] Nothing was recorded. Ask the dev for the synced team folder that contains "PPM - TC + CR" (it may still be syncing).'
        Write-PpmFolderPrompt
        exit 0
    }
    $dir = Join-Kit 'local'
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $obj = [ordered]@{ kind = 'Team PPM folder'; teamFolder = $full; when = ([DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz')) }
    [System.IO.File]::WriteAllText((Get-PpmRecordPath), ($obj | ConvertTo-Json))
    Write-Msg ('[Kit] Recorded the team PPM folder in local\team-ppm-folder.json: ' + $full)
    Write-Msg 'AGENT: TEAM-PPM-FOLDER-OK'
    exit 0
}

$saved = Get-RecordedPpmFolder
if (-not $saved) {
    Write-Msg '[Kit] Team PPM folder: not recorded.'
    Write-PpmFolderPrompt
    exit 0
}
if (-not (Test-Path -LiteralPath $saved -PathType Container)) {
    Write-Msg ('[Kit] Team PPM folder is missing: ' + $saved)
    Write-PpmFolderPrompt
    exit 0
}
$root = Get-PpmRoot $saved
if (-not $root) {
    Write-Msg ('[Kit] The recorded team folder no longer contains "' + $script:PpmRootName + '": ' + $saved)
    Write-PpmFolderPrompt
    exit 0
}
$team = Get-PpmTeamCode
Write-Msg ('[Kit] Team PPM folder: ' + $saved)
Write-Msg ('[Kit] PPM root: ' + $root)
$pis = @(Get-PpmPiFolders $root $team)
if ($pis.Count) { Write-Msg ('[Kit] PI folders for team ' + $team + ': ' + ((@($pis | ForEach-Object { $_.Name })) -join ', ')) }
else { Write-Msg ('[Kit] No PI folders named like "' + $team + ' CYyy PI nn" found yet.') }
Write-Msg 'AGENT: TEAM-PPM-FOLDER-OK'
exit 0
