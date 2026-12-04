<#
.SYNOPSIS
  Check or record the local OneDrive path for the team's synced SharePoint library.
.DESCRIPTION
  The library URL and any document names live in team\<CODE>\SCOPE.md (public links and
  file names only). The local synced path is stored in local\team-sync.json (gitignored).
  If the path is missing or the folder does not exist, prints AGENT: SETUP-SHAREPOINT-SYNC
  and the steps to Sync the TOP-LEVEL folder of the library (not a subfolder). Never
  asks for credentials.
  -Path <folder>  record that local path after the dev has synced (must exist).
.EXAMPLE
  .\tools\Show-TeamSync.ps1
  .\tools\Show-TeamSync.ps1 -Path 'C:\Users\you\OneDrive - Contoso\Team Library'
#>
param([string]$Path)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"

$syncStamp = Join-Kit 'local\team-sync.json'

function Write-Msg([string]$t) { Write-Output $t }

function Get-KitTeamCode {
    $cfg = Get-KitConfig
    $t = ''
    if ($cfg.Contains('team')) { $t = [string]$cfg['team'] }
    $t = $t.Trim()
    if (-not $t -or (Test-CredPlaceholder $t)) { return '' }
    return $t
}

function Test-TeamCodeSafe([string]$code) {
    return [bool]($code -match '^[A-Za-z0-9]{1,16}$')
}

function Get-ScopeSharePointInfo([string]$scopePath) {
    $info = @{ LibraryUrl = ''; RegressionFile = '' }
    if (-not (Test-Path -LiteralPath $scopePath)) { return $info }
    $text = [System.IO.File]::ReadAllText($scopePath) -replace "`r`n", "`n" -replace "`r", "`n"
    $m = [regex]::Match($text, '(?im)^##\s+SharePoint library\s*$')
    $body = $text
    if ($m.Success) {
        $start = $m.Index + $m.Length
        $rest = $text.Substring($start)
        $nxt = [regex]::Match($rest, '(?m)^##\s+')
        if ($nxt.Success) { $body = $rest.Substring(0, $nxt.Index) } else { $body = $rest }
    }
    $um = [regex]::Match($body, '(?im)library url\s*:\s*(\S.*?)\s*$', [System.Text.RegularExpressions.RegexOptions]::Multiline)
    if ($um.Success) { $info.LibraryUrl = $um.Groups[1].Value.Trim() }
    $rm = [regex]::Match($body, '(?im)regression defects file\s*:\s*(\S.*?)\s*$', [System.Text.RegularExpressions.RegexOptions]::Multiline)
    if ($rm.Success) { $info.RegressionFile = $rm.Groups[1].Value.Trim() }
    foreach ($k in @('LibraryUrl', 'RegressionFile')) {
        $v = [string]$info[$k]
        if (-not $v -or $v -match '(?i)^(none\.?|tbd|todo|<[^>]+>)$') { $info[$k] = '' }
    }
    return $info
}

function Get-TeamSyncRecord {
    if (-not (Test-Path -LiteralPath $syncStamp)) { return $null }
    try { return ([System.IO.File]::ReadAllText($syncStamp) | ConvertFrom-Json) } catch { return $null }
}

