<#
.SYNOPSIS
  List or record pending 'Actions for agents' from CHANGES.md after a kit version change.
.DESCRIPTION
  Compares the last-applied kit version in local\applied-version (gitignored) with the current
  version in config.example.json (kitVersion). Prints every Actions for agents item from
  CHANGES.md for each version in between, in order, starting at 1.1.33 (the oldest release
  that has actions). If local\applied-version is missing, catch-up starts at 1.1.33. The
  agent carries out the steps (ask the dev for anything that needs a human; never put
  secrets in chat), gives the dev one combined summary, then runs this script with
  -MarkApplied. This script does not run the steps itself and does not print secrets.
  -Check       same as the default: print pending actions; do not change the stamp.
  -MarkApplied record the current kit version as applied (after the agent has done the steps).
.EXAMPLE
  .\tools\Apply-KitActions.ps1
  .\tools\Apply-KitActions.ps1 -Check
  .\tools\Apply-KitActions.ps1 -MarkApplied
#>
param([switch]$Check, [switch]$MarkApplied)
$ErrorActionPreference = 'Stop'

# Oldest release that has (or may have) an Actions for agents section. Earlier versions have none.
$script:FirstTracked = '1.1.33'

$kit = Split-Path -Parent $PSScriptRoot
$changesPath = Join-Path $kit 'CHANGES.md'
$examplePath = Join-Path $kit 'config.example.json'
$stampPath = Join-Path $kit 'local\applied-version'

function Write-Msg([string]$t) { Write-Output $t }

function Get-KitPackageVersion {
    if (-not (Test-Path -LiteralPath $examplePath)) { throw 'config.example.json is missing; cannot read kitVersion.' }
    $j = [System.IO.File]::ReadAllText($examplePath) | ConvertFrom-Json
    $v = [string]$j.kitVersion
    if (-not $v) { throw 'config.example.json kitVersion is empty.' }
    return $v.Trim()
}

function ConvertTo-KitVersionParts([string]$v) {
    $m = [regex]::Match(([string]$v).Trim(), '^(\d+)\.(\d+)\.(\d+)$')
    if (-not $m.Success) { return $null }
    return ,@([int]$m.Groups[1].Value, [int]$m.Groups[2].Value, [int]$m.Groups[3].Value)
}

function Compare-KitVersion([string]$a, [string]$b) {
    $pa = ConvertTo-KitVersionParts $a
    $pb = ConvertTo-KitVersionParts $b
    if ($null -eq $pa -or $null -eq $pb) { throw "Bad kit version '$a' or '$b' (expected N.N.N)." }
    for ($i = 0; $i -lt 3; $i++) {
        if ($pa[$i] -lt $pb[$i]) { return -1 }
        if ($pa[$i] -gt $pb[$i]) { return 1 }
    }
    return 0
}

function Get-AppliedKitVersion {
    if (-not (Test-Path -LiteralPath $stampPath)) { return '' }
    $raw = [System.IO.File]::ReadAllText($stampPath)
    if ($raw -match '(?m)^version\s*=\s*(\d+\.\d+\.\d+)\s*$') { return $Matches[1] }
    $t = $raw.Trim()
    if ($t -match '^(\d+\.\d+\.\d+)$') { return $Matches[1] }
    return ''
}

