# Automatic PPM filing (1.1.45): the agent files a story's PPM docs, the release workbook row and the story log entry as part
# of done, without being asked. Dot-source AFTER _Common.ps1 and _Ppm.ps1. PowerShell 5.1, ASCII only.
# Per-item record (local, never committed): <item>\ppm-filing.json
#   values  : pi, release, dev, reviewer, title          (asked once, then reused)
#   complete: at, files { CR, TC, MS = source sha256 }, targets { CR, TC, MS = filed copy sha256 }
#   l6      : at, files { L6 }, targets { L6 }
#   deferred: complete / l6 = "<note> (<time>)"          (the dev explicitly said "not now")
#   pending : 'xlsx:Complete', 'log:L6', ...             (workbook locked / story log push failed: retried on the next run)

$script:PpmAutoSub = @{ CR = 'PPM\CodeReview'; TC = 'PPM\TestCases'; MS = 'ManualSteps'; L6 = 'PPM\L6-Attestation' }
$script:PpmAutoLabel = @{ CR = 'human code review (PPM\CodeReview)'; TC = 'test case file (PPM\TestCases)'; MS = 'manual steps (ManualSteps; the story is flagged manual steps = yes)'; L6 = 'L6 test attestation (PPM\L6-Attestation)' }

function Get-PpmFilingPath([string]$id) {
    $d = ''
    try { $d = Find-ItemDir $id } catch { $d = '' }
    if (-not $d) { return '' }
    return (Join-Path $d 'ppm-filing.json')
}

function ConvertTo-PlainHash($o) {
    $h = @{}
    if ($null -eq $o) { return $h }
    if ($o -is [System.Collections.IDictionary]) { foreach ($k in @($o.Keys)) { $h[[string]$k] = $o[$k] }; return $h }
    foreach ($p in @($o.PSObject.Properties)) { $h[$p.Name] = $p.Value }
    return $h
}

function New-PpmFilingRecord {
    return @{ pi = ''; release = ''; dev = ''; reviewer = ''; title = ''; complete = @{}; l6 = @{}; deferred = @{}; pending = @(); lastRun = ''; lastResult = '' }
}

function Read-PpmFiling([string]$id) {
    $r = New-PpmFilingRecord
    $p = Get-PpmFilingPath $id
    if (-not $p -or -not (Test-Path -LiteralPath $p)) { return $r }
    try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { return $r }
    foreach ($k in @('pi', 'release', 'dev', 'reviewer', 'title', 'lastRun', 'lastResult')) { if ($j.PSObject.Properties[$k] -and $null -ne $j.$k) { $r[$k] = [string]$j.$k } }
    foreach ($k in @('complete', 'l6')) {
        if ($j.PSObject.Properties[$k] -and $null -ne $j.$k) {
            $s = ConvertTo-PlainHash $j.$k
            $s['files'] = ConvertTo-PlainHash $(if ($s.ContainsKey('files')) { $s['files'] } else { $null })
            $s['targets'] = ConvertTo-PlainHash $(if ($s.ContainsKey('targets')) { $s['targets'] } else { $null })
            $r[$k] = $s
        }
    }
    if ($j.PSObject.Properties['deferred'] -and $null -ne $j.deferred) { $r['deferred'] = ConvertTo-PlainHash $j.deferred }
    if ($j.PSObject.Properties['pending'] -and $null -ne $j.pending) { $r['pending'] = @($j.pending | ForEach-Object { [string]$_ } | Where-Object { $_ }) }
    return $r
}

function Write-PpmFiling([string]$id, $rec) {
    $p = Get-PpmFilingPath $id
    if (-not $p) { return }
    $o = [ordered]@{}
    foreach ($k in @('pi', 'release', 'dev', 'reviewer', 'title')) { $o[$k] = [string]$rec[$k] }
    foreach ($k in @('complete', 'l6')) {
        $s = $rec[$k]
        if ($s -and $s.Count) { $o[$k] = [ordered]@{ at = [string]$s['at']; files = $s['files']; targets = $s['targets'] } } else { $o[$k] = @{} }
    }
    $o['deferred'] = $rec['deferred']
    $o['pending'] = @($rec['pending'])
    $o['lastRun'] = [string]$rec['lastRun']
    $o['lastResult'] = [string]$rec['lastResult']
    $json = $o | ConvertTo-Json -Depth 6
    [System.IO.File]::WriteAllText($p, $json, (New-Object System.Text.UTF8Encoding($false)))
}

