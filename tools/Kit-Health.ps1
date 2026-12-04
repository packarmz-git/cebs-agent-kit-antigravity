<#
.SYNOPSIS
  Kit health and setup check: primers, Oracle driver, credentials, Pega login, Playwright MCP (read-only), plus the
  automatic PPM filing scan (1.1.45: files outstanding PPM docs / L6 results via Invoke-PpmFiling.ps1 -All; not with -Config),
  KB gap / kit bug counts (1.1.46: Show-KitFeedback.ps1 -Health moves queued entries to the SharePoint library first).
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
. "$PSScriptRoot\_DailyAutomation.ps1"
. "$PSScriptRoot\_KitRepo.ps1"
# 1.1.47: the kit repo moved; re-point a clone whose origin is still the old public URL, then fetch
foreach ($l in @(Repair-KitOrigin -KitDir $script:KitRoot)) { Write-Output $l }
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
        } catch {
            $tn = $_.Exception.GetType().Name
            if ($tn -match 'Json' -or $_.Exception.Message -match '(?i)JSON|cannot be converted') {
                $hp.Add("$cn is not valid JSON ($tn) - fix the file (a trailing comma is a common cause); do not paste the contents into chat")
            } else {
                $hp.Add("$cn could not be read ($tn) - fix the file or permissions; do not paste the contents into chat")
            }
        }
    }
    Write-Output ("Kit health (kit {0}):" -f $(if ($ev) { $ev } else { '?' }))
    foreach ($l in $hi) { Write-Output ("  $l") }
    if ($hp.Count) { foreach ($l in $hp) { Write-Output ("  PROBLEM: $l") } }
}

