<#
.SYNOPSIS
  CEBS Agent Kit module (1.1.18; 1.1.21 named arguments pass through, Get-DtTestErrors): import once per agent terminal, then call kit scripts as functions
  without spawning a new powershell.exe for every call (isolated runspace so script `exit` cannot kill the host).
.EXAMPLE
  Import-Module .\tools\CebsKit.psm1 -Force
  Invoke-CebsMemory List
  Invoke-CebsTool Agent-Status Health
  Invoke-CebsDbQuery -Sql 'select 1 from dual' -Env L1
  Get-DtTestErrors -Env L3 -CaseId S-12345
.NOTES
  Fallback when the module is not loaded: powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\<Name>.ps1 ...
  Auto-approve rules cover the -File form; prefer the module in an already-open terminal.
#>
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
$script:CebsKitRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).ProviderPath
$script:CebsTools = $PSScriptRoot

function Get-CebsKitRoot { return $script:CebsKitRoot }

function ConvertTo-CebsArgs {
    # 1.1.21: '-Name value' / '-Switch' tokens -> named hashtable + positional list. Array splatting passes '-Env' as a plain
    # string (positional), so named parameters never reached the script before; a hashtable splat binds them by name.
    param([object[]]$Tokens)
    $named = @{}; $pos = New-Object System.Collections.Generic.List[object]
    $t = @($Tokens); $i = 0
    while ($i -lt $t.Count) {
        $a = $t[$i]
        if ($a -is [string] -and $a -match '^-([A-Za-z][A-Za-z0-9_]*):?$') {
            $n = $Matches[1]
            $nx = $null; $hasNext = ($i + 1 -lt $t.Count)
            if ($hasNext) { $nx = $t[$i + 1] }
            if ($hasNext -and -not ($nx -is [string] -and $nx -match '^-[A-Za-z][A-Za-z0-9_]*:?$')) { $named[$n] = $nx; $i += 2; continue }
            $named[$n] = $true; $i++; continue
        }
        $pos.Add($a); $i++
    }
    return @{ named = $named; pos = $pos.ToArray() }
}

function Invoke-CebsTool {
    <#
    .SYNOPSIS
      Run tools\<Name>.ps1 in an isolated runspace (same process; script exit cannot kill this terminal).
      Usage: Invoke-CebsTool <Name> [-Param value ...] (named and positional arguments are passed through).
    #>
    if (-not $args.Count) { throw 'Usage: Invoke-CebsTool <Name> [arguments]' }
    $Name = [string]$args[0]
    $ArgumentList = @(); if ($args.Count -gt 1) { $ArgumentList = @($args[1..($args.Count - 1)]) }
    $n = $Name -replace '\.ps1$', ''
    $path = Join-Path $script:CebsTools ($n + '.ps1')
    if (-not (Test-Path -LiteralPath $path)) { throw "Unknown kit script: $n (expected $path)" }
    $ca = ConvertTo-CebsArgs $ArgumentList
    $rs = [runspacefactory]::CreateRunspace()
    $ps = $null
    try {
        $rs.Open()
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        # Set location to kit root so relative paths in scripts resolve
        [void]$ps.AddScript('Set-Location -LiteralPath $args[0]').AddArgument($script:CebsKitRoot)
        [void]$ps.Invoke(); $ps.Commands.Clear()
        $sb = {
            param($Path, $Pos, $Named)
            $ErrorActionPreference = 'Continue'
            $p = @($Pos); $h = $Named
            & $Path @p @h 2>&1
        }
        [void]$ps.AddScript($sb).AddArgument($path).AddArgument(@($ca.pos)).AddArgument($ca.named)
        $result = $ps.Invoke()
        foreach ($e in @($ps.Streams.Error)) { Write-Error $e }
        foreach ($o in @($result)) { Write-Output $o }
        if ($ps.HadErrors -and -not $result) { return }
    } finally {
        if ($ps) { $ps.Dispose() }
        if ($rs -and $rs.RunspaceStateInfo.State -ne 'Closed') { $rs.Close() }
        if ($rs) { $rs.Dispose() }
    }
}

function Get-DtTestErrors {
    <#
    .SYNOPSIS
      1.1.21: Dynatrace check for the last test run (tools\Dynatrace.ps1 Check): problems, ERROR/WARN logs and events on the
      target host in the test window; prints a short analysis and writes <item>\dynatrace\dt-*.md + .json. Read-only, L1-L6.
    .EXAMPLE
      Get-DtTestErrors -Env L3 -CaseId S-12345 -Item B-1234567
      Get-DtTestErrors -Env L1 -Start '2026-11-11 10:00' -End '2026-11-11 10:20' -HostName pegal1app01
      Get-DtTestErrors -Summarize work\...\dynatrace\dt-...-rows.csv -Env L3 -CaseId S-12345   (1.1.22: rows saved from the browser fallback)
    #>
    param(
        [ValidateSet('', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')][string]$Env = '',
        [string]$Start = '', [string]$End = '', [int]$Since = 0, [int]$PadMin = 2,
        [Alias('Machine', 'Server')][string]$HostName = '', [string]$CaseId = '', [string[]]$Correlation = @(),
        [Alias('Story', 'Id')][string]$Item = '', [int]$MaxItems = 200, [switch]$NoEvents,
        [Alias('InputFile')][string]$Summarize = ''
    )
    $a = @('Dynatrace', 'Check'); if ($Summarize) { $a = @('Dynatrace', 'Summarize', '-InputFile', $Summarize) }
    foreach ($k in $PSBoundParameters.Keys) { if ($k -eq 'Summarize') { continue }; $v = $PSBoundParameters[$k]; if ($v -is [switch]) { if ($v.IsPresent) { $a += "-$k" } } else { $a += "-$k"; $a += , $v } }
    Invoke-CebsTool @a
}

function Invoke-CebsMemory { Invoke-CebsTool Memory @args }
function Invoke-CebsPipeline { Invoke-CebsTool Pipeline @args }
function Invoke-CebsV1 { Invoke-CebsTool V1 @args }
function Invoke-CebsAgentStatus { Invoke-CebsTool Agent-Status @args }
function Invoke-CebsExportRules { Invoke-CebsTool Export-Rules @args }
function Invoke-CebsDbQuery { Invoke-CebsTool Db-Query @args }
function Invoke-CebsSearchKB { Invoke-CebsTool Search-KB @args }
function Invoke-CebsOctane { Invoke-CebsTool Octane @args }
function Invoke-CebsApiSpec { Invoke-CebsTool Api-Spec @args }
function Invoke-CebsNewApiCase { Invoke-CebsTool New-ApiCase @args }
function Invoke-CebsApiCase { Invoke-CebsTool Api-Case @args }
function Invoke-CebsDynatrace { Invoke-CebsTool Dynatrace @args }

Export-ModuleMember -Function @(
    'Get-CebsKitRoot', 'Invoke-CebsTool',
    'Invoke-CebsMemory', 'Invoke-CebsPipeline', 'Invoke-CebsV1', 'Invoke-CebsAgentStatus',
    'Invoke-CebsExportRules', 'Invoke-CebsDbQuery', 'Invoke-CebsSearchKB',
    'Invoke-CebsOctane', 'Invoke-CebsApiSpec', 'Invoke-CebsNewApiCase', 'Invoke-CebsApiCase',
    'Invoke-CebsDynatrace', 'Get-DtTestErrors'
)
