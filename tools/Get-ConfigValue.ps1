<#
.SYNOPSIS
  Write one value from config.json to the pipeline so the agent can use it (for example to sign in).
.DESCRIPTION
  -Path is a dotted field, such as pegaLogin.username, pegaLogin.password, versionOne.token,
  environments.L1.db.password or cebsApi.clientSecret.
  Success: only the raw value is written (no label) and the script exits 0. Blanks and <CAPS>
  placeholders count as unset (exit 3): "UNSET: config.json <path>" and no value. -Check prints
  SET or UNSET without the value. The value is never written to a file. The agent must not echo
  it in chat replies, logs, GEMINI.md or any other file. If the value is unset or a login is
  rejected, tell the user the exact config.json field to fix.
.EXAMPLE
  .\tools\Get-ConfigValue.ps1 -Path pegaLogin.username
  .\tools\Get-ConfigValue.ps1 -Check -Path pegaLogin.password
#>
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [switch]$Check
)
. "$PSScriptRoot\_Common.ps1"

if ($Path -notmatch '^[A-Za-z][A-Za-z0-9]*(\.[A-Za-z][A-Za-z0-9]*)+$') {
    Write-Output 'Get-ConfigValue: -Path must be a dotted config.json field (for example pegaLogin.password).'
    exit 2
}
if (-not (Get-KitUserConfigFile) -and -not (Get-LegacyCredentialFile)) {
    Write-Output ("MISSING: config.json is not present. Get your config.json from Marshal Packard (with {0} set) and save it in the kit folder." -f $Path)
    exit 3
}

function Get-ByPath($obj, [string]$dotted) {
    $cur = $obj
    foreach ($part in ($dotted -split '\.')) {
        if ($null -eq $cur) { return $null }
        if ($cur -is [System.Collections.IDictionary]) {
            if (-not $cur.Contains($part)) { return $null }
            $cur = $cur[$part]
        } elseif ($cur.PSObject.Properties[$part]) {
            $cur = $cur.PSObject.Properties[$part].Value
        } else {
            return $null
        }
    }
    return $cur
}

$cf = $null
try { $cf = Read-KitCredentials } catch {
    Write-Output $_.Exception.Message
    exit 3
}
if ($null -eq $cf) {
    Write-Output ("UNSET: config.json {0}" -f $Path)
    exit 3
}
$raw = Get-ByPath $cf $Path
if ($null -eq $raw) {
    Write-Output ("UNSET: config.json {0}" -f $Path)
    exit 3
}
if ($raw -is [System.Collections.IDictionary] -or ($raw -is [System.Management.Automation.PSObject] -and -not ($raw -is [string]))) {
    Write-Output ("Get-ConfigValue: {0} is a section, not a single value. Use a fuller path (for example {0}.password)." -f $Path)
    exit 2
}
$s = [string]$raw
if (Test-CredPlaceholder $s) {
    Write-Output ("UNSET: config.json {0}" -f $Path)
    exit 3
}
if ($Check) {
    Write-Output ("SET: config.json {0}" -f $Path)
    exit 0
}
Write-Output $s.Trim()
exit 0