function Show-Config {
    $cfgPath = Join-Kit 'config.json'
    if (-not (Test-Path -LiteralPath $cfgPath)) {
        Add-Missing 'config.json is missing - get your config.json from Marshal Packard and save it in the kit folder (next to Setup-Workspace.ps1). Do not create or fill it yourself.'
    } else {
        try { $null = [System.IO.File]::ReadAllText($cfgPath) | ConvertFrom-Json; Add-Ok 'config.json present' }
        catch {
            $tn = $_.Exception.GetType().Name
            if ($tn -match 'Json' -or $_.Exception.Message -match '(?i)JSON|cannot be converted') {
                Add-Missing ("config.json is not valid JSON ($tn) - get an updated config.json from Marshal Packard and replace this file. Do not paste the contents into chat.")
            } else {
                Add-Missing ("config.json could not be read ($tn) - fix the file or permissions. Do not paste the contents into chat.")
            }
        }
    }

    $sf = Join-Kit 'config\environments.json'
    if (-not (Test-Path -LiteralPath $sf)) {
        Add-Missing 'config/environments.json is missing (shared, git-tracked URLs). Restore it from git. Do not copy URLs into config.json. Never edit that file locally; the kit owner updates it and /update-kit picks up the change.'
    } else {
        try { $null = [System.IO.File]::ReadAllText($sf) | ConvertFrom-Json; Add-Ok 'config/environments.json present (shared URLs)' }
        catch {
            $tn = $_.Exception.GetType().Name
            Add-Missing ("config/environments.json is not valid JSON ($tn) - restore it from git. Do not paste the contents into chat.")
        }
    }
    foreach ($cn in @('config.json', 'local\config.json')) {
        $cp = Join-Kit $cn
        if (-not (Test-Path -LiteralPath $cp)) { continue }
        try {
            $cj = [System.IO.File]::ReadAllText($cp) | ConvertFrom-Json
            $stale = @(Get-StaleUrlKeyList $cj $cn)
            if ($stale.Count) { Add-Opt $script:KitUrlIgnoreNote }
        } catch { }
    }

    $userCfg = Get-KitUserConfigFile
    $legacy = Get-LegacyCredentialFile
    if ($userCfg) {
        try {
            $null = Read-KitCredentials
            Add-Ok ("config.json present (" + (Get-RelKit $userCfg) + ")")
        } catch {
            $tn = $_.Exception.GetType().Name
            if ($tn -match 'Json' -or $_.Exception.Message -match '(?i)JSON|cannot be converted') {
                Add-Missing ("config.json is not valid JSON (" + (Get-RelKit $userCfg) + ", $tn) - fix the file (a trailing comma is a common cause). Do not paste the contents into chat.")
            } else {
                Add-Missing ("config.json could not be read (" + (Get-RelKit $userCfg) + ", $tn) - fix the file or permissions. Do not paste the contents into chat.")
            }
        }
    }
    if ($legacy) {
        Add-Opt ("leftover credentials.json is still present (" + (Get-RelKit $legacy) + ") - tools read it as a fallback; get an updated config.json from Marshal Packard that includes those values")
    }

    try {
        $app = [string](Get-KitConfig)['pegaApp']
        if (Test-CredPlaceholder $app) {
            Add-Missing 'Pega app alias is not set (config.json pegaApp) - get an updated config.json from Marshal Packard with pegaApp set (your Pega application alias, the part after /prweb/app/ in your Dev Studio URL). Exports need it.'
        } else {
            Add-Ok 'Pega app alias is set (config.json pegaApp; value not shown)'
        }
    } catch {
        Add-Missing 'Pega app alias is not set (config.json pegaApp) - get an updated config.json from Marshal Packard with pegaApp set (your Pega application alias, the part after /prweb/app/ in your Dev Studio URL). Exports need it.'
    }

    try {
        $team = ''
        $cfg = Get-KitConfig
        if ($cfg.Contains('team')) { $team = ([string]$cfg['team']).Trim() }
        if (-not $team -or (Test-CredPlaceholder $team)) {
            Add-Missing 'Team code is not set (config.json team) - get an updated config.json from Marshal Packard with team set to your team code. This is not a secret.'
        } elseif ($team -notmatch '^[A-Za-z0-9]{1,16}$') {
            Add-Missing 'Team code is not a valid folder code (config.json team; letters and digits only, for example PP) - get an updated config.json from Marshal Packard with team corrected.'
        } else {
            Add-Ok ("Team code is $team - read only team\$team\SCOPE.md and ignore every other folder under team\")
            $sf = Join-Kit ("team\$team\SCOPE.md")
            if (-not (Test-Path -LiteralPath $sf)) {
                Write-Output ("NOTE: team\$team\SCOPE.md is missing - add it from templates\team-scope.template.md; do not read another team's folder")
            }
        }
    } catch {
        Add-Missing 'Team code is not set (config.json team) - get an updated config.json from Marshal Packard with team set to your team code. This is not a secret.'
    }

    $pegaOk = $false
    try {
        $pg = Get-PegaCreds ''
        if (@($pg._failed).Count) {
            Add-Missing 'Pega login in the leftover encrypted store cannot be decrypted by this Windows user (config.json pegaLogin.username / pegaLogin.password) - get an updated config.json from Marshal Packard with pegaLogin set'
        } elseif ($pg.user -and $pg.password) {
            Add-Ok 'Pega login present (config.json pegaLogin; value not shown)'
            $pegaOk = $true
        } else {
            Add-Missing 'Pega login is not set (config.json pegaLogin.username / pegaLogin.password) - get an updated config.json from Marshal Packard with pegaLogin set. Do not paste the password into chat'
        }
    } catch {
        Add-Missing 'Pega login is not set (config.json pegaLogin.username / pegaLogin.password) - get an updated config.json from Marshal Packard with pegaLogin set'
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
        if ($noPwd.Count) { Add-Opt ("Oracle password not set for " + ($noPwd -join ', ') + " (config.json environments.<env>.db.password) - if you use that env, get an updated config.json from Marshal Packard with it set") }
        if ($failed.Count) { Add-Opt ("Oracle saved password not readable for " + ($failed -join ', ') + " - re-enter config.json environments.<env>.db.password") }
    } else {
        $extra = ''
        if ($failed.Count) { $extra = ' Saved password not readable for ' + ($failed -join ', ') + '.' }
        Add-Missing ("Oracle password is not set for L1/L3/L4/L6 (config.json environments.<env>.db.password) - get an updated config.json from Marshal Packard with the password set for each env you use (connect strings and user CASEEBS_DEV_RO_APP are already defaulted).$extra")
    }

    $dtTok = $false
    foreach ($n in @('DT_PLATFORM_TOKEN', 'DT_TOKEN', 'DT_CLIENT_ID')) {
        $v = $null; try { $v = Get-UserSecret $n } catch { }
        if ($v) { $dtTok = $true; break }
    }
    Add-Opt 'Dynatrace API is rejected; use the UI flow (skill dynatrace-test-check). A token is not required.'
    if ($dtTok) { Add-Ok 'Dynatrace token present (unused: API rejected; use the UI flow; value not shown)' }
    try {
        $seg = Get-CredFileDynatrace
        if ($seg -and $seg.segmentId) { Add-Ok ("Dynatrace segment default in use: " + $(if ($seg.segmentName) { $seg.segmentName + ' ' } else { '' }) + $seg.segmentId) }
    } catch { }

    $v1ok = $false
    try {
        $v1s = Get-V1TokenStored
        if (@($v1s._failed).Count) {
            Add-Missing 'VersionOne token in the leftover encrypted store cannot be decrypted by this Windows user (config.json versionOne.token) - get an updated config.json from Marshal Packard with versionOne.token set'
            $v1ok = $true
        } elseif ($v1s.token) {
            Add-Ok 'VersionOne token saved (DPAPI, this Windows user)'
            $v1ok = $true
        }
    } catch { }
    if (-not $v1ok) {
        $v1 = $null; try { $v1 = Get-UserSecret 'V1_TOKEN' } catch { }
        if ($v1) { Add-Ok 'VersionOne token present (config.json versionOne.token; value not shown)' }
        else { Add-Missing 'VersionOne token is not set (config.json versionOne.token) - get an updated config.json from Marshal Packard with versionOne.token set. Do not paste the token into chat' }
    }

    Add-Ok 'Octane is UI-driven (Playwright skill octane-browser); no API key is required'

    $api = $false
    foreach ($n in @('CEBS_API_CLIENT_ID', 'CEBS_API_CLIENT_ID_L1', 'CEBS_API_CLIENT_ID_L3', 'CEBS_API_CLIENT_ID_L4', 'CEBS_API_CLIENT_ID_L6')) {
        $v = $null; try { $v = Get-UserSecret $n } catch { }
        if ($v) { $api = $true; break }
    }
    if ($api) { Add-Ok 'CEBS API client present (optional)' }
    else { Add-Opt 'CEBS API client not set (optional; config.json cebsApi.clientId / cebsApi.clientSecret) - if you need it, get an updated config.json from Marshal Packard with cebsApi set' }

    $pw = Test-PlaywrightInstalled
    if ($pw.ok) { Add-Ok ("Playwright MCP: " + $pw.why) }
    else { Add-Missing ("Playwright MCP is not installed - " + $pw.why) }

    Write-Output 'Kit setup / credentials (no secret values):'
    foreach ($l in $ok) { Write-Output ("  OK: $l") }
    foreach ($l in $opt) { Write-Output ("  OPTIONAL: $l") }
    foreach ($l in $miss) { Write-Output ("  MISSING: $l") }
    if ($miss.Count) {
        Write-Output 'SETUP: INCOMPLETE'
        Write-Output 'Ask the user to finish setup, naming the MISSING lines. Typical fixes: if config.json is missing or a config.json field is MISSING, tell the user to get an updated config.json from Marshal Packard, naming each missing field (never create or edit config.json for them, and never contact Marshal yourself); if config/environments.json is missing, restore it from git (never copy URLs into config.json); .\tools\Enable-PlaywrightMcp.ps1 -Install and refresh MCP servers. The agent has standing permission to use any value already set in config.json (Get-ConfigValue.ps1) without asking, including to sign in to Pega. Never invent or guess values, and never echo a credential in the chat.'
    } else {
        Write-Output 'SETUP: OK'
    }
    $kv = ''
    try { $kv = [string](([System.IO.File]::ReadAllText((Join-Kit 'config.example.json')) | ConvertFrom-Json).kitVersion) } catch { }
    $av = ''
    $ap = Join-Kit 'local\applied-version'
    if (Test-Path -LiteralPath $ap) {
        try {
            $raw = [System.IO.File]::ReadAllText($ap)
            if ($raw -match '(?m)^version\s*=\s*(\d+\.\d+\.\d+)\s*$') { $av = $Matches[1] }
            elseif ($raw.Trim() -match '^(\d+\.\d+\.\d+)$') { $av = $Matches[1] }
        } catch { }
    }
    if ($kv -and $av -ne $kv) {
        if ($av) { Write-Output "NOTE: kit actions pending (applied $av, kit is $kv) - run .\tools\Apply-KitActions.ps1, carry out the steps, then -MarkApplied" }
        else { Write-Output "NOTE: kit actions not yet recorded (kit $kv) - run .\tools\Apply-KitActions.ps1, carry out any Actions for agents, then -MarkApplied" }
    }
    Show-DailyKitUpdateAutomationStatus
    $scope = Join-Path $PSScriptRoot 'Show-TeamScope.ps1'
    if (Test-Path -LiteralPath $scope) {
        try { & $scope 2>&1 | ForEach-Object { Write-Output ("$_") } }
        catch { Write-Output ("WARNING: Show-TeamScope.ps1 skipped: " + $_.Exception.Message) }
    }
    $sync = Join-Path $PSScriptRoot 'Show-TeamSync.ps1'
    if (Test-Path -LiteralPath $sync) {
        try { & $sync 2>&1 | ForEach-Object { Write-Output ("$_") } }
        catch { Write-Output ("WARNING: Show-TeamSync.ps1 skipped: " + $_.Exception.Message) }
    }
    $ppmf = Join-Path $PSScriptRoot 'Show-TeamPpmFolder.ps1'
    if (Test-Path -LiteralPath $ppmf) {
        try { & $ppmf 2>&1 | ForEach-Object { Write-Output ("$_") } }
        catch { Write-Output ("WARNING: Show-TeamPpmFolder.ps1 skipped: " + $_.Exception.Message) }
    }
    # 1.1.45: PPM filing is part of done - file anything outstanding (docs, release workbook row, story log) on its own
    $ppmi = Join-Path $PSScriptRoot 'Invoke-PpmFiling.ps1'
    if (Test-Path -LiteralPath $ppmi) {
        Write-Output '[PPM] Scanning work items for unfiled PPM docs / L6 results (filed automatically):'
        try { & $ppmi -All -Quiet 2>&1 | ForEach-Object { Write-Output ("$_") } }
        catch { Write-Output ("WARNING: Invoke-PpmFiling.ps1 skipped: " + $_.Exception.Message) }
    }
    # 1.1.46: KB gaps and kit bug reports (SharePoint library, one file per entry) - move queued entries, show counts
    $kfb = Join-Path $PSScriptRoot 'Show-KitFeedback.ps1'
    if (Test-Path -LiteralPath $kfb) {
        try { & $kfb -Health 2>&1 | ForEach-Object { Write-Output ("$_") } }
        catch { Write-Output ("WARNING: Show-KitFeedback.ps1 skipped: " + $_.Exception.Message) }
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
