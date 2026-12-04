<#
.SYNOPSIS
  Check or record the local OneDrive path for the Enterprise Case Documents library sync.
.DESCRIPTION
  All teams share the TOP-LEVEL Documents library of the Enterprise Case SharePoint site.
  The public library URL lives in config\enterprise-case-documents.md (a kit-wide setting,
  not a per-team URL). Team instructions and items live in team\<CODE>\SCOPE.md and are enough
  to work from when no sync is set up. Team scope files may also name an optional subfolder or file inside that synced
  library. The local OneDrive path of the Documents library root is
  stored in local\enterprise-case-documents-sync.json (gitignored). Older
  local\team-sync.json files are still read. If the path is missing or the folder does
  not exist, prints AGENT: SETUP-SHAREPOINT-SYNC and the steps to Sync the TOP-LEVEL
  Documents library (not a team folder or subfolder). Never asks for credentials.
  -Path <folder>  record that local path after the dev has synced (must exist).
.EXAMPLE
  .\tools\Show-TeamSync.ps1
  .\tools\Show-TeamSync.ps1 -Path 'C:\Users\you\OneDrive - Contoso\Documents'
#>
param([string]$Path)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"

$syncStampNew = Join-Kit 'local\enterprise-case-documents-sync.json'
$syncStampOld = Join-Kit 'local\team-sync.json'
$kitDocsRel = 'config\enterprise-case-documents.md'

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

function Clear-Placeholder([string]$v) {
    $s = ([string]$v).Trim()
    if (-not $s -or $s -match '(?i)^(none\.?|tbd|todo|<[^>]+>)$') { return '' }
    return $s
}

function Get-LabeledValue([string]$body, [string]$label) {
    $pat = '(?im)^(?:\s*-\s*)?' + [regex]::Escape($label) + '\s*:\s*(\S.*?)\s*$'
    $m = [regex]::Match($body, $pat)
    if ($m.Success) { return (Clear-Placeholder $m.Groups[1].Value) }
    return ''
}

function Get-MarkdownSection([string]$text, [string]$heading) {
    $esc = [regex]::Escape($heading)
    $m = [regex]::Match($text, '(?im)^##\s+' + $esc + '\s*$')
    if (-not $m.Success) { return $text }
    $rest = $text.Substring($m.Index + $m.Length)
    $nxt = [regex]::Match($rest, '(?m)^##\s+')
    if ($nxt.Success) { return $rest.Substring(0, $nxt.Index) }
    return $rest
}

function Get-EnterpriseCaseLibraryUrl {
    $p = Join-Kit $kitDocsRel
    if (-not (Test-Path -LiteralPath $p)) { return '' }
    $text = [System.IO.File]::ReadAllText($p) -replace "`r`n", "`n" -replace "`r", "`n"
    return (Get-LabeledValue $text 'Library URL')
}

function Get-TeamDocsInSync([string]$scopePath) {
    $info = @{ TeamFolder = ''; RegressionFile = '' }
    if (-not (Test-Path -LiteralPath $scopePath)) { return $info }
    $text = [System.IO.File]::ReadAllText($scopePath) -replace "`r`n", "`n" -replace "`r", "`n"
    $body = Get-MarkdownSection $text 'Optional SharePoint references'
    if ($body -eq $text) { $body = Get-MarkdownSection $text 'Team documents in the Enterprise Case Documents library' }
    $tf = Get-LabeledValue $body 'Team folder'
    if (-not $tf) { $tf = Get-LabeledValue $text 'Team folder' }
    $rf = Get-LabeledValue $body 'Regression defects file'
    if (-not $rf) { $rf = Get-LabeledValue $body 'Optional richer copy of the regression list' }
    if (-not $rf) { $rf = Get-LabeledValue $text 'Regression defects file' }
    if (-not $rf) { $rf = Get-LabeledValue $text 'Optional richer copy of the regression list' }
    $info.TeamFolder = $tf
    $info.RegressionFile = $rf
    return $info
}

function Get-RecordedSyncPath {
    # Returns @{ Path = '...'; Source = 'new'|'legacy' } or $null.
    foreach ($pair in @(@($syncStampNew, 'new'), @($syncStampOld, 'legacy'))) {
        $p = $pair[0]
        $src = $pair[1]
        if (-not (Test-Path -LiteralPath $p)) { continue }
        try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { continue }
        $folder = ''
        foreach ($k in @('enterpriseCaseDocumentsPath', 'sharePointSyncPath')) {
            if ($j.PSObject.Properties[$k] -and $j.$k) { $folder = [string]$j.$k; break }
        }
        $folder = $folder.Trim()
        if ($folder) { return @{ Path = $folder; Source = $src } }
    }
    return $null
}