function Save-TeamSyncRecord([string]$team, [string]$folder) {
    $dir = Split-Path -Parent $syncStamp
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $when = [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz')
    $obj = [ordered]@{ team = $team; sharePointSyncPath = $folder; when = $when }
    $json = $obj | ConvertTo-Json
    [System.IO.File]::WriteAllText($syncStamp, $json)
}

function Write-SharePointSyncPrompt([string]$libraryUrl) {
    Write-Msg 'AGENT: SETUP-SHAREPOINT-SYNC'
    Write-Msg 'Walk the dev through these plain steps. Never ask for SharePoint or OneDrive credentials.'
    if ($libraryUrl) {
        Write-Msg ("1. Open the team's SharePoint library in the browser: " + $libraryUrl)
    } else {
        Write-Msg '1. Open the team''s SharePoint library in the browser. The link belongs in team\<CODE>\SCOPE.md under SharePoint library (Library URL). If it is missing, ask the kit owner or team lead to add that public library URL to the scope file (not a credential).'
    }
    Write-Msg '2. Click Sync, and sync the TOP-LEVEL folder of the library, not a subfolder.'
    Write-Msg '3. When OneDrive finishes, tell the agent the local path of that synced library folder (for example under your OneDrive folder).'
    Write-Msg '4. The agent records that path with: .\tools\Show-TeamSync.ps1 -Path ''<local folder>'' and verifies the folder exists (stored in local\team-sync.json, gitignored).'
    Write-Msg 'Remind the dev again on later chats and update checks until the synced folder is recorded and exists.'
}

$code = Get-KitTeamCode
if (-not $code -or -not (Test-TeamCodeSafe $code)) {
    Write-Msg '[Kit] SharePoint sync: set a valid team code first (see .\tools\Show-TeamScope.ps1).'
    exit 0
}

$rel = "team\$code\SCOPE.md"
$scopePath = Join-Kit $rel
$sp = Get-ScopeSharePointInfo $scopePath
$libraryUrl = [string]$sp.LibraryUrl
$regFile = [string]$sp.RegressionFile

if ($Path) {
    $folder = $Path.Trim().Trim('"').Trim("'")
    if (-not $folder) {
        Write-Msg 'AGENT: SETUP-SHAREPOINT-SYNC'
        Write-Msg 'A local path was not provided. Ask the dev for the OneDrive path of the TOP-LEVEL synced library folder. Never ask for credentials.'
        exit 0
    }
    if (-not (Test-Path -LiteralPath $folder)) {
        Write-Msg ("[Kit] That folder does not exist: $folder")
        Write-SharePointSyncPrompt $libraryUrl
        exit 0
    }
    $full = [System.IO.Path]::GetFullPath($folder)
    Save-TeamSyncRecord $code $full
    Write-Msg ("[Kit] Recorded SharePoint sync folder in local\team-sync.json: $full")
    Write-Msg 'AGENT: TEAM-SYNC-OK'
    exit 0
}

$rec = Get-TeamSyncRecord
$saved = ''
if ($rec -and $rec.PSObject.Properties['sharePointSyncPath'] -and $rec.sharePointSyncPath) {
    $saved = [string]$rec.sharePointSyncPath
}

Write-Msg ("[Kit] Team code: $code")
if ($libraryUrl) { Write-Msg ("[Kit] SharePoint library URL: $libraryUrl") }
else { Write-Msg ("[Kit] SharePoint library URL: not set in $rel (Library URL).") }

if (-not $saved) {
    Write-Msg '[Kit] SharePoint sync folder: not recorded.'
    Write-SharePointSyncPrompt $libraryUrl
    exit 0
}

if (-not (Test-Path -LiteralPath $saved)) {
    Write-Msg ("[Kit] SharePoint sync folder is missing: $saved")
    Write-SharePointSyncPrompt $libraryUrl
    exit 0
}

Write-Msg ("[Kit] SharePoint sync folder: $saved")
if ($regFile) {
    $doc = Join-Path $saved $regFile
    if (Test-Path -LiteralPath $doc) {
        Write-Msg ("[Kit] Regression defects file: $doc")
        Write-Msg 'AGENT: TEAM-SYNC-OK'
        Write-Msg 'Read team documents such as the regression defects list from that local synced folder. Do not put customer data from those files into the public repo. Ignore other teams'' folders.'
    } else {
        Write-Msg ("[Kit] Regression defects file not found at: $doc")
        Write-Msg 'AGENT: TEAM-SYNC-OK'
        Write-Msg 'The synced library folder exists, but the regression defects file named in SCOPE.md is not at that relative path. Ask the dev or team lead whether the file name in SCOPE.md needs an update. Still use the synced folder for team documents. Never ask for credentials.'
    }
} else {
    Write-Msg 'AGENT: TEAM-SYNC-OK'
    Write-Msg 'The synced library folder exists. Read team documents from there when SCOPE.md names them. Never ask for credentials.'
}
exit 0
