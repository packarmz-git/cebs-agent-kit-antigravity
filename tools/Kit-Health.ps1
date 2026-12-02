<#
.SYNOPSIS
  Read-only kit health and setup check: primers, Oracle driver, credentials, Pega login, Playwright MCP.
.DESCRIPTION
  Default: prints primer / driver health, then a setup/credentials report (no secret values).
  -Config   setup and credentials only (fast; run this at the start of a conversation).

  Exit 0 when everything required is present (HEALTH: OK / SETUP: OK). Exit 1 if something
  is missing or broken; each PROBLEM / MISSING line names the fix. Agents must not invent,
  guess or type credentials; they ask the user to run the named command or fill the named field.
.EXAMPLE
  .\tools\Kit-Health.ps1
  .\tools\Kit-Health.ps1 -Config
#>
param([switch]$Config)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig
$hp = New-Object System.Collections.Generic.List[string]
$hi = New-Object System.Collections.Generic.List[string]
$miss = New-Object System.Collections.Generic.List[string]
$ok = New-Object System.Collections.Generic.List[string]
$opt = New-Object System.Collections.Generic.List[string]

function Add-Missing([string]$s) { $miss.Add($s) }
function Add-Ok([string]$s) { $ok.Add($s) }
function Add-Opt([string]$s) { $opt.Add($s) }

function Test-PlaywrightInstalled {
    $node = Get-Command node -ErrorAction SilentlyContinue
    $npx = Get-Command npx -ErrorAction SilentlyContinue
    if (-not $node -or -not $npx) { return @{ ok = $false; why = 'Node.js 18+ with npx is not on PATH. Install Node.js, then run .\tools\Enable-PlaywrightMcp.ps1 -Install' } }
    $h = $env:USERPROFILE; if (-not $h) { $h = $HOME }
    $cands = @()
    if ($h) { $cands += (Join-Path $h '.gemini\antigravity\mcp_config.json'); $cands += (Join-Path $h '.gemini\config\mcp_config.json') }
    $cands += (Join-Kit '.agent\mcp_config.json'); $cands += (Join-Kit '.agents\mcp_config.json')
    $found = $false
    foreach ($c in $cands) {
        if (-not (Test-Path -LiteralPath $c)) { continue }
        try {
            $j = [System.IO.File]::ReadAllText($c) | ConvertFrom-Json
            if ($j -and $j.PSObject.Properties['mcpServers'] -and $j.mcpServers.PSObject.Properties['playwright']) { $found = $true; break }
        } catch { }
    }
    if (-not $found) { return @{ ok = $false; why = 'no playwright server in the Antigravity MCP config. Run .\tools\Enable-PlaywrightMcp.ps1 -Install, then refresh MCP servers (Agent panel > ... > MCP Servers)' } }
    return @{ ok = $true; why = 'playwright server entry present' }
}

function Show-Health {
    foreach ($pf in @(@('local\instructions\app-primer.instructions.md', 'app primer'), @('local\instructions\pega-primer.instructions.md', 'Pega primer'))) {
        $fp = Join-Kit $pf[0]
        if (Test-Path -LiteralPath $fp) { $hi.Add("$($pf[1]): ok ($((Get-Item -LiteralPath $fp).Length) bytes)") }
        else { $hp.Add("$($pf[1]) MISSING ($($pf[0])) - fix: .\tools\Build-AppPrimer.ps1") }
    }
    $pin = [string]$cfg.dbDriverVersion; if (-not $pin) { $pin = '19.18.0' }
    $dv = Join-Kit 'local\drivers\Oracle.ManagedDataAccess.version.txt'
    $dp = [string]$cfg.dbDriverPath
    $fdb = $null; try { $fdb = Get-CredFileDb '' } catch { }
    if ($fdb -and $fdb.driverPath) { $hi.Add("Oracle driver: config.json db.driverPath $($fdb.driverPath)") }
    elseif ($dp) { $hi.Add("Oracle driver: config dbDriverPath $dp") }
    elseif ((Test-Path -LiteralPath $dv) -and ((([System.IO.File]::ReadAllText($dv)).Trim() -split '\s+')[0] -eq $pin)) { $hi.Add("Oracle driver: $pin ok") }
    elseif (Test-Path -LiteralPath (Join-Kit 'local\drivers\Oracle.ManagedDataAccess.dll')) { $hp.Add("Oracle driver is not the pinned $pin build (type-load errors in PowerShell 5.1) - fix: .\tools\Db-Query.ps1 -InstallDriver, then -Diagnose") }
    else { $hi.Add('Oracle driver: not installed (only needed for .\tools\Db-Query.ps1; .\tools\Db-Query.ps1 -InstallDriver)') }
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
    Write-Output ("Kit health (kit {0}):" -f $(if ($ev) { $ev } else { '?' }))
    foreach ($l in $hi) { Write-Output ("  $l") }
    if ($hp.Count) { foreach ($l in $hp) { Write-Output ("  PROBLEM: $l") } }
}

