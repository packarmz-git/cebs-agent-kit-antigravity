<#
.SYNOPSIS
  Resolve this clone's team code and report the team scope file to read.
.DESCRIPTION
  Reads kit config team (non-secret; default PP). If it is missing or not a valid
  folder code, prints AGENT: ASK-TEAM-CODE. Otherwise prints team\<CODE>\SCOPE.md
  and tells the agent to read only that file, ignoring every other folder under team\.
  Compares a SHA256 stamp in local\last-team-scope (gitignored) so the agent can
  summarize new or changed items, then record the read with -MarkRead.
.EXAMPLE
  .\tools\Show-TeamScope.ps1
  .\tools\Show-TeamScope.ps1 -MarkRead
#>
param([switch]$MarkRead)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"

$stampPath = Join-Kit 'local\last-team-scope'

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

function Get-FileSha256([string]$path) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $fs = [System.IO.File]::OpenRead($path)
        try {
            $hash = $sha.ComputeHash($fs)
            return (([BitConverter]::ToString($hash)) -replace '-', '').ToLowerInvariant()
        } finally { $fs.Dispose() }
    } finally { $sha.Dispose() }
}

function Get-LastScopeStamp {
    if (-not (Test-Path -LiteralPath $stampPath)) { return $null }
    try {
        $raw = [System.IO.File]::ReadAllText($stampPath)
        $team = ''
        $hash = ''
        if ($raw -match '(?m)^team=(.+)$') { $team = $Matches[1].Trim() }
        if ($raw -match '(?m)^hash=(.+)$') { $hash = $Matches[1].Trim() }
        return @{ Team = $team; Hash = $hash }
    } catch { return $null }
}

function Save-LastScopeStamp([string]$team, [string]$hash, [string]$rel) {
    $dir = Split-Path -Parent $stampPath
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $when = [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz')
    $txt = "team=$team`r`nhash=$hash`r`npath=$rel`r`nwhen=$when`r`n"
    [System.IO.File]::WriteAllText($stampPath, $txt)
}

function Get-OtherTeamCodes([string]$mine) {
    $root = Join-Kit 'team'
    if (-not (Test-Path -LiteralPath $root)) { return @() }
    $others = New-Object System.Collections.Generic.List[string]
    foreach ($d in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
        if (-not $d.Name) { continue }
        if ($d.Name.Equals($mine, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        $others.Add($d.Name)
    }
    return @($others)
}

$code = Get-KitTeamCode
if (-not $code) {
    Write-Msg '[Kit] Team code: missing'
    Write-Msg 'AGENT: ASK-TEAM-CODE'
    Write-Msg 'Tell the dev to get an updated config.json from Marshal Packard with team set (config.json team, their team code; not a secret). Never contact Marshal yourself. Do not guess. Then re-run .\tools\Show-TeamScope.ps1. Do not read any file under team\ until the code is set.'
    exit 0
}
if (-not (Test-TeamCodeSafe $code)) {
    Write-Msg ("[Kit] Team code is not a valid folder code: $code")
    Write-Msg 'AGENT: ASK-TEAM-CODE'
    Write-Msg 'Tell the dev to get an updated config.json from Marshal Packard with team set to a letters-and-digits code (config.json team, for example PP). Never contact Marshal yourself. Then re-run .\tools\Show-TeamScope.ps1. Do not read any file under team\ until the code is valid.'
    exit 0
}

$rel = "team\$code\SCOPE.md"
$scopePath = Join-Kit $rel
Write-Msg ("[Kit] Team code: $code")
Write-Msg ("[Kit] Scope file: $rel")

$others = @(Get-OtherTeamCodes $code)
if ($others.Count) {
    Write-Msg ("[Kit] Other team folders (ignore): " + ($others -join ', '))
}

if (-not (Test-Path -LiteralPath $scopePath)) {
    Write-Msg 'AGENT: TEAM-SCOPE-MISSING'
    Write-Msg ("team\$code\SCOPE.md is missing. Ask the dev (or the kit owner) to add it from templates\team-scope.template.md. Do not read another team's folder.")
    exit 0
}

if ($MarkRead) {
    $hash = Get-FileSha256 $scopePath
    Save-LastScopeStamp $code $hash $rel
    Write-Msg "[Kit] Recorded last-read scope hash in local\last-team-scope."
    Write-Msg 'AGENT: SCOPE-RECORDED'
    exit 0
}

$hash = Get-FileSha256 $scopePath
$prev = Get-LastScopeStamp
$changed = $true
if ($prev -and ([string]$prev.Team -eq $code) -and ([string]$prev.Hash -eq $hash)) { $changed = $false }

if ($changed) {
    Write-Msg 'AGENT: SCOPE-CHANGED'
    Write-Msg 'Read ONLY this team scope file (and no other folder under team\). Summarize new or changed items for the dev (announcements, regression defects, focus items, instructions, notes). This repo is public: do not add customer data or internal detail to the file or to chat. This file is the source of team instructions; SharePoint links are optional references only. Work from it even if SharePoint sync is not set up. Then run: .\tools\Show-TeamScope.ps1 -MarkRead'
} else {
    Write-Msg 'AGENT: SCOPE-UNCHANGED'
    Write-Msg 'The team scope file has not changed since you last recorded it. You do not need to re-summarize it unless the dev asks. Still ignore every other folder under team\.'
}
exit 0