function Save-AppliedKitVersion([string]$version) {
    $dir = Split-Path -Parent $stampPath
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $when = [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz')
    $txt = "version=$version`r`nwhen=$when`r`n"
    [System.IO.File]::WriteAllText($stampPath, $txt)
}

function Get-ChangesActionMap {
    # Returns an ordered hashtable: version -> string[] of action texts (empty array = explicit None).
    if (-not (Test-Path -LiteralPath $changesPath)) { throw 'CHANGES.md is missing.' }
    $text = [System.IO.File]::ReadAllText($changesPath) -replace "`r`n", "`n" -replace "`r", "`n"
    $map = [ordered]@{}
    $found = [regex]::Matches($text, '(?m)^##\s+(\d+\.\d+\.\d+)\s*$')
    for ($i = 0; $i -lt $found.Count; $i++) {
        $ver = $found[$i].Groups[1].Value
        $start = $found[$i].Index + $found[$i].Length
        $end = $text.Length
        if ($i + 1 -lt $found.Count) { $end = $found[$i + 1].Index }
        $body = $text.Substring($start, $end - $start)
        $am = [regex]::Match($body, '(?im)^###\s+Actions for agents\s*$')
        if (-not $am.Success) { continue }
        $after = $body.Substring($am.Index + $am.Length)
        $lines = $after -split "`n"
        $items = New-Object System.Collections.Generic.List[string]
        $curText = ''
        $saw = $false
        $isNone = $false
        foreach ($ln in $lines) {
            $line = $ln.TrimEnd()
            if (-not $line.Trim()) { continue }
            if ($line.Trim() -match '^#{2,3}\s+') { break }
            if (-not $saw -and $line.Trim() -match '(?i)^(\(?none\)?|no actions)\.?$') { $isNone = $true; break }
            $nm = [regex]::Match($line, '^\s*\d+[\.\)]\s+(.*)$')
            if ($nm.Success) {
                if ($curText) { $items.Add($curText) }
                $curText = $nm.Groups[1].Value.Trim()
                $saw = $true
            } elseif ($curText) {
                $curText = $curText + ' ' + $line.Trim()
                $saw = $true
            }
        }
        if ($curText) { $items.Add($curText) }
        if ($isNone) { $map[$ver] = [string[]]@() }
        else { $map[$ver] = [string[]]@($items) }
    }
    return $map
}

function Get-PendingVersions([string]$applied, [string]$current, $map) {
    $pending = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    foreach ($ver in @($map.Keys)) {
        $seen[$ver] = $true
        if ((Compare-KitVersion $ver $script:FirstTracked) -lt 0) { continue }
        if ((Compare-KitVersion $ver $current) -gt 0) { continue }
        if ($applied -and (Compare-KitVersion $ver $applied) -le 0) { continue }
        $pending.Add($ver)
    }
    if (-not $seen.ContainsKey($current) -and (Compare-KitVersion $current $script:FirstTracked) -ge 0) {
        if (-not $applied -or (Compare-KitVersion $current $applied) -gt 0) { $pending.Add($current) }
    }
    $arr = @($pending)
    for ($i = 0; $i -lt $arr.Count; $i++) {
        for ($j = $i + 1; $j -lt $arr.Count; $j++) {
            if ((Compare-KitVersion $arr[$i] $arr[$j]) -gt 0) {
                $tmp = $arr[$i]; $arr[$i] = $arr[$j]; $arr[$j] = $tmp
            }
        }
    }
    return $arr
}

$current = Get-KitPackageVersion
$applied = Get-AppliedKitVersion
$map = Get-ChangesActionMap

if ($MarkApplied) {
    if ($applied -eq $current) {
        Write-Msg "[Kit] Already recorded as applied: $current ($stampPath)"
        Write-Msg 'AGENT: ACTIONS-NONE'
        exit 0
    }
    Save-AppliedKitVersion $current
    Write-Msg "[Kit] Recorded applied version $current in local\applied-version."
    Write-Msg 'AGENT: ACTIONS-RECORDED'
    exit 0
}

Write-Msg ("[Kit] Current version: $current")
if ($applied) { Write-Msg ("[Kit] Last applied: $applied") }
else { Write-Msg ("[Kit] Last applied: none (catch-up starts at $script:FirstTracked)") }

$pending = @(Get-PendingVersions $applied $current $map)
$actionCount = 0
if ($pending.Count) {
    Write-Msg ("[Kit] Catch-up versions: " + ($pending -join ', '))
} else {
    Write-Msg '[Kit] No versions to catch up.'
}
foreach ($ver in $pending) {
    $items = @()
    if ($map.Keys -contains $ver) { $items = @($map[$ver]) }
    if ($items.Count -eq 0) {
        Write-Msg ("[Kit] $ver : none")
        continue
    }
    Write-Msg ''
    Write-Msg ("## $ver - Actions for agents")
    $n = 1
    foreach ($it in $items) {
        Write-Msg ("$n. $it")
        $n++; $actionCount++
    }
}

if ($actionCount -eq 0) {
    Write-Msg 'AGENT: ACTIONS-NONE'
    if (-not $applied -or (Compare-KitVersion $applied $current) -lt 0) {
        Write-Msg 'No steps to carry out for the pending version(s). You may record the current version with: .\tools\Apply-KitActions.ps1 -MarkApplied'
    }
    exit 0
}

Write-Msg ''
Write-Msg 'AGENT: APPLY-ACTIONS'
Write-Msg 'Carry out every step above, in version order (devs often pull many versions at once; do not skip a version). Ask the dev for any step that needs a human (a new password or token). Never put secrets in chat. Actions are idempotent; do not do anything irreversible without asking first. When finished, give the dev one combined summary of what you did for all listed versions, then run: .\tools\Apply-KitActions.ps1 -MarkApplied'
exit 0