function Get-PpmAutoSource([string]$itemDir, [string]$type) {
    if (-not $itemDir) { return '' }
    $f = @(Get-PpmFiles $itemDir $script:PpmAutoSub[$type] | Sort-Object LastWriteTime -Descending)
    if ($f.Count) { return $f[0].FullName }
    return ''
}

function Test-PpmAutoOn {
    $c = Get-KitConfig
    if ($c.Contains('ppmAutoFile') -and [string]$c['ppmAutoFile'] -match '^(?i)(false|0|no|off)$') { return $false }
    return $true
}

function Get-PpmFilingState([string]$id) {
    # What PPM filing this item needs now. Block = Signoff / Merged must wait (like RELEASE ROW due).
    $s = @{ Id = $id; Applies = $false; Reached = $false; CompleteDue = $false; CompleteReady = $false; CompleteMissing = @(); CompleteFiled = $false
        L6Due = $false; L6Filed = $false; L6Waiting = $false; Deferred = @(); Pending = @(); Block = $false; Sources = @{}; Record = $null }
    $d = ''
    try { $d = Find-ItemDir $id } catch { $d = '' }
    if (-not $d) { return $s }
    if (-not (Test-PhaseItem $id)) { return $s }
    $s.Applies = $true
    $ph = Read-ItemPhases $id
    $rec = Read-PpmFiling $id
    $s.Record = $rec
    $src = @{}
    foreach ($t in @('CR', 'TC', 'MS', 'L6')) { $src[$t] = Get-PpmAutoSource $d $t }
    $s.Sources = $src
    $manual = $false
    try { $dec = Read-ItemDecisions $id; if ($dec -and $dec.manualSteps.value -eq 'yes') { $manual = $true } } catch { }
    $s.Reached = ($ph['devcomplete'].status -eq 'done' -or $ph['testcomplete'].status -eq 'done' -or $ph['merged'].status -eq 'done' -or $ph['deployed'].status -eq 'done')
    $miss = @()
    if (-not $src['CR']) { $miss += 'CR' }
    if (-not $src['TC']) { $miss += 'TC' }
    if ($manual -and -not $src['MS']) { $miss += 'MS' }
    $s.CompleteMissing = $miss
    $s.CompleteReady = ($miss.Count -eq 0)
    $filed = $false
    $c = $rec['complete']
    if ($c -and $c.Count -and $c['at']) {
        $filed = $true
        foreach ($t in @('CR', 'TC', 'MS')) {
            if (-not $src[$t]) { continue }
            $h = ''; try { $h = Get-FileHashText $src[$t] } catch { $h = '' }
            if (-not $c['files'].ContainsKey($t) -or [string]$c['files'][$t] -ne $h) { $filed = $false }
        }
        if ($manual -and -not $c['files'].ContainsKey('MS')) { $filed = $false }
    }
    $s.CompleteFiled = $filed
    $df = $rec['deferred']
    if ($df.ContainsKey('complete') -and $df['complete']) { $s.Deferred += 'complete' }
    if ($df.ContainsKey('l6') -and $df['l6']) { $s.Deferred += 'l6' }
    $s.CompleteDue = ($s.Reached -and -not $filed -and $s.Deferred -notcontains 'complete')
    $l6f = $false
    $l = $rec['l6']
    if ($src['L6'] -and $l -and $l.Count -and $l['at']) {
        $h = ''; try { $h = Get-FileHashText $src['L6'] } catch { $h = '' }
        if ($l['files'].ContainsKey('L6') -and [string]$l['files']['L6'] -eq $h) { $l6f = $true }
    }
    $s.L6Filed = $l6f
    $s.L6Due = ([bool]$src['L6'] -and -not $l6f -and $s.Deferred -notcontains 'l6')
    $s.L6Waiting = ($ph['deployed'].status -eq 'done' -and -not $src['L6'] -and $s.Deferred -notcontains 'l6')
    $s.Pending = @($rec['pending'])
    $s.Block = $s.CompleteDue
    return $s
}

