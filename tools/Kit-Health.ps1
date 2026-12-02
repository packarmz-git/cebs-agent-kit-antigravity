<#
.SYNOPSIS
  Read-only kit health check: application and Pega primers, Oracle driver, a stale kitVersion in config files.
.DESCRIPTION
  Prints HEALTH: OK, or each problem with a one-line fix (exit 1). No secrets are printed.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Kit-Health.ps1
#>
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig
$hp = New-Object System.Collections.Generic.List[string]
$hi = New-Object System.Collections.Generic.List[string]
foreach ($pf in @(@('local\instructions\app-primer.instructions.md', 'app primer'), @('local\instructions\pega-primer.instructions.md', 'Pega primer'))) {
    $fp = Join-Kit $pf[0]
    if (Test-Path -LiteralPath $fp) { $hi.Add("$($pf[1]): ok ($((Get-Item -LiteralPath $fp).Length) bytes)") }
    else { $hp.Add("$($pf[1]) MISSING ($($pf[0])) - fix: tools\Build-AppPrimer.ps1") }
}
$pin = [string]$cfg.dbDriverVersion; if (-not $pin) { $pin = '19.18.0' }
$dv = Join-Kit 'local\drivers\Oracle.ManagedDataAccess.version.txt'
$dp = [string]$cfg.dbDriverPath
if ($dp) { $hi.Add("Oracle driver: config dbDriverPath $dp") }
elseif ((Test-Path -LiteralPath $dv) -and ((([System.IO.File]::ReadAllText($dv)).Trim() -split '\s+')[0] -eq $pin)) { $hi.Add("Oracle driver: $pin ok") }
elseif (Test-Path -LiteralPath (Join-Kit 'local\drivers\Oracle.ManagedDataAccess.dll')) { $hp.Add("Oracle driver is not the pinned $pin build (type-load errors in PowerShell 5.1) - fix: tools\Db-Query.ps1 -InstallDriver, then -Diagnose") }
else { $hi.Add('Oracle driver: not installed (only needed for tools\Db-Query.ps1; tools\Db-Query.ps1 -InstallDriver)') }
$ev = ''
try { $ev = [string](([System.IO.File]::ReadAllText((Join-Kit 'config.example.json')) | ConvertFrom-Json).kitVersion) } catch { }
foreach ($cn in @('config.json', 'local\config.json')) {
    $cp = Join-Kit $cn
    if (-not (Test-Path -LiteralPath $cp)) { continue }
    try {
        $cj = [System.IO.File]::ReadAllText($cp) | ConvertFrom-Json
        if ($cj.PSObject.Properties['kitVersion'] -and [string]$cj.kitVersion -ne $ev) {
            $hi.Add("note: $cn has a stale kitVersion $($cj.kitVersion) - ignored (the kit version is $ev, from config.example.json); delete that line")
        }
    } catch { $hp.Add("$cn is not valid JSON - fix it (tools read the defaults meanwhile)") }
}
Write-Output "Kit health (kit $ev):"
foreach ($l in $hi) { Write-Output "  $l" }
if ($hp.Count) { foreach ($l in $hp) { Write-Output "  PROBLEM: $l" }; Write-Output "HEALTH: $($hp.Count) problem(s)"; exit 1 }
Write-Output 'HEALTH: OK'
exit 0
