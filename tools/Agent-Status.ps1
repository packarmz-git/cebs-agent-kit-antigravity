<#
.SYNOPSIS
  Per-agent status / heartbeat file of a work item (1.1.9): <item>\status\<role>.json (+ .md).
.DESCRIPTION
  Set   - an agent records where it is after every meaningful step, and at least every 2-3 minutes while it works current step, last action, last error (verbatim), what it is blocked on, and where to resume from.
          Steps, errors and blocks are also written to the item journal; -Heartbeat alone only refreshes the timestamp.
  Show  - (default) latest status of every agent on the item (or one -Agent), last errors, recent journal entries and the
          breakpoint, with a one-line DIAGNOSIS. The coordinating agent runs it before handing a stuck stage on again: hand the work back to
          the same agent with its "resume from" pointer instead of starting over.
  Health - kit health: app + Pega primers, Oracle driver, a stale kitVersion in config.json / local\config.json.
          Prints HEALTH: OK or each problem with its one-line fix (exit 1). Read-only.
  Secrets in output are redacted via Hide-Secrets; there is no text-content refusal filter (1.1.19).
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Agent-Status.ps1 -Item B-1234567
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Agent-Status.ps1 -Item B-1234567 -Agent pegadevlead
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Agent-Status.ps1 Set -Item B-1234567 -Agent architect -Step "export existing rules" -Action "rules-to-export.txt written (4 rules)" -Next "open the export URL in the shared tab"
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Agent-Status.ps1 Set -Item B-1234567 -Agent pegadev -LastError "<error text verbatim>" -BlockedOn "rule checked out by another operator" -State blocked
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Agent-Status.ps1 Set -Item B-1234567 -Agent pegadev -Heartbeat
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Agent-Status.ps1 Set -Agent pegadevlead -Step "open Pega" -Action "browser_navigate to the env URL" -Target "Pega L1 sign-in" -Result "waiting for user sign-in" -Browser playwright
  Every Set with a change also appends one line to the agent's auto-loaded memory brief (recent actions; older ones roll up).
  No -Item and no current item = recorded in the brief only. Unknown options are warned about and ignored.
