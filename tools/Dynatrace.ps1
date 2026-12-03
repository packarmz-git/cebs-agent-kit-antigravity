<#
.SYNOPSIS
  Dynatrace check for a test execution (1.1.21; 1.1.22 Grail + browser fallback): ONE call reports ERROR/WARN logs and
  problems for the test window on the target host (read-only; L1-L6 only, never Prod).
.DESCRIPTION
  Actions:
    Check (default) - picks the first credential present (never printed or written):
      DT_TOKEN (classic API token)    -> Environment API v2 on https://<env>.live.dynatrace.com: entities, problems,
                                         logs/search, events (scopes entities.read problems.read logs.read events.read).
      DT_PLATFORM_TOKEN (platform)    -> Grail DQL: POST <apps>/platform/storage/query/v1/query:execute (filterSegments
                                         for the NPE pcf-fedex-eai segment by default), GET query:poll
      DT_CLIENT_ID + DT_CLIENT_SECRET -> same, Bearer from https://sso.dynatrace.com/sso/oauth2/token (client credentials;
                                         config dtAccountUuid -> resource urn:dtaccount:<uuid>). Scopes storage:logs:read
                                         storage:events:read storage:buckets:read (storage:entities:read).
      none                            -> BROWSER FALLBACK (exit 0): prints the DQL, a Notebooks link and the steps for the
                                         agent's Playwright browser; writes dt-<stamp>-<env>.dql; then run Summarize.
    Summarize -InputFile <file> - same summary from rows saved from the browser (CSV / TSV / JSON export / pasted text).
    Start / Stop - mark the test window (Api-Case / New-ApiCase mark it automatically). Window - print it.
  Output: counts by severity, problems in the window, entries matching -CaseId / -Correlation FIRST, top distinct error
  signatures (ids, timestamps, numbers stripped) with first / last seen. Files: <item>\dynatrace\ (or work\_shared\dynatrace\)
  dt-<stamp>-<env>.md + .json.
  Window: -Start/-End, -Since <min>, else the last marked window (+/- -PadMin 2), else the last 15 min.
  Host: -HostName, else the window's host, else config dtHosts.<env>, else the Pega URL host.
  Base: URL list 'Dynatrace <env>' / 'Dynatrace', else config dtBaseUrl (https://<env>.apps.dynatrace.com; the classic API
  uses <env>.live.dynatrace.com; Managed https://<host>/e/<env-id> is classic only).
  Exit: 0 done / fallback printed, 2 refused (Prod), 3 setup missing, 4 credential rejected / missing scope, 5 HTTP error.
.EXAMPLE
  .\tools\Dynatrace.ps1 Check -Env L3 -CaseId S-12345 -Item B-1234567
  .\tools\Dynatrace.ps1 Summarize -InputFile work\...\dynatrace\rows.csv -Env L3 -CaseId S-12345 -Item B-1234567
  .\tools\Dynatrace.ps1 Start -Env L3 -Item B-1234567 -CaseId S-12345
#>
param(
    [Parameter(Position = 0)][ValidateSet('Check', 'Summarize', 'Start', 'Stop', 'Window')][string]$Action = 'Check',
    [ValidateSet('', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')][string]$Env = '',
    [string]$Start = '', [string]$End = '', [int]$Since = 0, [int]$PadMin = 2,
    [Alias('Machine', 'Server')][string]$HostName = '',
    [string]$CaseId = '', [string[]]$Correlation = @(),
    [Alias('Story', 'Id')][string]$Item = '', [string]$InputFile = '',
    [int]$MaxItems = 200, [int]$MaxPages = 5, [int]$Top = 8, [switch]$NoEvents, [int]$TimeoutSec = 60,
    [string]$Agent = 'qa'
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
Assert-NotPaused
$cfg = Get-KitConfig
if ($MaxItems -lt 1) { $MaxItems = 1 }; if ($MaxItems -gt 1000) { $MaxItems = 1000 }
if ($MaxPages -lt 1) { $MaxPages = 1 }; if ($MaxPages -gt 20) { $MaxPages = 20 }
$corr = @(@($CaseId) + @($Correlation | ForEach-Object { ([string]$_).Split(',') }) | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ } | Select-Object -Unique)
$script:Secrets = New-Object System.Collections.Generic.List[string]
$script:Warn = New-Object System.Collections.Generic.List[string]

function Test-DtProd([string]$s) {
    # stricter than the Pega allowlist: a Prod pattern at a word edge on EITHER side counts (pegaprd01, prod-app, app.prd)
    if (-not $s) { return $false }
    foreach ($p in @($cfg.prodHostPatterns)) { if (-not $p) { continue }; $e = [regex]::Escape([string]$p); if ($s -match ('(?i)(^|[^a-z])' + $e) -or $s -match ('(?i)' + $e + '([^a-z]|$)')) { return $true } }
    return $false
}
function Hide-Dt([string]$t) { if (-not $t) { return $t }; foreach ($s in $script:Secrets) { if ($s) { $t = $t.Replace($s, '[REDACTED]') } }; return $t }
function Stop-Dt([int]$code, [string]$msg) { Write-Output (Hide-Secrets (Hide-Dt $msg)); exit $code }
function Get-DtCred([string]$n) {
    $v = Get-UserSecret $n
    if ($v) { $script:Secrets.Add($v) }
    return $v
}
function Get-OutDir { if ($Item -and (Find-ItemDir $Item)) { return (Join-Path (Find-ItemDir $Item) 'dynatrace') }; return (Join-Path (Join-Path (Get-WorkRoot) '_shared') 'dynatrace') }
function ConvertTo-Ms($t) {
    # unix ms / ISO (Grail: up to 9 fraction digits) / local text -> long ms; 0 when unreadable
    if ($null -eq $t) { return 0L }
    if ($t -is [DateTime] -or $t -is [DateTimeOffset]) { return ([DateTimeOffset]$t).ToUnixTimeMilliseconds() }
    $s = ([string]$t).Trim().Trim('"')
    if ($s -match '^\d{12,13}$') { return [long]$s }
    $s = $s -replace '(\.\d{7})\d+', '$1'
    $d = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParse($s, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeLocal, [ref]$d)) { return $d.ToUnixTimeMilliseconds() }
    return 0L
}
function Get-Level([string]$s) {
    $u = ([string]$s).Trim().ToUpperInvariant()
    if ($u -match '^(SEVERE|FATAL|CRITICAL|ERR|ERROR)$') { return 'ERROR' }
    if ($u -match '^(WARN|WARNING)$') { return 'WARN' }
    if ($u) { return $u }; return 'NONE'
}

# ---- window markers
if ($Action -eq 'Window') { $w = Read-TestWindow; if ($w) { Write-Output (($w | ConvertTo-Json -Depth 4)) } else { Write-Output 'No test window marked yet (tools\Dynatrace.ps1 Start -Env L?).' }; exit 0 }
if ($Action -eq 'Start' -or $Action -eq 'Stop') {
    if (-not $Env) { Stop-Dt 3 'Give -Env L1..L6.' }
    if (Test-DtProd $HostName) { Stop-Dt 2 "REFUSED: host '$HostName' matches a Prod pattern - the kit never touches Prod." }
    if ($Action -eq 'Start') { Save-TestWindow -Env $Env -Item $Item -HostName $HostName -Correlation $corr -Start 'now' -End '' -Source 'Start' }
    else { Save-TestWindow -Env $Env -Item $Item -HostName $HostName -Correlation $corr -Start '' -End 'now' -Source 'Stop' }
    $w = Read-TestWindow
    Write-Output ("[Dynatrace] test window {0}: {1} start {2}{3}" -f $Action.ToLower(), $Env, (Get-JsonText $w 'startText'), $(if ((Get-JsonText $w 'endText')) { ' end ' + (Get-JsonText $w 'endText') } else { '' }))
    exit 0
}

# ---- summary (shared by Check and Summarize). Logs: ts (ms), status, content. Problems: id status severity title start end.
function Get-DtSignature([string]$msg) {
    $l = ([string]$msg -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1); if (-not $l) { $l = '' }
    $l = $l -replace '\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}([.,]\d+)?)?(Z|[+-]\d{2}:?\d{2})?', '<ts>'
    $l = $l -replace '\b\d{1,2}:\d{2}:\d{2}([.,]\d+)?\b', '<ts>'
    $l = $l -replace '(?i)\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b', '<id>'
    $l = $l -replace '(?i)\b0x[0-9a-f]+\b', '<hex>'
    $l = $l -replace '(?i)\b(?=[0-9a-f]*\d)(?=[0-9a-f]*[a-f])[0-9a-f]{12,}\b', '<hex>'
    $l = $l -replace '\b\d{1,3}(\.\d{1,3}){3}\b', '<ip>'
    $l = $l -replace '\b([A-Za-z]{1,4}-)\d+\b', '$1#'
    $l = $l -replace '\d+', '#'
    $l = ($l -replace '\s+', ' ').Trim()
    if ($l.Length -gt 160) { $l = $l.Substring(0, 160) }
    return $l
}
function Get-DtTime($ms) { try { if (-not [long]$ms) { return '?' }; return [DateTimeOffset]::FromUnixTimeMilliseconds([long]$ms).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss zzz') } catch { return [string]$ms } }
function Test-Corr([string]$t) { foreach ($c in $corr) { if ($t.IndexOf($c, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $c } }; return '' }
function Write-DtReport($logs, $probs, $evs, [string]$hostText, [string]$winText, [bool]$capped, [string]$mode, $rawExtra) {
    $sev = [ordered]@{}; $sigs = [ordered]@{}; $flagged = New-Object System.Collections.Generic.List[object]
    foreach ($g in @($logs | Where-Object { $null -ne $_ })) {
        $st = [string]$g.status; $txt = Hide-Dt ([string]$g.content); $ts = [long]$g.ts
        if ($sev.Contains($st)) { $sev[$st]++ } else { $sev[$st] = 1 }
        $k = $st + ' | ' + (Get-DtSignature $txt)
        if (-not $sigs.Contains($k)) { $sigs[$k] = @{ n = 0; first = $ts; last = $ts; sample = $txt; corr = '' } }
        $s = $sigs[$k]; $s['n'] = $s['n'] + 1; if ($ts -and ($ts -lt $s['first'] -or -not $s['first'])) { $s['first'] = $ts }; if ($ts -gt $s['last']) { $s['last'] = $ts }
        $hit = Test-Corr $txt
        if ($hit) { $s['corr'] = $hit; if ($flagged.Count -lt 5) { $one = ($txt -split "`r?`n")[0]; if ($one.Length -gt 220) { $one = $one.Substring(0, 220) + '...' }; $flagged.Add(("{0} {1} [{2}] {3}" -f (Get-DtTime $ts), $st, $hit, $one)) } }
    }
    $sorted = @($sigs.Keys | Sort-Object @{ Expression = { if ($sigs[$_]['corr']) { 0 } else { 1 } } }, @{ Expression = { $sigs[$_]['n'] }; Descending = $true })
    $pl = @(); foreach ($p in @($probs | Where-Object { $null -ne $_ })) { $pl += ("{0} {1} {2} {3} ({4}{5})" -f $p.id, $p.status, $p.severity, (Hide-Dt ([string]$p.title)), (Get-DtTime $p.start), $(if ([string]$p.end -eq '-1' -or -not $p.end) { ' - open' } else { ' - ' + (Get-DtTime $p.end) })) }
    $evt = [ordered]@{}; foreach ($e in @($evs | Where-Object { $null -ne $_ })) { $t = [string]$e.type; if (-not $t) { $t = 'EVENT' }; if ($evt.Contains($t)) { $evt[$t]++ } else { $evt[$t] = 1 } }
    $errN = 0; if ($sev.Contains('ERROR')) { $errN = $sev['ERROR'] }
    $verdict = $(if ($flagged.Count) { 'ERRORS RELATED TO THE TEST' } elseif ($errN -or @($probs).Count) { 'errors in the window (none matched the test ids)' } else { 'clean - no ERROR logs or problems in the window' })
    $L = New-Object System.Collections.Generic.List[string]
    $L.Add("[Dynatrace] $Env $verdict ($mode)")
    if ($winText) { $L.Add("Window: $winText; host: $hostText") }
    if ($corr.Count) { $L.Add("Test ids: $($corr -join ', ')") }
    $L.Add(("Logs: {0}{1}; problems: {2}; events: {3}" -f $(if ($sev.Count) { (@($sev.Keys | ForEach-Object { "$_ $($sev[$_])" })) -join ', ' } else { '0 ERROR/WARN' }), $(if ($capped) { " (capped at $MaxItems)" } else { '' }), @($probs).Count, $(if ($null -eq $evs) { 'n/a' } elseif ($evt.Count) { (@($evt.Keys | ForEach-Object { "$_ $($evt[$_])" })) -join ', ' } else { '0' })))
    if ($flagged.Count) { $L.Add('Matching the test ids (first):'); foreach ($f in $flagged) { $L.Add('  ! ' + $f) } }
    if ($pl.Count) { $L.Add('Problems in the window:'); foreach ($x in @($pl | Select-Object -First 5)) { $L.Add('  - ' + $x) } }
    if ($sorted.Count) {
        $L.Add("Top error signatures ($($sorted.Count) distinct):")
        foreach ($k in @($sorted | Select-Object -First $Top)) { $s = $sigs[$k]; $L.Add(("  {0}x {1}{2} [first {3}, last {4}]" -f $s['n'], $(if ($s['corr']) { '! ' } else { '' }), $k, (Get-DtTime $s['first']), (Get-DtTime $s['last']))) }
    }
    foreach ($w in $script:Warn) { $L.Add('WARN: ' + $w) }
    $outDir = Get-OutDir; Ensure-Dir $outDir | Out-Null
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss'); $ev = $(if ($Env) { $Env } else { 'env' }); $md = Join-Path $outDir "dt-$stamp-$ev.md"; $js = Join-Path $outDir "dt-$stamp-$ev.json"
    $M = New-Object System.Collections.Generic.List[string]
    $M.Add("# Dynatrace check - $ev$(if ($Item) { " - $Item" })"); $M.Add(''); foreach ($x in $L) { $M.Add($x) }
    if ($sorted.Count) { $M.Add(''); $M.Add('## Sample per signature'); foreach ($k in @($sorted | Select-Object -First $Top)) { $sm = ($sigs[$k]['sample'] -split "`r?`n" | Select-Object -First 3) -join ' / '; if ($sm.Length -gt 400) { $sm = $sm.Substring(0, 400) + '...' }; $M.Add("- $k"); $M.Add('  ' + $sm) } }
    $M.Add(''); $M.Add("Raw: $(Split-Path -Leaf $js). Read-only check.")
    Write-TextFile $md (Hide-Secrets (Hide-Dt ($M -join "`n")))
    $raw = [ordered]@{ env = $Env; item = $Item; mode = $mode; window = $winText; correlation = $corr; extra = $rawExtra; problems = @($probs); logs = @(@($logs) | Select-Object -First $MaxItems); events = @(@($evs) | Select-Object -First 100); warnings = $script:Warn.ToArray() }
    Write-TextFile $js (Hide-Secrets (Hide-Dt ((([pscustomobject]$raw) | ConvertTo-Json -Depth 8))))
    if ($Item -and (Find-ItemDir $Item)) { Add-ItemJournal $Item (Resolve-AgentKey $Agent) 'dynatrace' ("$Env $mode check: $verdict. Files: dynatrace/$(Split-Path -Leaf $md). [AI-assisted]") }
    $L.Add("Report: $md")
    Write-Output (Hide-Secrets (Hide-Dt ($L -join "`n")))
}

# ---- Summarize: rows saved from the browser (CSV / TSV / JSON / pasted text)
if ($Action -eq 'Summarize') {
    if (-not $InputFile -or -not (Test-Path -LiteralPath $InputFile)) { Stop-Dt 3 "Give -InputFile <rows file saved from the Dynatrace browser> (CSV, TSV, JSON export or pasted text)." }
    $raw = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $InputFile).ProviderPath)
    function Get-Prop($o, [string[]]$names) { foreach ($n in $names) { foreach ($p in $o.PSObject.Properties) { if ($p.Name -ieq $n -and $null -ne $p.Value -and [string]$p.Value -ne '') { return $p.Value } } }; return $null }
    function ConvertTo-Row($o) {
        $c = Get-Prop $o @('content', 'message', 'msg', 'text', 'log'); if ($null -eq $c) { return $null }
        $lv = Get-Prop $o @('loglevel', 'status', 'level', 'severity', 'log.level')
        if (-not $lv) { $lv = $(if ([string]$c -match '\b(SEVERE|ERROR|FATAL)\b') { 'ERROR' } elseif ([string]$c -match '\bWARN(ING)?\b') { 'WARN' } else { '' }) }
        return [pscustomobject]@{ ts = (ConvertTo-Ms (Get-Prop $o @('timestamp', 'time', '@timestamp', 'date'))); status = (Get-Level $lv); content = [string]$c }
    }
    $rows = New-Object System.Collections.Generic.List[object]; $fmt = 'text'; $t = $raw.TrimStart([char]0xFEFF).Trim()
    if ($t.StartsWith('[') -or $t.StartsWith('{')) {
        $fmt = 'json'; $j = $null; try { $j = $t | ConvertFrom-Json } catch { Stop-Dt 3 "Input looks like JSON but does not parse: $($_.Exception.Message)" }
        $recs = $j
        foreach ($path in @('records', 'results', 'logs')) { if ($j -and -not ($j -is [array]) -and $j.PSObject.Properties[$path]) { $recs = $j.$path } }
        if ($j -and -not ($j -is [array]) -and $j.PSObject.Properties['result'] -and $j.result.PSObject.Properties['records']) { $recs = $j.result.records }
        foreach ($o in @($recs)) { if ($null -ne $o) { $r = ConvertTo-Row $o; if ($r) { $rows.Add($r) } } }
    } else {
        $lines = @($t -split "`r?`n" | Where-Object { $_.Trim() })
        $hdr = $(if ($lines.Count) { $lines[0] } else { '' })
        $delim = $(if ($hdr.Contains("`t")) { "`t" } elseif ($hdr -match '(?i)(^|,|;)"?(content|message)"?(,|;|$)') { $(if ($hdr.Contains(';') -and -not $hdr.Contains(',')) { ';' } else { ',' }) } else { '' })
        if ($delim -and $hdr -match '(?i)\b(content|message)\b') {
            $fmt = $(if ($delim -eq "`t") { 'tsv' } else { 'csv' })
            foreach ($o in @($lines | ConvertFrom-Csv -Delimiter $delim)) { $r = ConvertTo-Row $o; if ($r) { $rows.Add($r) } }
        } else {
            foreach ($ln in $lines) {
                $m = [regex]::Match($ln, '^(?<ts>\d{4}-\d{2}-\d{2}[T ][\d:.,]+(Z|[+-]\d{2}:?\d{2})?)?\s*\|?\s*(?<lv>SEVERE|ERROR|FATAL|WARNING|WARN)?\s*\|?\s*(?<msg>.*)$')
                $lv = $m.Groups['lv'].Value; $msg = $m.Groups['msg'].Value
                if (-not $lv) { $lv = $(if ($ln -match '\b(SEVERE|ERROR|FATAL)\b') { 'ERROR' } elseif ($ln -match '\bWARN(ING)?\b') { 'WARN' } else { '' }) }
                if (-not $lv) { continue }
                $rows.Add([pscustomobject]@{ ts = (ConvertTo-Ms ($m.Groups['ts'].Value -replace ',', '.')); status = (Get-Level $lv); content = $msg })
            }
        }
    }
    $rows = @($rows | Where-Object { $_.status -eq 'ERROR' -or $_.status -eq 'WARN' } | Select-Object -First $MaxItems)
    $tsl = @($rows | Where-Object { $_.ts } | ForEach-Object { $_.ts } | Sort-Object)
    $wt = $(if ($tsl.Count) { "$(Get-DtTime $tsl[0]) -> $(Get-DtTime $tsl[-1]) (rows)" } else { '' })
    Write-DtReport $rows @() $null $(if ($HostName) { $HostName } else { 'from the browser query' }) $wt $false "browser export, $fmt, $($rows.Count) rows" ([ordered]@{ inputFile = (Split-Path -Leaf $InputFile) })
    exit 0
}

# ---- Check: window
$win = Read-TestWindow
if (-not $Env -and $win) { $Env = Get-JsonText $win 'env' }
if (-not $Env) { Stop-Dt 3 'Give -Env L1..L6 (no test window marked yet).' }
$useWin = ($win -and (Get-JsonText $win 'env') -eq $Env -and (Get-JsonText $win 'startMs') -and -not $Start -and $Since -le 0)
function ConvertTo-Dto([string]$t, [string]$what) {
    $d = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParse($t, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::AssumeLocal, [ref]$d)) { return $d }
    Stop-Dt 3 "Cannot read -$what '$t' (use e.g. 2026-11-11 10:05 or 2026-11-11T10:05:00-05:00)."
}
$now = [DateTimeOffset]::Now; $winNote = ''
if ($Start) { $from = ConvertTo-Dto $Start 'Start'; $to = $(if ($End) { ConvertTo-Dto $End 'End' } else { $now }); $winNote = 'given' }
elseif ($Since -gt 0) { $from = $now.AddMinutes(-$Since); $to = $now; $winNote = "last $Since min" }
elseif ($useWin) {
    $from = [DateTimeOffset]::FromUnixTimeMilliseconds([long](Get-JsonText $win 'startMs')).ToLocalTime().AddMinutes(-$PadMin)
    $we = Get-JsonText $win 'endMs'; $to = $(if ($we) { [DateTimeOffset]::FromUnixTimeMilliseconds([long]$we).ToLocalTime().AddMinutes($PadMin) } else { $now })
    if ($to -gt $now) { $to = $now }
    $winNote = "last test window (+/- $PadMin min, $(Get-JsonText $win 'source'))"
    if (-not $Item) { $Item = Get-JsonText $win 'item' }
    if (-not $HostName) { $HostName = Get-JsonText $win 'host' }
    if ($win.PSObject.Properties['correlation']) { $corr = @(@($corr) + @($win.correlation | ForEach-Object { [string]$_ }) | Where-Object { $_ } | Select-Object -Unique) }
} else { $from = $now.AddMinutes(-15); $to = $now; $winNote = 'no window marked: last 15 min' }
if ($to -le $from) { Stop-Dt 3 'The window end is before its start.' }
$fromMs = [string]$from.ToUnixTimeMilliseconds(); $toMs = [string]$to.ToUnixTimeMilliseconds()
$fromIso = $from.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ'); $toIso = $to.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
$winText = ("{0} -> {1} ({2})" -f $from.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss zzz'), $to.ToLocalTime().ToString('HH:mm:ss'), $winNote)

# ---- base URLs (never Prod): apps (Grail / UI) and live (classic API v2)
$base = ''
foreach ($n in @("Dynatrace $Env", 'Dynatrace')) { $f = Find-RegistryUrl $n; if ($f -and $f.entry.url) { $base = [string]$f.entry.url; break } }
if (-not $base) { try { $dtf = Get-CredFileDynatrace; if ($dtf -and $dtf.tenantUrl) { $base = [string]$dtf.tenantUrl } } catch { } }
if (-not $base) { $base = [string]$cfg.dtBaseUrl }
$base = $base.Trim()
if (-not $base) {
    Stop-Dt 3 ("UNKNOWN URL 'Dynatrace $Env'. Ask the user once (https://<env-id>.apps.dynatrace.com, or Managed https://<host>/e/<env-id>), then:`n  tools\Memory.ps1 Url -Set -Name `"Dynatrace $Env`" -Url https://... -Agent $Agent -AllowHost   (or config dtBaseUrl when one environment serves L1-L6)")
}
$base = $base.TrimEnd('/') -replace '(?i)/api(/v[12])?(/.*)?$', '' -replace '(?i)/(ui|platform|#).*$', ''
if ($base -notmatch '^(?i)https://[^\s/?#@]+(/e/[A-Za-z0-9-]+)?$') { Stop-Dt 3 "Dynatrace base URL '$base' is not https://<host>[/e/<env-id>]." }
$dtHost = Get-UrlHost $base
if (Test-DtProd $dtHost) { Stop-Dt 2 "REFUSED: Dynatrace host '$dtHost' matches a Prod pattern - the kit never touches Prod." }
$appsBase = ''; $liveBase = $base
if ($base -match '(?i)^https://([a-z0-9-]+)\.(apps|live)\.dynatrace\.com$') { $appsBase = 'https://' + $Matches[1].ToLower() + '.apps.dynatrace.com'; $liveBase = 'https://' + $Matches[1].ToLower() + '.live.dynatrace.com' }

# ---- target host(s)
$hostNames = @()
if ($HostName) { $hostNames = @($HostName.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
if (-not $hostNames.Count) {
    try { $dtf = Get-CredFileDynatrace; if ($dtf -and $dtf.hosts.Contains($Env) -and $dtf.hosts[$Env]) { $hostNames = @($dtf.hosts[$Env].Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }) } } catch { }
}
if (-not $hostNames.Count -and $cfg.Contains('dtHosts') -and $cfg.dtHosts -and $cfg.dtHosts.PSObject.Properties[$Env]) { $hostNames = @($cfg.dtHosts.$Env | ForEach-Object { [string]$_ } | Where-Object { $_ }) }
$hostSrc = 'given'
if (-not $hostNames.Count) { $pu = Get-PegaEnvUrl $Env; if ($pu) { $hostNames = @(Get-UrlHost $pu); $hostSrc = "Pega URL of $Env" } }
foreach ($h in $hostNames) { if (Test-DtProd $h) { Stop-Dt 2 "REFUSED: host '$h' matches a Prod pattern - the kit never touches Prod." } }

# ---- DQL (Grail API and browser fallback)
function Esc([string]$s) { return ($s -replace '\\', '\\' -replace '"', '\"') }
$hostShort = @($hostNames | ForEach-Object { $_.Split('.')[0] } | Where-Object { $_ } | Select-Object -Unique)
$hf = ''; if ($hostShort.Count) { $hf = "`n| filter " + ((@($hostShort | ForEach-Object { 'contains(host.name, "' + (Esc $_) + '", caseSensitive:false)' })) -join ' or ') }
$cf = ''; if ($corr.Count) { $cf = "`n// | filter " + ((@($corr | ForEach-Object { 'contains(content, "' + (Esc $_) + '", caseSensitive:false)' })) -join ' or ') + '   // uncomment: only this test' }
$dqlLogs = "fetch logs, from:`"$fromIso`", to:`"$toIso`"`n| filter in(loglevel, {`"ERROR`", `"WARN`", `"SEVERE`"}) or in(status, {`"ERROR`", `"WARN`"})$hf$cf`n| fields timestamp, loglevel, status, host.name, content`n| sort timestamp desc`n| limit $MaxItems"
$script:DtSeg = $null
try { $script:DtSeg = Get-CredFileDynatrace } catch { }
$dqlProb = "fetch dt.davis.problems, from:`"$fromIso`", to:`"$toIso`"`n| fields timestamp, display_id, event.status, event.category, event.name, event.start, event.end`n| sort timestamp desc`n| limit 50"

# ---- credentials (first present wins; never printed)
$classic = Get-DtCred 'DT_TOKEN'; $platform = Get-DtCred 'DT_PLATFORM_TOKEN'; $cid = Get-DtCred 'DT_CLIENT_ID'; $csec = Get-DtCred 'DT_CLIENT_SECRET'
$mode = $(if ($classic) { 'classic' } elseif ($platform -and $appsBase) { 'platform' } elseif ($cid -and $csec -and $appsBase) { 'oauth' } else { 'browser' })
try { if ([System.Net.WebRequest]::DefaultWebProxy) { [System.Net.WebRequest]::DefaultWebProxy.Credentials = [System.Net.CredentialCache]::DefaultNetworkCredentials } } catch { }
function Get-HttpErr($e) {
    $st = 0; try { $st = [int]$e.Exception.Response.StatusCode } catch { }
    $m = [string]$e.Exception.Message; try { if ($e.ErrorDetails -and $e.ErrorDetails.Message) { $m += ' ' + $e.ErrorDetails.Message } } catch { }
    if (-not $st -and $m -match '\b(40[0-9]|50[0-9])\b') { $st = [int]$Matches[1] }
    $m = (Hide-Secrets (Hide-Dt $m)) -replace '(?i)(api-token|bearer)\s+\S+', '$1 [REDACTED]'
    if ($m.Length -gt 300) { $m = $m.Substring(0, 300) + '...' }
    return @{ status = $st; err = $m }
}

# ---- BROWSER FALLBACK (no credential): DQL + link + steps for the agent's Playwright browser
if ($mode -eq 'browser') {
    $ui = $(if ($appsBase) { $appsBase } else { $base })
    $intent = '{"dt.query":' + (ConvertTo-Json $dqlLogs -Compress) + '}'
    $link = $ui + '/ui/intent/dynatrace.notebooks/view-query#' + [Uri]::EscapeDataString($intent)
    $outDir = Get-OutDir; Ensure-Dir $outDir | Out-Null
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss'); $qf = Join-Path $outDir "dt-$stamp-$Env.dql"; $rf = Join-Path $outDir "dt-$stamp-$Env-rows.csv"
    Write-TextFile $qf ("// Dynatrace $Env test window $winText`n" + $dqlLogs + "`n`n// problems in the window (second query)`n" + $dqlProb + "`n")
    $B = New-Object System.Collections.Generic.List[string]
    $B.Add("[Dynatrace] $Env BROWSER FALLBACK - no Dynatrace token on this PC (DT_TOKEN / DT_PLATFORM_TOKEN / DT_CLIENT_ID+SECRET).")
    $B.Add("Window: $winText; host: $(if ($hostNames.Count) { $hostNames -join ', ' } else { 'unknown (all hosts - pass -HostName)' })")
    if ($script:DtSeg -and $script:DtSeg.segmentId) {
        $B.Add(("Segment (select in the UI if asked): {0} id={1}, {2}={3}" -f $(if ($script:DtSeg.segmentName) { $script:DtSeg.segmentName } else { 'segment' }), $script:DtSeg.segmentId, $script:DtSeg.segmentVariable, $script:DtSeg.segmentValue))
    }
    if ($corr.Count) { $B.Add("Test ids: $($corr -join ', ')") }
    $B.Add("DQL ($(Split-Path -Leaf $qf)):"); foreach ($x in ($dqlLogs -split "`n")) { $B.Add('  ' + $x) }
    $B.Add("Open (Notebooks with the query): $link")
    $B.Add("Steps (playwright browser, the user's SSO session; read-only - never create tokens or change Dynatrace settings):")
    $B.Add("  1 browser_navigate to the link. No query shown -> open $ui/ui/apps/dynatrace.notebooks/ (or the Logs app $ui/ui/apps/dynatrace.logs/), add a DQL section, paste the DQL from the .dql file, Run.")
    $B.Add("  2 Results: download the table as CSV into $rf, or read the rendered rows and write them there (header timestamp,loglevel,content).")
    $B.Add("  3 Summarize: tools\Dynatrace.ps1 Summarize -InputFile `"$rf`" -Env $Env$(if ($corr.Count) { ' -CaseId ' + ($corr -join ',') })$(if ($Item) { ' -Item ' + $Item })")
    $B.Add("  Problems: run the second query in the .dql file; list open problems in the report.")
    $B.Add("API instead: the user fills config.json dynatrace.platformToken (or classicToken / OAuth client); this call then uses it automatically.")
    Write-Output ($B -join "`n")
    exit 0
}

# ---- GRAIL (platform token / OAuth client)
if ($mode -eq 'platform' -or $mode -eq 'oauth') {
    function Get-F($o, [string]$n) { if ($null -eq $o) { return $null }; $p = $o.PSObject.Properties[$n]; if ($p) { return $p.Value }; return $null }   # Grail omits empty fields
    $bearer = $platform
    if ($mode -eq 'oauth') {
        $sso = [string]$cfg['dtSsoUrl']; if (-not $sso) { $sso = 'https://sso.dynatrace.com/sso/oauth2/token' }
        $scope = 'storage:logs:read storage:events:read storage:buckets:read storage:entities:read'
        $body = 'grant_type=client_credentials&client_id=' + [Uri]::EscapeDataString($cid) + '&client_secret=' + [Uri]::EscapeDataString($csec) + '&scope=' + [Uri]::EscapeDataString($scope)
        $acc = [string]$cfg['dtAccountUuid']; try { $dtf = Get-CredFileDynatrace; if ($dtf -and $dtf.accountUuid) { $acc = [string]$dtf.accountUuid } } catch { }; if ($acc) { $body += '&resource=' + [Uri]::EscapeDataString('urn:dtaccount:' + $acc) }
        try { $tr = Invoke-RestMethod -Uri $sso -Method Post -ContentType 'application/x-www-form-urlencoded' -Body $body -TimeoutSec $TimeoutSec -UseBasicParsing; $bearer = [string](Get-F $tr 'access_token') }
        catch { $he = Get-HttpErr $_; Stop-Dt 4 "OAuth token request to $sso failed (HTTP $($he.status)): $($he.err). Check DT_CLIENT_ID / DT_CLIENT_SECRET, the client's scopes ($scope) and config dtAccountUuid." }
        $body = $null
        if (-not $bearer) { Stop-Dt 4 "OAuth token response from $sso has no access_token." }
        $script:Secrets.Add($bearer)
    }
    function Invoke-Dql([string]$what, [string]$q, [string]$needScope) {
        $hd = @{ Authorization = ('Bearer ' + $bearer); Accept = 'application/json' }
        $b = ([pscustomobject][ordered]@{ query = $q; defaultTimeframeStart = $fromIso; defaultTimeframeEnd = $toIso; requestTimeoutMilliseconds = 30000; maxResultRecords = $MaxItems }) | ConvertTo-Json -Compress
        $fs = Get-DtFilterSegmentsJson $script:DtSeg
        if ($fs) { $b = Add-JsonProperty $b 'filterSegments' $fs }
        try {
            $r = Invoke-RestMethod -Uri ($appsBase + '/platform/storage/query/v1/query:execute') -Method Post -Headers $hd -ContentType 'application/json' -Body ([Text.Encoding]::UTF8.GetBytes($b)) -TimeoutSec $TimeoutSec -UseBasicParsing
            $n = 0; $rt = [string](Get-F $r 'requestToken'); if (-not $rt) { $rt = [string](Get-F $r 'request-token') }
            while ([string](Get-F $r 'state') -ne 'SUCCEEDED' -and $n -lt 10) {
                if (@('FAILED', 'CANCELLED', 'RESULT_GONE') -contains [string](Get-F $r 'state') -or -not $rt) { return @{ ok = $false; err = "$what query state $(Get-F $r 'state')" } }
                $n++
                $r = Invoke-RestMethod -Uri ($appsBase + '/platform/storage/query/v1/query:poll?request-token=' + [Uri]::EscapeDataString($rt) + '&request-timeout-milliseconds=10000') -Method Get -Headers $hd -TimeoutSec $TimeoutSec -UseBasicParsing
            }
            if ([string](Get-F $r 'state') -ne 'SUCCEEDED') { return @{ ok = $false; err = "$what query still $(Get-F $r 'state') after $n polls" } }
            $res = Get-F $r 'result'; return @{ ok = $true; records = @($(if ($res) { Get-F $res 'records' })); err = '' }
        } catch {
            $he = Get-HttpErr $_
            if ($he.status -eq 401) { Stop-Dt 4 "Dynatrace rejected the $mode credential (401) - expired or invalid. ($($he.err))" }
            if ($he.status -eq 403) { return @{ ok = $false; err = "403 on $what - missing scope '$needScope' (or no Grail permission)." } }
            return @{ ok = $false; err = "HTTP $($he.status) on ${what}: $($he.err)" }
        }
    }
    $lg = Invoke-Dql 'logs' $dqlLogs 'storage:logs:read storage:buckets:read'
    if (-not $lg.ok) { $script:Warn.Add($lg.err) }
    $pb = Invoke-Dql 'problems' $dqlProb 'storage:events:read'
    if (-not $pb.ok) { $script:Warn.Add($pb.err + ' (optional)') }
    if (-not $lg.ok -and -not $pb.ok) { Stop-Dt $(if ($lg.err -match '^403') { 4 } else { 5 }) ("[Dynatrace] no data: " + ($script:Warn -join ' | ')) }
    $logs = @(); foreach ($r in @($lg.records)) { if ($null -eq $r) { continue }; $lv = [string](Get-F $r 'loglevel'); if (-not $lv) { $lv = [string](Get-F $r 'status') }; $logs += [pscustomobject]@{ ts = (ConvertTo-Ms (Get-F $r 'timestamp')); status = (Get-Level $lv); content = [string](Get-F $r 'content'); host = [string](Get-F $r 'host.name') } }
    $seen = @{}; $probs = @()
    foreach ($r in @($pb.records)) { if ($null -eq $r) { continue }; $pid0 = [string](Get-F $r 'display_id'); if (-not $pid0 -or $seen.ContainsKey($pid0)) { continue }; $seen[$pid0] = 1; $pe = Get-F $r 'event.end'; $probs += [pscustomobject]@{ id = $pid0; status = [string](Get-F $r 'event.status'); severity = [string](Get-F $r 'event.category'); title = [string](Get-F $r 'event.name'); start = (ConvertTo-Ms (Get-F $r 'event.start')); end = $(if ($pe) { ConvertTo-Ms $pe } else { -1 }) } }
    $hl = @($logs | ForEach-Object { $_.host } | Where-Object { $_ } | Select-Object -Unique)
    Write-DtReport $logs $probs $null $(if ($hl.Count) { $hl -join ', ' } elseif ($hostNames.Count) { ($hostNames -join ', ') + ' (no rows)' } else { 'all hosts' }) $winText ($logs.Count -ge $MaxItems) "Grail $mode" ([ordered]@{ base = $appsBase; dqlLogs = $dqlLogs; dqlProblems = $dqlProb })
    exit 0
}

# ---- CLASSIC API v2 (DT_TOKEN, Api-Token header) on the live host
if (-not $hostNames.Count) { Stop-Dt 3 "No target host for $Env. Pass -HostName <Dynatrace host name> (or set local\config.json dtHosts.$Env, or save the Pega URL: tools\Memory.ps1 Pega-Url -Env $Env)." }
$tok = $classic
$script:Scopes = @{ entities = 'entities.read'; problems = 'problems.read'; logs = 'logs.read'; events = 'events.read' }
function Get-DtUrl([string]$path, $q) {
    $parts = @(); foreach ($k in $q.Keys) { if ($null -ne $q[$k] -and [string]$q[$k] -ne '') { $parts += ($k + '=' + [Uri]::EscapeDataString([string]$q[$k])) } }
    $u = $liveBase + $path; if ($parts.Count) { $u += '?' + ($parts -join '&') }; return $u
}
function Invoke-Dt([string]$kind, [string]$path, $q) {
    $u = Get-DtUrl $path $q
    try {
        $r = Invoke-RestMethod -Uri $u -Method Get -Headers @{ Authorization = ('Api-Token ' + $tok); Accept = 'application/json' } -TimeoutSec $TimeoutSec -UseBasicParsing
        return @{ ok = $true; status = 200; body = $r; err = '' }
    } catch { $he = Get-HttpErr $_; return @{ ok = $false; status = $he.status; body = $null; err = $he.err } }
}
function Get-DtPaged([string]$kind, [string]$path, $q, [string]$listProp, [string]$keyProp, [int]$cap) {
    # pages via nextPageKey / nextSliceKey (only the key on later pages, per the API docs); stops at $cap items or -MaxPages
    $items = New-Object System.Collections.Generic.List[object]; $pg = 0; $more = $false
    $r = Invoke-Dt $kind $path $q
    while ($true) {
        if (-not $r.ok) {
            if ($r.status -eq 401) { Stop-Dt 4 "DT_TOKEN rejected (401) by $(Get-UrlHost $liveBase) - the token is invalid or expired. The user puts a new token in config.json dynatrace.platformToken or classicToken. ($($r.err))" }
            if ($r.status -eq 403) { return @{ ok = $false; items = $items.ToArray(); more = $false; err = "403 on $kind - the token is missing scope '$($script:Scopes[$kind])' (add it to the token in Dynatrace > Access tokens)." } }
            return @{ ok = $false; items = $items.ToArray(); more = $false; err = "HTTP $($r.status) on ${kind}: $($r.err)" }
        }
        $pg++
        if ($r.body -and $r.body.PSObject.Properties[$listProp]) { foreach ($x in @($r.body.$listProp)) { if ($null -ne $x -and $items.Count -lt $cap) { $items.Add($x) } } }
        $nk = ''; if ($r.body -and $r.body.PSObject.Properties[$keyProp]) { $nk = [string]$r.body.$keyProp }
        if (-not $nk) { $more = $false; break }
        if ($items.Count -ge $cap -or $pg -ge $MaxPages) { $more = $true; break }
        $r = Invoke-Dt $kind $path ([ordered]@{ $keyProp = $nk })
    }
    return @{ ok = $true; items = $items.ToArray(); more = $more; err = '' }
}
$ents = @(); $notFound = @()
foreach ($h in $hostNames) {
    if ($h -match '^HOST-[0-9A-Fa-f]{6,}$') { $ents += [pscustomobject]@{ entityId = $h; displayName = $h }; continue }
    $found = $null; $short = $h.Split('.')[0]
    foreach ($sel in @(('type("HOST"),entityName.equals("' + (Esc $h) + '")'), ('type("HOST"),entityName.equals("' + (Esc $short) + '")'), ('type("HOST"),entityName.startsWith("' + (Esc $short) + '")'))) {
        $er = Get-DtPaged 'entities' '/api/v2/entities' ([ordered]@{ entitySelector = $sel; from = [string]$from.AddDays(-3).ToUnixTimeMilliseconds(); to = $toMs; pageSize = '5' }) 'entities' 'nextPageKey' 5
        if (-not $er.ok) { Stop-Dt $(if ($er.err -match '^403') { 4 } else { 5 }) ("[Dynatrace] host lookup failed: " + $er.err) }
        if ($er.items.Count) { $found = $er.items; break }
    }
    if ($found) { foreach ($e in $found) { if (Test-DtProd ([string]$e.displayName)) { Stop-Dt 2 "REFUSED: Dynatrace host '$($e.displayName)' matches a Prod pattern." }; $ents += $e } } else { $notFound += $h }
}
if (-not $ents.Count) { Stop-Dt 3 ("HOST NOT FOUND in Dynatrace: $($notFound -join ', ') ($hostSrc). Pass -HostName <the host name shown in Dynatrace> (e.g. the app server, not the load balancer); save it per env in local\config.json dtHosts.$Env.") }
$ids = @($ents | ForEach-Object { [string]$_.entityId } | Select-Object -Unique)
$idSel = 'entityId(' + ((@($ids | ForEach-Object { '"' + $_ + '"' })) -join ',') + ')'
$pr = Get-DtPaged 'problems' '/api/v2/problems' ([ordered]@{ entitySelector = $idSel; from = $fromMs; to = $toMs; pageSize = '50' }) 'problems' 'nextPageKey' 50
if (-not $pr.ok) { $script:Warn.Add($pr.err) }
$lq = '(' + ((@($ids | ForEach-Object { 'dt.entity.host="' + $_ + '"' })) -join ' OR ') + ') AND (status="ERROR" OR status="WARN")'
$lr = Get-DtPaged 'logs' '/api/v2/logs/search' ([ordered]@{ query = $lq; from = $fromMs; to = $toMs; limit = [string][Math]::Min($MaxItems, 1000); sort = '-timestamp' }) 'results' 'nextSliceKey' $MaxItems
if (-not $lr.ok) { $script:Warn.Add($lr.err) }
$evr = @{ ok = $true; items = @(); more = $false; err = '' }
if (-not $NoEvents) { $evr = Get-DtPaged 'events' '/api/v2/events' ([ordered]@{ entitySelector = $idSel; from = $fromMs; to = $toMs; pageSize = '100' }) 'events' 'nextPageKey' 100; if (-not $evr.ok) { $script:Warn.Add($evr.err + ' (optional)') } }
if (-not $pr.ok -and -not $lr.ok) { Stop-Dt $(if ($pr.err -match '^403' -or $lr.err -match '^403') { 4 } else { 5 }) ("[Dynatrace] no data: " + ($script:Warn -join ' | ')) }
$logs = @(); foreach ($g in @($lr.items)) { $ts = 0L; try { $ts = [long]$g.timestamp } catch { }; $logs += [pscustomobject]@{ ts = $ts; status = (Get-Level ([string]$g.status)); content = [string]$g.content } }
$probs = @(); foreach ($p in @($pr.items)) { $probs += [pscustomobject]@{ id = [string]$p.displayId; status = [string]$p.status; severity = [string]$p.severityLevel; title = [string]$p.title; start = $p.startTime; end = $p.endTime } }
$evs = $null; if (-not $NoEvents) { $evs = @(); foreach ($e in @($evr.items)) { $evs += [pscustomobject]@{ type = [string]$e.eventType } } }
$ht = ((@($ents | ForEach-Object { [string]$_.displayName })) -join ', ') + $(if ($notFound.Count) { " (not found: $($notFound -join ', '))" } else { '' })
Write-DtReport $logs $probs $evs $ht $winText $lr.more 'classic API' ([ordered]@{ base = $liveBase; hosts = $ids; logQuery = $lq })
exit 0