function Save-DocumentsSyncRecord([string]$folder) {
    $dir = Split-Path -Parent $syncStampNew
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $when = [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz')
    $obj = [ordered]@{
        kind                          = 'Enterprise Case Documents'
        enterpriseCaseDocumentsPath   = $folder
        sharePointSyncPath            = $folder
        when                          = $when
    }
    [System.IO.File]::WriteAllText($syncStampNew, ($obj | ConvertTo-Json))
}

function Write-SharePointSyncPrompt([string]$libraryUrl) {
    Write-Msg 'AGENT: SETUP-SHAREPOINT-SYNC'
    Write-Msg 'Walk the dev through these plain steps. Never ask for SharePoint or OneDrive credentials. Team instructions and items live in team\<CODE>\SCOPE.md (updated by git pull). Work from that file now; do not block on this sync if the dev is not ready.'
    if ($libraryUrl) {
        Write-Msg ("1. Open the top-level Documents library of the Enterprise Case SharePoint site in the browser: " + $libraryUrl)
    } else {
        Write-Msg '1. Open the top-level Documents library of the Enterprise Case SharePoint site in the browser. The public library URL belongs in config\enterprise-case-documents.md (a kit-wide setting, not a per-team URL). If the Library URL line is still None., ask the kit owner to add that public library link. Do not invent the URL.'
    }
    Write-Msg '2. Click Sync, and sync the TOP-LEVEL Documents library of that site, not a Pega Pioneers folder, not any other team folder, and not a subfolder.'
    Write-Msg '3. When OneDrive finishes, tell the agent the local path of that synced Documents library folder (for example under your OneDrive folder). It must be the Documents library root, not a team subfolder.'
    Write-Msg '4. The agent records that path with: .\tools\Show-TeamSync.ps1 -Path ''<local folder>'' and verifies the folder exists (stored in local\enterprise-case-documents-sync.json, gitignored; older local\team-sync.json files are still read).'
    Write-Msg 'Remind the dev again on later chats and update checks until the top-level Enterprise Case Documents folder is recorded and exists. Until then, keep using team\<CODE>\SCOPE.md alone.'
}

$libraryUrl = Get-EnterpriseCaseLibraryUrl

if ($Path) {
    $folder = $Path.Trim().Trim('"').Trim("'")
    if (-not $folder) {
        Write-Msg 'AGENT: SETUP-SHAREPOINT-SYNC'
        Write-Msg 'A local path was not provided. Ask the dev for the OneDrive path of the TOP-LEVEL synced Enterprise Case Documents library folder (not a team folder). Never ask for credentials.'
        exit 0
    }
    if (-not (Test-Path -LiteralPath $folder)) {
        Write-Msg ("[Kit] That folder does not exist: $folder")
        Write-SharePointSyncPrompt $libraryUrl
        exit 0
    }
    $full = [System.IO.Path]::GetFullPath($folder)
    Save-DocumentsSyncRecord $full
    Write-Msg ("[Kit] Recorded Enterprise Case Documents sync folder in local\enterprise-case-documents-sync.json: $full")
    Write-Msg 'AGENT: TEAM-SYNC-OK'
    exit 0
}

Write-Msg '[Kit] SharePoint sync target: top-level Documents library of the Enterprise Case SharePoint site (shared by all teams).'
if ($libraryUrl) { Write-Msg ("[Kit] Enterprise Case Documents library URL: $libraryUrl") }
else { Write-Msg ("[Kit] Enterprise Case Documents library URL: not set in $kitDocsRel (Library URL is None.). Do not invent the URL.") }

$rec = Get-RecordedSyncPath
$saved = ''
$source = ''
if ($rec) { $saved = [string]$rec.Path; $source = [string]$rec.Source }

if (-not $saved) {
    Write-Msg '[Kit] Enterprise Case Documents sync folder: not recorded.'
    Write-SharePointSyncPrompt $libraryUrl
    exit 0
}

if (-not (Test-Path -LiteralPath $saved)) {
    Write-Msg ("[Kit] Enterprise Case Documents sync folder is missing: $saved")
    Write-SharePointSyncPrompt $libraryUrl
    exit 0
}

Write-Msg ("[Kit] Enterprise Case Documents sync folder: $saved")
if ($source -eq 'legacy') {
    Write-Msg '[Kit] Note: this path was read from local\team-sync.json (older name). Confirm it is the TOP-LEVEL Enterprise Case Documents library, not a Pega Pioneers or other team folder. If it is a team folder, walk the dev through Sync of the Documents library root and re-record the path.'
}

$code = Get-KitTeamCode
$regFile = ''
$teamFolder = ''
if ($code -and (Test-TeamCodeSafe $code)) {
    $docs = Get-TeamDocsInSync (Join-Kit "team\$code\SCOPE.md")
    $teamFolder = [string]$docs.TeamFolder
    $regFile = [string]$docs.RegressionFile
    if ($teamFolder) { Write-Msg ("[Kit] Team docs folder inside the synced library: $teamFolder") }
}

if ($regFile) {
    $doc = Join-Path $saved $regFile
    if ($teamFolder -and -not (Test-Path -LiteralPath $doc)) {
        $alt = Join-Path (Join-Path $saved $teamFolder) $regFile
        if (Test-Path -LiteralPath $alt) { $doc = $alt }
    }
    if (Test-Path -LiteralPath $doc) {
        Write-Msg ("[Kit] Regression defects file: $doc")
        Write-Msg 'AGENT: TEAM-SYNC-OK'
        Write-Msg 'An optional richer copy was found in the synced library. Team instructions and list entries in team\<CODE>\SCOPE.md remain the source of truth (work from SCOPE.md even without sync). Do not put customer data from those files into the public repo.'
    } else {
        Write-Msg ("[Kit] Regression defects file not found at: $doc")
        Write-Msg 'AGENT: TEAM-SYNC-OK'
        Write-Msg 'The synced Documents library folder exists, but the optional file named in SCOPE.md was not found at that relative path. Team instructions and list entries in SCOPE.md remain enough to work from. Ask the dev or team lead only if they expected that optional file. Never ask for credentials.'
    }
} else {
    Write-Msg 'AGENT: TEAM-SYNC-OK'
    Write-Msg 'The synced Enterprise Case Documents library folder exists. Team instructions and items in team\<CODE>\SCOPE.md remain the source of truth; optional files in the library are references only. Never ask for credentials.'
}
exit 0