#>
param(
    [Parameter(Position = 0)][ValidateSet('Show', 'Set', 'Health')][string]$Command = 'Show',
    [Alias('Id', 'Story')][string]$Item, [string]$Agent,
    [string]$Step, [string]$Action, [string]$LastError, [string]$BlockedOn, [string]$Next,
    [ValidateSet('', 'running', 'waiting', 'blocked', 'done', 'idle')][string]$State = '',
    [switch]$Heartbeat, [int]$Lines = 8,
    # 1.1.13: what the step touched (rule / page / file / URL) and its outcome - both go to the agent's memory brief too
    [Alias('On', 'Rule', 'Page', 'File')][string]$Target, [string]$Result,
    # 1.1.13: browser in use for this step. Free text is accepted (normalized), so a doc mismatch never breaks the tool.
    [string]$Browser,
    # 1.1.13: tolerate unknown options from older docs/prompts (warned and ignored instead of failing the call)
    [Parameter(ValueFromRemainingArguments = $true)][object[]]$Rest
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig
if ($Rest -and @($Rest).Count) { [Console]::Error.WriteLine("[Status] ignored unknown option(s): $((@($Rest) | ForEach-Object { [string]$_ }) -join ' ')") }
if ($Browser) { $bl = $Browser.Trim().ToLowerInvariant(); if ($bl -match 'playwright|mcp') { $Browser = 'playwright' } elseif ($bl -match 'built|integrated|shared') { $Browser = 'built-in' } elseif ($bl -match '^(none|no|off)$') { $Browser = 'none' } else { $Browser = ($Browser -replace '[^\w\-]', '') } }
if ($Command -eq 'Health') {
    $hp = New-Object System.Collections.Generic.List[string]; $hi = New-Object System.Collections.Generic.List[string]
    foreach ($pf in @(@('local\instructions\app-primer.instructions.md', 'app primer'), @('local\instructions\pega-primer.instructions.md', 'Pega primer'))) {
        $fp = Join-Kit $pf[0]
        if (Test-Path -LiteralPath $fp) { $hi.Add("$($pf[1]): ok ($((Get-Item -LiteralPath $fp).Length) bytes)") } else { $hp.Add("$($pf[1]) MISSING ($($pf[0])) - fix: tools\Build-AppPrimer.ps1") }
    }
    $pin = [string]$cfg.dbDriverVersion; if (-not $pin) { $pin = '19.18.0' }
    $dv = Join-Kit 'local\drivers\Oracle.ManagedDataAccess.version.txt'; $dp = [string]$cfg.dbDriverPath
    if ($dp) { $hi.Add("Oracle driver: config dbDriverPath $dp") }
    elseif ((Test-Path -LiteralPath $dv) -and ((([System.IO.File]::ReadAllText($dv)).Trim() -split '\s+')[0] -eq $pin)) { $hi.Add("Oracle driver: $pin ok") }
    elseif (Test-Path -LiteralPath (Join-Kit 'local\drivers\Oracle.ManagedDataAccess.dll')) { $hp.Add("Oracle driver is not the pinned $pin build (type-load errors in PowerShell 5.1) - fix: tools\Db-Query.ps1 -InstallDriver, then -Diagnose") }
    else { $hi.Add('Oracle driver: not installed (only needed for tools\Db-Query.ps1; tools\Db-Query.ps1 -InstallDriver)') }
    $ev = ''; try { $ev = [string](([System.IO.File]::ReadAllText((Join-Kit 'config.example.json')) | ConvertFrom-Json).kitVersion) } catch { }
    foreach ($cn in @('config.json', 'local\config.json')) {
        $cp = Join-Kit $cn; if (-not (Test-Path -LiteralPath $cp)) { continue }
        try { $cj = [System.IO.File]::ReadAllText($cp) | ConvertFrom-Json; if ($cj.PSObject.Properties['kitVersion'] -and [string]$cj.kitVersion -ne $ev) { $hi.Add("note: $cn has a stale kitVersion $($cj.kitVersion) - ignored (the kit version is $ev, from config.example.json); delete that line") } } catch { $hp.Add("$cn is not valid JSON - fix it (tools read the defaults meanwhile)") }
    }
    Write-Output "Kit health (kit $ev):"; foreach ($l in $hi) { Write-Output "  $l" }
    if ($hp.Count) { foreach ($l in $hp) { Write-Output "  PROBLEM: $l" }; Write-Output "HEALTH: $($hp.Count) problem(s)"; exit 1 }
    Write-Output 'HEALTH: OK'; exit 0
}
if (-not $Item -and $Agent) { $Item = Get-CurrentItem (Resolve-AgentKey $Agent) }
if (-not $Item -and $Command -eq 'Set' -and $Agent) {
    # 1.1.13: no work item yet (e.g. "open Pega") - record the action in the agent's memory brief only.
    $k0 = Resolve-AgentKey $Agent; if (-not $k0) { throw "-Agent <role key> required. Known: $($script:CebsAgents.Keys -join ', ')" }
    foreach ($v in @($Step, $Action, $LastError, $BlockedOn, $Next, $Target, $Result)) { if ($v) { $w = Test-Sensitive $v; if ($w.Count) { [Console]::Error.WriteLine('REFUSED: ' + ($w -join '; ') + '. Status files never hold credentials, personal data, HIPAA, SOX or PCI data.'); exit 2 } } }
    if ($Step -or $Action -or $LastError -or $BlockedOn -or $Next -or $Target -or $Result) {
        $rs0 = $Result; if ($LastError) { $rs0 = "ERROR: $LastError" } elseif ($BlockedOn) { $rs0 = "blocked on: $BlockedOn" }
        Add-AgentAction $k0 @{ item = ''; step = $Step; did = $Action; target = $(if ($Browser) { (@($Target, "browser $Browser") | Where-Object { $_ }) -join ', ' } else { $Target }); result = $rs0; next = $Next }
    }
    Write-Output "[Status] $k0 (no work item) $Step - recorded in the memory brief"
    exit 0
}
if (-not $Item) { throw 'Pass -Item <ID>.' }
[void](Test-ItemId $Item)
$dir = Find-ItemDir $Item
if (-not $dir) { Write-Output "No work item folder for $Item yet."; exit 4 }
$staleMin = 5; if ($cfg.Contains('heartbeatStaleMinutes') -and [string]$cfg.heartbeatStaleMinutes -match '^\d+$') { $staleMin = [int]$cfg.heartbeatStaleMinutes }
function T([string]$s) { return ((Hide-Secrets ([string]$s)) -replace "`r", '').Trim() }
function F($o, [string]$n) { if ($null -ne $o -and $o.PSObject.Properties[$n] -and $null -ne $o.$n) { return [string]$o.$n }; return '' }

if ($Command -eq 'Set') {
    Assert-NotPaused
    $k = Resolve-AgentKey $Agent
    if (-not $k) { throw "-Agent <role key> required. Known: $($script:CebsAgents.Keys -join ', ')" }
    foreach ($v in @($Step, $Action, $LastError, $BlockedOn, $Next, $Target, $Result)) { if ($v) { $w = Test-Sensitive $v; if ($w.Count) { [Console]::Error.WriteLine('REFUSED: ' + ($w -join '; ') + '. Status files never hold credentials, personal data, HIPAA, SOX or PCI data.'); exit 2 } } }
    $p = Join-Path (Ensure-Dir (Join-Path $dir 'status')) ($k + '.json')
    $lk = Lock-KitFiles @($p) $k
    try {
        $old = Read-AgentStatus $Item $k
        $o = [ordered]@{ agent = $k; item = $Item; state = (F $old 'state'); step = (F $old 'step'); lastAction = (F $old 'lastAction'); lastError = (F $old 'lastError'); blockedOn = (F $old 'blockedOn'); next = (F $old 'next'); target = (F $old 'target'); result = (F $old 'result'); browser = (F $old 'browser'); updated = (F $old 'updated'); heartbeat = ''; errors = @() }
        if ($null -ne $old -and $old.PSObject.Properties['errors']) { $o.errors = @($old.errors | Where-Object { $_ }) }
        $changed = @()
        if ($Step) { $o.step = T $Step; $changed += "step: $($o.step)"; if (-not $BlockedOn -and $State -ne 'blocked') { $o.blockedOn = '' } }
        if ($Action) { $o.lastAction = T $Action; $changed += "did: $($o.lastAction)" }
        if ($LastError) { $o.lastError = T $LastError; $o.errors = @(@($o.errors) + [ordered]@{ at = (Get-NowStamp); text = $o.lastError } | Select-Object -Last 5); $changed += "ERROR: $($o.lastError)" }
        if ($BlockedOn) { $o.blockedOn = T $BlockedOn; $changed += "blocked on: $($o.blockedOn)" }
        if ($Next) { $o.next = T $Next; $changed += "resume from: $($o.next)" }
        if ($Target) { $o.target = T $Target; $changed += "on: $($o.target)" }
        if ($Result) { $o.result = T $Result; $changed += "result: $($o.result)" }
        if ($Browser) { $o.browser = $Browser }
        if ($State) { $o.state = $State } elseif ($BlockedOn) { $o.state = 'blocked' } elseif ($changed.Count -or -not $o.state) { $o.state = 'running' }
        if ($State -eq 'done') { $o.blockedOn = '' }
        if (-not $changed.Count -and -not $Heartbeat -and -not $State) { throw 'Nothing to record: pass -Step, -Action, -LastError, -BlockedOn, -Next, -State or -Heartbeat.' }
        $o.heartbeat = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss zzz')
        if ($changed.Count -or $State) { $o.updated = $o.heartbeat }
        Write-TextFile $p (([pscustomobject]$o) | ConvertTo-Json -Depth 5)
        $md = "# Status - $k on $Item`n<!-- Written by tools\Agent-Status.ps1 Set. -->`n`n- State: $($o.state)`n- Step: $($o.step)`n- Last action: $($o.lastAction)`n- Last error: $($o.lastError)`n- Blocked on: $($o.blockedOn)`n- Resume from: $($o.next)`n- Target: $($o.target)`n- Result: $($o.result)`n- Browser: $($o.browser)`n- Heartbeat: $($o.heartbeat)`n"
        Write-TextFile (Join-Path (Join-Path $dir 'status') ($k + '.md')) $md
    } finally { Unlock-KitFiles $lk }
    if ($changed.Count) {
        $rs = T $Result; if ($LastError) { $rs = 'ERROR: ' + (T $LastError) } elseif ($BlockedOn) { $rs = 'blocked on: ' + (T $BlockedOn) } elseif ($State -and -not $rs) { $rs = $State }
        Add-AgentAction $k @{ item = $Item; step = (T $Step); did = (T $Action); target = $(if ($Browser) { (@((T $Target), "browser $Browser") | Where-Object { $_ }) -join ', ' } else { T $Target }); result = $rs; next = (T $Next) }
    }
    if ($changed.Count -or $State) { Add-ItemJournal $Item $k 'status' ("[$($o.state)] " + $(if ($changed.Count) { $changed -join ' | ' } else { "state $($o.state)" })) }
    Write-Output "[Status] $k on $Item [$($o.state)] $($o.step)$(if ($Heartbeat -and -not $changed.Count) { ' (heartbeat)' })"
    exit 0
}

# Show
$keys = @($script:CebsAgents.Keys); if ($Agent) { $k1 = Resolve-AgentKey $Agent; if (-not $k1) { throw "Unknown agent '$Agent'." }; $keys = @($k1) }
Write-Output "[Status] $Item  ($(Get-NowStamp))  stale after $staleMin min without a heartbeat"
$bp = Get-ItemBreakpoint $Item; if ($bp) { Write-Output "  PAUSED (breakpoint): $bp" }
$diag = @(); $any = $false
foreach ($k in $keys) {
    $st = Read-AgentStatus $Item $k
    if ($null -eq $st) { if ($Agent) { Write-Output "  $k : no status file yet (status\$k.json)" }; continue }
    $any = $true
    $age = Get-AgentStatusAgeMin $st; $state = F $st 'state'
    $stale = ($state -eq 'running' -and $age -ge $staleMin)
    Write-Output ("  {0,-12} [{1}]{2} heartbeat {3} ({4} min ago)" -f $k, $state, $(if ($stale) { ' STALE' } else { '' }), (F $st 'heartbeat'), $age)
    Write-Output "    step:        $(F $st 'step')"
    Write-Output "    last action: $(F $st 'lastAction')"
    if (F $st 'lastError') { Write-Output "    last error:  $(F $st 'lastError')" }
    if (F $st 'blockedOn') { Write-Output "    blocked on:  $(F $st 'blockedOn')" }
    if (F $st 'next') { Write-Output "    resume from: $(F $st 'next')" }
    $errs = @(); if ($st.PSObject.Properties['errors']) { $errs = @($st.errors | Where-Object { $_ }) }
    if ($errs.Count -gt 1) { Write-Output "    earlier errors:"; foreach ($e in @($errs | Select-Object -SkipLast 1)) { Write-Output "      $(F $e 'at')  $(F $e 'text')" } }
    $role = Get-AgentRole $k; $ptr = $(if (F $st 'next') { F $st 'next' } else { F $st 'step' })
    if ($state -eq 'blocked' -or (F $st 'blockedOn')) { $diag += "$role is blocked on: $(F $st 'blockedOn') - solve that (or ask the user), then hand back to $role to continue from: $ptr" }
    elseif ($stale) { $diag += "$role stopped mid-task at '$(F $st 'step')' (no heartbeat for $age min)$(if (F $st 'lastError') { ", last error: $(F $st 'lastError')" }). Hand back to $role to continue from their notes: resume from '$ptr'." }
    elseif ($state -eq 'running' -and (F $st 'lastError')) { $diag += "$role is working but hit: $(F $st 'lastError') - check before re-delegating." }
}
if (-not $any -and -not $Agent) { Write-Output '  no agent status files yet (agents write them with Agent-Status.ps1 Set)' }
$jp = Join-Path $dir 'journal.md'
if (Test-Path -LiteralPath $jp) {
    $ents = @([regex]::Split((Read-TextFile $jp), '(?m)^(?=### )') | Where-Object { $_ -match '^### ' })
    if ($Agent) { $ents = @($ents | Where-Object { (($_ -split "`n")[0]) -match ('\|\s*' + [regex]::Escape($keys[0]) + '\s*\|') }) }
    Write-Output "  recent journal$(if ($Agent) { " ($($keys[0]))" }) - last $([Math]::Min($Lines, $ents.Count)) of $($ents.Count):"
    foreach ($e in @($ents | Select-Object -Last $Lines)) { $t = ($e.Trim() -replace '^### ', '') -replace "`r?`n", ' / '; if ($t.Length -gt 300) { $t = $t.Substring(0, 297) + '...' }; Write-Output "    $t" }
}
if ($diag.Count) { foreach ($d in $diag) { Write-Output "  DIAGNOSIS: $d" } } elseif ($any) { Write-Output '  DIAGNOSIS: no stuck agent (no stale heartbeat, no block).' }