function Get-PpmFilingLines($s) {
    # Short status lines for Status / Next / Kit-Health (no action).
    $out = @()
    if (-not $s.Applies) { return $out }
    $id = $s.Id
    if ($s.CompleteDue) {
        if ($s.CompleteReady) { $out += ('PPM FILING due: ' + $id + ' - CR/TC' + $(if ($s.Sources['MS']) { '/manual steps' } else { '' }) + ' not filed yet. The kit files them on its own on the next Pipeline run; if it asks for a value, ask the dev that ONE question, then: tools\Invoke-PpmFiling.ps1 -Id ' + $id + ' -Pi .. -Reviewer .. (never ask "should I file the docs?"). Signoff/Merged wait until filed.') }
        else { $out += ('PPM FILING due: ' + $id + ' - waiting for: ' + ((@($s.CompleteMissing | ForEach-Object { $script:PpmAutoLabel[$_] })) -join '; ') + '. Get the file from the dev/reviewer and put it there; the kit files it on its own. Signoff/Merged wait until filed (or the dev explicitly defers: tools\Invoke-PpmFiling.ps1 -Id ' + $id + ' -Defer Complete -UserOk -Note "user: defer PPM filing <why> <time>").') }
    }
    if ($s.L6Due) { $out += ('PPM FILING due (L6): ' + $id + ' - L6 results are in PPM\L6-Attestation but not filed yet; the kit files them on its own (-Stage L6).') }
    elseif ($s.L6Waiting) { $out += ('PPM L6 waiting: ' + $id + ' is deployed but has no L6 test attestation in PPM\L6-Attestation yet. When the dev has it, save it there; the kit files it on its own.') }
    if (@($s.Pending).Count) { $out += ('PPM retry pending: ' + $id + ' - ' + (@($s.Pending) -join ', ') + ' (workbook locked or story log push failed; retried automatically on the next run - do not hand it to the dev).') }
    return $out
}

function Invoke-ItemPpmFiling {
    # File what is due for one item (File-PpmDocs -Auto). Returns @{ Lines; Filed; Asked; State }.
    param([string]$Id, [hashtable]$Extra = @{}, [string]$ToolsDir = $PSScriptRoot)
    $res = @{ Lines = @(); Filed = @(); Asked = $false; State = $null }
    $s = Get-PpmFilingState $Id
    if (-not $s.Applies) { $res.State = $s; return $res }
    $stages = New-Object System.Collections.Generic.List[string]
    if ($s.CompleteDue -and $s.CompleteReady) { $stages.Add('Complete') }
    if ($s.L6Due) { $stages.Add('L6') }
    foreach ($pd in @($s.Pending)) { $pst = ($pd -split ':')[-1]; if ($pst -and -not $stages.Contains($pst)) { $stages.Add($pst) } }
    $script_ = Join-Path $ToolsDir 'File-PpmDocs.ps1'
    foreach ($st in $stages) {
        $a = @{ Story = $Id; Stage = $st; Auto = $true }
        foreach ($k in @($Extra.Keys)) { if ($null -ne $Extra[$k] -and [string]$Extra[$k] -ne '') { $a[$k] = $Extra[$k] } }
        $out = @()
        $code = 0
        try {
            $global:LASTEXITCODE = 0
            $out = @(& $script_ @a 2>&1 | ForEach-Object { [string]$_ })
            $code = $LASTEXITCODE
        } catch { $out += ('[PPM] filing ' + $Id + ' (' + $st + ') failed: ' + $_.Exception.Message); $code = 1 }
        $res.Lines += $out
        if (@($out | Where-Object { $_ -match '^AGENT: (CONFIRM-|ASK-|PPM-INPUT|SETUP-TEAM-PPM-FOLDER)' }).Count) { $res.Asked = $true }
        if ($code -eq 0) { $res.Filed += $st }
    }
    if ($s.CompleteDue -and -not $s.CompleteReady) { $res.Lines += (Get-PpmFilingLines $s) }
    $res.State = Get-PpmFilingState $Id
    return $res
}