function Show-Config {
    $cfgPath = Join-Kit 'config.json'
    if (-not (Test-Path -LiteralPath $cfgPath)) {
        Add-Missing 'config.json is missing - run .\Setup-Workspace.ps1'
    } else {
        try { $null = [System.IO.File]::ReadAllText($cfgPath) | ConvertFrom-Json; Add-Ok 'config.json present' }
        catch { Add-Missing 'config.json is not valid JSON - fix it, or re-run .\Setup-Workspace.ps1 (it will not overwrite a present file; move the broken one aside first)' }
    }

    $userCfg = Get-KitUserConfigFile
    $legacy = Get-LegacyCredentialFile
    if ($userCfg) {
        try {
            $null = Read-KitCredentials
            Add-Ok ("config.json present (" + (Get-RelKit $userCfg) + ")")
        } catch {
            Add-Missing ("config.json is not valid JSON (" + (Get-RelKit $userCfg) + ") - fix the file (a trailing comma is a common cause). Do not paste the contents into chat.")
        }
    }
    if ($legacy) {
        Add-Opt ("leftover credentials.json is still present (" + (Get-RelKit $legacy) + ") - tools read it as a fallback; prefer moving those values into config.json")
    }

    $pegaOk = $false
    try {
        $pg = Get-PegaCreds ''
        if (@($pg._failed).Count) {
            Add-Missing 'Pega login is saved but cannot be decrypted by this Windows user - run .\tools\Set-Credentials.ps1 in your terminal and re-enter it'
        } elseif ($pg.user -and $pg.password) {
            Add-Ok 'Pega login saved (DPAPI, this Windows user)'
            $pegaOk = $true
        } else {
            Add-Missing 'Pega login is not set - fill config.json pegaLogin (username + password), or run .\tools\Set-Credentials.ps1 in your terminal to store it encrypted. Never type the password into chat'
        }
    } catch {
        Add-Missing 'Pega login store could not be read - run .\tools\Set-Credentials.ps1 in your terminal'
    }

    $defaultDbEnvs = @('L1', 'L3', 'L4', 'L6')
    $withPwd = @(); $noPwd = @(); $failed = @()
    foreach ($e in $defaultDbEnvs) {
        $c = $null
        try { $c = Get-DbCreds $e } catch { $noPwd += $e; continue }
        if (@($c._failed).Count -and -not $c.dbPassword) {
            $failed += $e
            continue
        }
        if ($c.dbPassword) { $withPwd += $e } else { $noPwd += $e }
    }
    if ($withPwd.Count) {
        Add-Ok ("Oracle password filled for " + ($withPwd -join ', ') + " (connect/user are kit defaults; .\tools\Db-Query.ps1)")
        if ($noPwd.Count) { Add-Opt ("Oracle password not set for " + ($noPwd -join ', ') + " - fill config.json environments.<env>.db.password if you use that env") }
        if ($failed.Count) { Add-Opt ("Oracle saved password not readable for " + ($failed -join ', ') + " - re-enter config.json environments.<env>.db.password") }
    } else {
        $extra = ''
        if ($failed.Count) { $extra = ' Saved password not readable for ' + ($failed -join ', ') + '.' }
        Add-Missing ("Oracle password is not set for L1/L3/L4/L6 - fill config.json environments.<env>.db.password (connect strings and user CASEEBS_DEV_RO_APP are already defaulted).$extra")
    }

    $dtTok = $false
    foreach ($n in @('DT_PLATFORM_TOKEN', 'DT_TOKEN', 'DT_CLIENT_ID')) {
        $v = $null; try { $v = Get-UserSecret $n } catch { }
        if ($v) { $dtTok = $true; break }
    }
    if ($dtTok) { Add-Ok 'Dynatrace token present (file or environment; value not shown)' }
    else { Add-Missing 'Dynatrace token is not set - fill config.json dynatrace.platformToken (preferred) or classicToken, or run .\tools\Setup-Tokens.ps1 -Name DTPLATFORM' }
    try {
        $seg = Get-CredFileDynatrace
        if ($seg -and $seg.segmentId) { Add-Ok ("Dynatrace segment default in use: " + $(if ($seg.segmentName) { $seg.segmentName + ' ' } else { '' }) + $seg.segmentId) }
    } catch { }

    $v1ok = $false
    try {
        $v1s = Get-V1TokenStored
        if (@($v1s._failed).Count) {
            Add-Missing 'VersionOne token is saved but cannot be decrypted by this Windows user - run .\tools\Set-Credentials.ps1 in your terminal and re-enter it'
            $v1ok = $true
        } elseif ($v1s.token) {
            Add-Ok 'VersionOne token saved (DPAPI, this Windows user)'
            $v1ok = $true
        }
    } catch { }
    if (-not $v1ok) {
        $v1 = $null; try { $v1 = Get-UserSecret 'V1_TOKEN' } catch { }
        if ($v1) { Add-Ok 'VersionOne token present (config.json versionOne.token fallback or environment; value not shown)' }
        else { Add-Missing 'VersionOne token is not set - run .\tools\Set-Credentials.ps1 in your terminal (personal access token, V1 > avatar > Applications). config.json versionOne.token is also accepted. Never type the token into chat' }
    }

    $oc1 = $null; $oc2 = $null
    try { $oc1 = Get-UserSecret 'OCTANE_CLIENT_ID'; $oc2 = Get-UserSecret 'OCTANE_CLIENT_SECRET' } catch { }
    if ($oc1 -and $oc2) { Add-Ok 'Octane API key present (optional)' }
    else { Add-Opt 'Octane API key not set (optional) - fill config.json octane.clientId / clientSecret, or .\tools\Setup-Tokens.ps1 -Name OCTANE' }

    $api = $false
    foreach ($n in @('CEBS_API_CLIENT_ID', 'CEBS_API_CLIENT_ID_L1', 'CEBS_API_CLIENT_ID_L3', 'CEBS_API_CLIENT_ID_L4', 'CEBS_API_CLIENT_ID_L6')) {
        $v = $null; try { $v = Get-UserSecret $n } catch { }
        if ($v) { $api = $true; break }
    }
    if ($api) { Add-Ok 'CEBS API client present (optional)' }
    else { Add-Opt 'CEBS API client not set (optional) - fill config.json cebsApi.clientId / clientSecret, or .\tools\Setup-Tokens.ps1 -Name API' }

    $pw = Test-PlaywrightInstalled
    if ($pw.ok) { Add-Ok ("Playwright MCP: " + $pw.why) }
    else { Add-Missing ("Playwright MCP is not installed - " + $pw.why) }

    Write-Output 'Kit setup / credentials (no secret values):'
    foreach ($l in $ok) { Write-Output ("  OK: $l") }
    foreach ($l in $opt) { Write-Output ("  OPTIONAL: $l") }
    foreach ($l in $miss) { Write-Output ("  MISSING: $l") }
    if ($miss.Count) {
        Write-Output 'SETUP: INCOMPLETE'
        Write-Output 'Ask the user to finish setup, naming the MISSING lines. Typical fixes: .\Setup-Workspace.ps1, fill config.json (passwords and tokens as named), .\tools\Set-Credentials.ps1 (VersionOne token), .\tools\Enable-PlaywrightMcp.ps1 -Install. Never invent, guess, or type credentials, and never read config.json or local\secrets\ into the chat.'
    } else {
        Write-Output 'SETUP: OK'
    }
}

if (-not $Config) { Show-Health }
Show-Config
$bad = $miss.Count
if (-not $Config) { $bad += $hp.Count }
if (-not $Config -and $hp.Count) { Write-Output ("HEALTH: {0} problem(s)" -f $hp.Count) }
elseif (-not $Config) { Write-Output 'HEALTH: OK' }
if ($bad) { exit 1 }
exit 0
