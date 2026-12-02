<#
.SYNOPSIS
  Analyze a Pega Tracer XML export of ANY size and print a compact, model-sized summary.
.DESCRIPTION
  1.1.20: Streams with System.Xml.XmlReader (no full-DOM load of the file). Repeated clipboard / page dumps
  (PrimaryPageContent, ParameterPageContent, NamedPages) are hashed: identical dumps are skipped, and each
  distinct property value is recorded once with first-seen / last-seen event numbers.
  -Find <terms>  fast path: only cares about matching property names/values (and rule/line text); builds or
  reuses the condensed log and prefers querying that over a full XML rescan.
  Condensed log (one line per event + changed props) is written next to the XML as <name>_condensed.txt and
  also under work\_shared\analysis\. Re-queries with -Find / -Query use a fresh condensed file when present
  (-Force rebuilds). -MaxEvents stops early. -NoCondensed disables the condensed file.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Analyze-Tracer.ps1 -Path latest -Item B-1234567
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Analyze-Tracer.ps1 -Path latest -Find addressToBeClassified
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Analyze-Tracer.ps1 -Path latest -Find addressToBeClassified,pyWorkPage -MaxEvents 5000
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Analyze-Tracer.ps1 -Path latest -Query "C-12345" -Context 3
#>
param(
    [string]$Path = 'latest',
    [string]$Query,
    [string[]]$Find,
    [string]$Rule,
    [string]$Interaction,
    [long]$FromSeq = -1,
    [long]$ToSeq = -1,
    [int]$Top = 25,
    [int]$Context = 3,
    [int]$MaxKB = 0,
    [int]$MaxMatches = 400,
    [int]$MaxEvents = 0,
    [string]$OutDir,
    [switch]$NoCondensed,
    [switch]$Force,
    [switch]$Quiet,
    [string]$Item
)
. "$PSScriptRoot\_Common.ps1"
Set-StrictMode -Version 2
$cfg = Get-KitConfig
if ($MaxKB -le 0) { $MaxKB = [int]$cfg.maxOutputKB }
$inv = [System.Globalization.CultureInfo]::InvariantCulture
$sw = [System.Diagnostics.Stopwatch]::StartNew()
if (-not $OutDir) { $OutDir = Join-Kit 'work\_shared\analysis' }
Ensure-Dir $OutDir | Out-Null

# ---------- resolve input ----------
if ($Path -eq 'latest') {
    $Path = @(& (Join-Path $PSScriptRoot 'Get-LatestTracer.ps1'))[-1]
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { throw 'No tracer export found (see message above).' }
}
if (-not (Test-Path -LiteralPath $Path)) { throw "File not found: $Path" }
$src = (Resolve-Path -LiteralPath $Path).ProviderPath
if ($src.ToLowerInvariant().EndsWith('.zip')) {
    $dest = Join-Path (Join-Kit 'work\_shared\analysis\tracer-unzipped') ([System.IO.Path]::GetFileNameWithoutExtension($src))
    Expand-ZipTo $src $dest | Out-Null
    $x = @(Get-ChildItem -LiteralPath $dest -Recurse -File | Sort-Object Length -Descending | Select-Object -First 1)
    if ($x.Count -eq 0) { throw "Zip is empty: $src" }
    $src = $x[0].FullName
}
$fsHead = [System.IO.File]::OpenRead($src); $hb = New-Object byte[] 8192; $hn = $fsHead.Read($hb, 0, 8192); $fsHead.Dispose()
$head = [System.Text.Encoding]::UTF8.GetString($hb, 0, $hn)
if ($head -notmatch '<tracelog\b' -and $head -notmatch '<TraceEvent\b') { throw "Not a Pega tracer export (no <tracelog>/<TraceEvent> in the first bytes): $src" }

$MAXLEN = 300
$COLS = @('seq','time','int','event','ruletype','rule','class','step','method','status','ms','ruleset','message','flags','exception','props')
$STATUS_MAP = @{ 'GOOD'='Good'; 'FAIL'='Fail'; 'WARN'='Warn'; 'SKIP STEP / EXIT REMAINING ITERATIONS'='Skip';
                 'EXIT ITERATION'='ExitIter'; 'JUMP TO STEP'='Jump'; 'EXIT ACTIVITY'='ExitAct' }
$BAD_VALUES = @('FAIL','FAILED','FAILURE','ERROR','FALSE','INVALID','EXCEPTION')
$rxOpt = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
$FLAG_TAG = New-Object System.Text.RegularExpressions.Regex('(status|error|result|success|valid)$', $rxOpt)
$ERRTEXT_TAG = New-Object System.Text.RegularExpressions.Regex('(error|exception)(message|msg|text|desc|description)?$', $rxOpt)
$FLAG_SKIP = @('pxWarningMessage','pyWarningJustifiedMessage','pzFailedLoginAttempts')
$BIG = @('PrimaryPageContent','ParameterPageContent','NamedPages')
$STEP_TYPES = @('Step End','DB Query','Data Transform End','Locking','When End','Decision Table End','Decision Tree End','Connect End','Service End')
$RULE_END_TYPES = @('Activity End','Data Transform End','Decision Table End','Decision Tree End','When End','Connect End','Service End')
$rxWs = New-Object System.Text.RegularExpressions.Regex('\s+')
$rxTime = New-Object System.Text.RegularExpressions.Regex('^(\d{8})T(\d{2})(\d{2})(\d{2})(\.\d+)?')
$rxExc = New-Object System.Text.RegularExpressions.Regex('(Exception|Error)\b')
$rxLeaf = New-Object System.Text.RegularExpressions.Regex('<([A-Za-z_][\w.-]*)(?:\s[^>]*)?>([^<]*)</\1>', $rxOpt)

$findTerms = @()
if ($Find) { foreach ($t in @($Find)) { foreach ($p in @(($t -split '[,;]+'))) { $x = $p.Trim(); if ($x) { $findTerms += $x } } } }
$hasFind = ($findTerms.Count -gt 0)

function Clean([string]$v, [int]$n = $MAXLEN) {
    if (-not $v) { return '' }
    $v = $rxWs.Replace($v, ' ').Trim().Replace('|', '/')
    if ($v.Length -le $n) { return $v }
    return $v.Substring(0, $n - 3) + '...'
}
function NormStatus([string]$raw) {
    if (-not $raw) { return '' }
    $u = $raw.Trim().ToUpperInvariant()
    if ($STATUS_MAP.ContainsKey($u)) { return $STATUS_MAP[$u] }
    if ($u.StartsWith('FAIL')) { return 'Fail' }
    if ($u.StartsWith('WARN')) { return 'Warn' }
    return (Clean $raw 30)
}
function FmtTime([string]$dt) {
    $m = $rxTime.Match($dt)
    if ($m.Success) { return '{0}:{1}:{2}{3}' -f $m.Groups[2].Value, $m.Groups[3].Value, $m.Groups[4].Value, $m.Groups[5].Value }
    return (Clean $dt 30)
}
function ToMs([string]$s) {
    $d = 0.0
    if ($s -and [double]::TryParse($s.Replace(',', ''), [System.Globalization.NumberStyles]::Float, $inv, [ref]$d)) { return $d }
    return $null
}
function RealException([string]$js) {
    if (-not $js) { return '' }
    $hits = New-Object System.Collections.Generic.List[string]
    foreach ($l in ($js.Trim() -split "`r?`n")) {
        $l = $l.Trim()
        if (-not $l -or $l.StartsWith('at ')) { continue }
        if ($rxExc.IsMatch($l) -or $l.StartsWith('Caused by')) { $hits.Add($l) }
    }
    if ($hits.Count -eq 0) { return '' }
    return (Clean ((@($hits | Select-Object -First 3)) -join ' // ') $MAXLEN)
}
function Extract-Leaves([string]$xmlBlob, [string]$prefix) {
    $props = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
    if (-not $xmlBlob) { return $props }
    foreach ($m in $rxLeaf.Matches($xmlBlob)) {
        $k = $prefix + '.' + $m.Groups[1].Value
        $v = $m.Groups[2].Value.Trim()
        if ($v.Length -gt 500) { $v = $v.Substring(0, 497) + '...' }
        $props[$k] = $v
    }
    return $props
}
function ScanFlagsFromProps($props) {
    $flags = New-Object System.Collections.Generic.List[string]
    if ($null -eq $props) { return '' }
    foreach ($k in @($props.Keys)) {
        $tag = $k
        $ix = $tag.LastIndexOf('.')
        if ($ix -ge 0) { $tag = $tag.Substring($ix + 1) }
        if ($FLAG_SKIP -contains $tag) { continue }
        $val = $props[$k]
        if (-not $val) { continue }
        $vu = $val.ToUpperInvariant()
        if (($FLAG_TAG.IsMatch($tag) -and ($BAD_VALUES -contains $vu)) -or
            ($ERRTEXT_TAG.IsMatch($tag) -and -not (@('TRUE','FALSE','0','N','Y') -contains $vu))) {
            $f = '{0}={1}' -f $k, (Clean $val 80)
            if (-not $flags.Contains($f)) { $flags.Add($f) }
        }
    }
    $s = $flags -join '; '
    if ($s.Length -gt $MAXLEN) { $s = $s.Substring(0, $MAXLEN) }
    return $s
}
function PropsMatchFind($props) {
    if (-not $hasFind -or $null -eq $props) { return @() }
    $hits = New-Object System.Collections.Generic.List[string]
    foreach ($k in @($props.Keys)) {
        $v = $props[$k]
        foreach ($t in $findTerms) {
            if ($k.IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or ($v -and $v.IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0)) {
                $hits.Add(('{0}={1}' -f $k, (Clean $v 120))); break
            }
        }
    }
    return ,@($hits)
}
function NewCounter { New-Object 'System.Collections.Generic.Dictionary[string,int]'([System.StringComparer]::Ordinal) }
function Inc($d, [string]$k) { if ($d.ContainsKey($k)) { $d[$k]++ } else { $d[$k] = 1 } }
function MostCommon($d) {
    $ord = 0
    @($d.GetEnumerator() | ForEach-Object { $ord++; [pscustomobject]@{ Key = $_.Key; Value = $_.Value; Ord = $ord } } |
      Sort-Object -Property @{Expression = 'Value'; Descending = $true}, @{Expression = 'Ord'; Ascending = $true})
}
function LineOf($row) { return (($COLS | ForEach-Object { $row[$_] }) -join '|') }

function Build-Row($attrs, $fields, [string]$flags, [string]$propsCol) {
    $g = { param($t) if ($fields.ContainsKey($t)) { $fields[$t] } else { '' } }
    $A = { param($t) if ($attrs.ContainsKey($t)) { $attrs[$t] } else { '' } }
    $et = & $A 'eventType'; if (-not $et) { $et = & $g 'EventType' }
    $name = & $A 'name'; $keyname = & $A 'keyname'
    $ruletype = ''; $rname = ''; $cls = & $g 'PrimaryPageClass'
    if ($name.ToUpperInvariant().StartsWith('RULE-')) {
        $parts = $name.Split(' ')
        $ruletype = $parts[0].Replace('RULE-OBJ-', '').Replace('RULE-', '')
        $rname = $keyname
        if (-not $rname) { $rname = (@($parts | Select-Object -Skip 1 -First 2)) -join ' ' }
        if (-not $cls -and $keyname) { $cls = $keyname.Split(' ')[0] }
    } elseif ($et -eq 'DB Query') {
        $ruletype = 'DB'
        $rname = & $g 'DBTHighLevelOp'; if (-not $rname) { $rname = & $g 'EventName' }
    } else {
        $ruletype = Clean $et 30
        $rname = $keyname; if (-not $rname) { $rname = $name }; if (-not $rname) { $rname = & $g 'EventName' }
    }
    $msg = New-Object System.Collections.Generic.List[string]
    $info = & $g 'mStepStatusInfo'; if ($info) { $msg.Add($info) }
    if ($et -eq 'DB Query') {
        foreach ($p in @(@('EventName',''), @('DBTSQLOperation','op='), @('DBTTableName','tbl='), @('DBTNote',''), @('DBTSize','size='), @('DBTSQL','sql='))) {
            $v = & $g $p[0]; if ($v) { $msg.Add($p[1] + $v) }
        }
    } elseif ($et -eq 'Locking') {
        $v = & $g 'EventName'; if ($v) { $msg.Add($v) }
        $v = & $g 'EventKey'; if ($v) { $msg.Add('key=' + $v) }
    }
    foreach ($p in @(@('ActivePALStat','pal='), @('ClipboardState',''))) { $v = & $g $p[0]; if ($v) { $msg.Add($p[1] + $v) } }
    $sp = & $A 'stepPage'; if ($sp) { $msg.Add('stepPage=' + $sp) }
    $step = & $A 'step'; if (-not $step) { $step = & $g 'StepNumber' }
    $method = & $A 'stepMethod'; if (-not $method) { $method = & $g 'StepMethod' }
    $raw = & $A 'stepStatus'; if (-not $raw) { $raw = & $g 'mStepStatus' }
    $ms = & $g 'Elapsed'; if (-not $ms) { $ms = & $A 'elapsed' }
    $rs = ''; $rsn = & $A 'rsname'
    if ($rsn) { $rs = $rsn; $rsv = & $A 'rsvers'; if ($rsv) { $rs += ':' + $rsv } }
    $js = & $g 'JavaStackTrace'
    $seq = & $A 'sequence'; if (-not $seq) { $seq = & $g 'Sequence' }
    $dt = & $g 'DateTime'
    return @{
        seq = $seq; dt = $dt; time = (FmtTime $dt); int = (& $g 'Interaction'); event = (Clean $et 40)
        ruletype = (Clean $ruletype 40); rule = (Clean $rname 120); class = (Clean $cls 80)
        step = (Clean $step 10); method = (Clean $method 60); status = (NormStatus $raw); ms = (Clean $ms 15)
        ruleset = (Clean $rs 40); message = (Clean ($msg -join ' ; ')); flags = $flags
        exception = (RealException $js); hasstack = [bool]($js -and $js.Trim()); props = $propsCol
    }
}

$name = [System.IO.Path]::GetFileNameWithoutExtension($src)
$condBeside = Join-Path ([System.IO.Path]::GetDirectoryName($src)) ($name + '_condensed.txt')
$condPath = Join-Path $OutDir ($name + '_condensed.txt')

function Test-CondensedFresh([string]$s, [string]$c) {
    if ($Force -or $NoCondensed) { return $false }
    if (-not (Test-Path -LiteralPath $c)) { return $false }
    $si = Get-Item -LiteralPath $s; $ci = Get-Item -LiteralPath $c
    if ($ci.LastWriteTimeUtc -lt $si.LastWriteTimeUtc) { return $false }
    try {
        $fs = [System.IO.File]::OpenText($c); $l1 = $fs.ReadLine(); $l2 = $fs.ReadLine(); $fs.Close()
        $hdr = ($l1 + ' ' + $l2)
        return ($hdr -match [regex]::Escape([System.IO.Path]::GetFileName($s)) -and $hdr -match '\|props')
    } catch { return $false }
}

function Search-CondensedFile([string]$cpath) {
    $hits = New-Object System.Collections.Generic.List[string]
    $nLines = 0; $nHit = 0
    $sr = [System.IO.File]::OpenText($cpath)
    try {
        while ($null -ne ($line = $sr.ReadLine())) {
            $nLines++
            if ($line.StartsWith('#')) { continue }
            if ($nLines -le 3 -and $line -match '^seq\|') { continue }
            $ok = $false
            if ($hasFind) {
                foreach ($t in $findTerms) { if ($line.IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $ok = $true; break } }
            }
            if ($Query -and $line.IndexOf($Query, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $ok = $true }
            if ($Rule -and $line.IndexOf($Rule, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $ok = $true }
            if ($ok) { $nHit++; if ($hits.Count -lt $MaxMatches) { $hits.Add($line) } }
        }
    } finally { $sr.Close() }
    return @{ hits = $hits; nHit = $nHit; nLines = $nLines }
}

# Fast path: re-query condensed without rescanning XML
$condFresh = $false
if (Test-CondensedFresh $src $condBeside) { $condFresh = $true; $condUse = $condBeside }
elseif (Test-CondensedFresh $src $condPath) { $condFresh = $true; $condUse = $condPath }
else { $condUse = $null }

if ($condFresh -and ($hasFind -or $Query -or $Rule) -and -not $Force) {
    $res = Search-CondensedFile $condUse
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("# Tracer condensed query (no XML rescan)")
    [void]$sb.AppendLine("_$($script:AiLabel)_")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine("Source: $src")
    [void]$sb.AppendLine("Condensed: $condUse  (fresh; use -Force to rebuild from XML)")
    $filt = @(); if ($hasFind) { $filt += ('Find=' + ($findTerms -join ',')) }; if ($Query) { $filt += "Query='$Query'" }; if ($Rule) { $filt += "Rule='$Rule'" }
    [void]$sb.AppendLine(('Filter: {0}   Matches: {1:N0} (showing up to {2})   Condensed lines: {3:N0}   Runtime: {4:F2}s' -f ($filt -join ' '), $res.nHit, $MaxMatches, $res.nLines, $sw.Elapsed.TotalSeconds))
    [void]$sb.AppendLine(('Line format: ' + ($COLS -join '|')))
    [void]$sb.AppendLine('')
    if ($res.nHit -eq 0) { [void]$sb.AppendLine('No matching lines in the condensed log.') }
    else { foreach ($h in $res.hits) { [void]$sb.AppendLine($h) } }
    if ($res.nHit -gt $MaxMatches) { [void]$sb.AppendLine('[Matches truncated.]') }
    $report = Limit-Text $sb.ToString() $MaxKB 'Narrow -Find / -Query.'
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $repPath = Join-Path $OutDir ('tracer_{0}_{1}.md' -f $name, $stamp)
    Write-TextFile $repPath $report
    Write-TextFile (Join-Path $OutDir 'latest-tracer-analysis.md') $report
    if (-not $Quiet) { Write-Output $report }
    Write-Host ('[Analyze-Tracer] condensed query: {0:N0} matches in {1:F2}s (no XML rescan). Report: {2}' -f $res.nHit, $sw.Elapsed.TotalSeconds, $repPath)
    exit 0
}

# ---------- single streaming pass (XmlReader; page dumps hashed / deduped) ----------
$cntType = NewCounter; $cntStatus = NewCounter; $cntRuletype = NewCounter; $cntRule = NewCounter
$errors = NewCounter; $flags = NewCounter; $flagFirst = @{}
$ruleTime = @{}; $ruleOrder = New-Object System.Collections.Generic.List[string]
$inter = New-Object System.Collections.Specialized.OrderedDictionary
$slow = New-Object System.Collections.Generic.List[object]
$errBlocks = New-Object System.Collections.Generic.List[string]
$matchOut = New-Object System.Collections.Generic.List[string]
$ring = New-Object System.Collections.Generic.Queue[string]
$diagStacks = 0; $firstDt = ''; $lastDt = ''; $n = 0; $nMatch = 0; $nErr = 0; $after = 0
$matchBudget = [int]($MaxKB * 1024 * 0.55); $matchChars = 0; $matchTruncated = $false
$hasFilter = ($Query -or $Rule -or $Interaction -or $FromSeq -ge 0 -or $ToSeq -ge 0 -or $hasFind)
$prevHash = @{ page = ''; param = ''; named = '' }
$prevProps = @{
    page = (New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase))
    param = (New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase))
    named = (New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase))
}
# Distinct property values: key|value -> first/last/count
$propLife = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([StringComparer]::OrdinalIgnoreCase)
$nPageSkip = 0; $nPageParse = 0

$fc = $null
if (-not $NoCondensed) {
    $fc = New-Object System.IO.StreamWriter($condPath, $false, (New-Object System.Text.UTF8Encoding($false))); $fc.NewLine = "`n"
    $fc.WriteLine("# Pega tracer condensed by tools/Analyze-Tracer.ps1 (1.1.20) from $([System.IO.Path]::GetFileName($src)). One line per event; props = changed page/param values only; '|' separated.")
    $fc.WriteLine(($COLS -join '|'))
}

$settings = New-Object System.Xml.XmlReaderSettings
$settings.DtdProcessing = [System.Xml.DtdProcessing]::Ignore
$settings.CheckCharacters = $false
$settings.IgnoreComments = $true
$settings.IgnoreWhitespace = $true
$reader = [System.Xml.XmlReader]::Create($src, $settings)
[void]$reader.MoveToContent()
if ($reader.NodeType -eq [System.Xml.XmlNodeType]::Element -and $reader.LocalName -eq 'tracelog') { [void]$reader.Read() }

while (-not $reader.EOF) {
    if ($reader.NodeType -ne [System.Xml.XmlNodeType]::Element) { [void]$reader.Read(); continue }
    if ($reader.LocalName -ne 'TraceEvent') { $reader.Skip(); continue }

    $attrs = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
    if ($reader.HasAttributes) {
        while ($reader.MoveToNextAttribute()) { $attrs[$reader.LocalName] = $reader.Value }
        [void]$reader.MoveToElement()
    }
    $fields = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
    $changedList = New-Object System.Collections.Generic.List[string]
    $flagProps = New-Object 'System.Collections.Generic.Dictionary[string,string]' ([StringComparer]::OrdinalIgnoreCase)
    $findHits = New-Object System.Collections.Generic.List[string]

    if ($reader.IsEmptyElement) { [void]$reader.Read() }
    else {
        $rootDepth = $reader.Depth
        [void]$reader.Read()
        while (-not $reader.EOF -and $reader.Depth -gt $rootDepth) {
            if ($reader.NodeType -ne [System.Xml.XmlNodeType]::Element) { [void]$reader.Read(); continue }
            $ln = $reader.LocalName
            if ($BIG -contains $ln) {
                $prefix = 'page'
                if ($ln -eq 'ParameterPageContent') { $prefix = 'param' }
                elseif ($ln -eq 'NamedPages') { $prefix = 'named' }
                $blob = $reader.ReadOuterXml()
                $h = Get-Sha $blob
                if ($h -eq $prevHash[$prefix]) {
                    $nPageSkip++
                    foreach ($ok in @($prevProps[$prefix].Keys)) {
                        $ov = $prevProps[$prefix][$ok]
                        $lifeKey = $ok + [char]1 + $ov
                        if ($propLife.ContainsKey($lifeKey)) { $pl = $propLife[$lifeKey]; $pl.last = ($n + 1); $pl.count++ }
                    }
                } else {
                    $nPageParse++
                    $prevHash[$prefix] = $h
                    $leaves = Extract-Leaves $blob $prefix
                    $old = $prevProps[$prefix]
                    foreach ($k in @($leaves.Keys)) {
                        $v = $leaves[$k]
                        $flagProps[$k] = $v
                        $changed = (-not $old.ContainsKey($k)) -or ($old[$k] -ne $v)
                        if ($changed) {
                            $changedList.Add(('{0}={1}' -f $k, (Clean $v 100)))
                            $lifeKey = $k + [char]1 + $v
                            if ($propLife.ContainsKey($lifeKey)) {
                                $pl = $propLife[$lifeKey]; $pl.last = $n + 1; $pl.count++
                            } else {
                                $propLife[$lifeKey] = [pscustomobject]@{ key = $k; value = $v; first = ($n + 1); last = ($n + 1); count = 1 }
                            }
                        } else {
                            $lifeKey = $k + [char]1 + $v
                            if ($propLife.ContainsKey($lifeKey)) { $pl = $propLife[$lifeKey]; $pl.last = $n + 1; $pl.count++ }
                        }
                    }
                    $prevProps[$prefix] = $leaves
                    if ($hasFind) {
                        foreach ($hit in @(PropsMatchFind $leaves)) { if ($hit) { $findHits.Add($hit) } }
                    }
                }
            } else {
                try {
                    if ($reader.IsEmptyElement) { $fields[$ln] = ''; [void]$reader.Read() }
                    else { $fields[$ln] = $reader.ReadElementContentAsString() }
                } catch { try { $reader.Skip() } catch { [void]$reader.Read() } }
            }
        }
        if ($reader.NodeType -eq [System.Xml.XmlNodeType]::EndElement) { [void]$reader.Read() }
    }

    $fl = ScanFlagsFromProps $flagProps
    $propsCol = ''
    if ($changedList.Count) {
        $propsCol = Clean ($changedList -join '; ') 400
    } elseif ($n -gt 0) {
        # unchanged clipboard - leave props empty (deduped)
        $propsCol = ''
    }
    $row = Build-Row $attrs $fields $fl $propsCol
    $n++
    $line = LineOf $row
    if ($fc) { $fc.WriteLine($line) }
    if ($row.dt) { if (-not $firstDt) { $firstDt = $row.dt }; $lastDt = $row.dt }
    Inc $cntType $row.event
    if ($row.status) { Inc $cntStatus $row.status } else { Inc $cntStatus '(none)' }
    if ($row.ruletype) { Inc $cntRuletype $row.ruletype } else { Inc $cntRuletype '(none)' }
    if ($row.rule) { Inc $cntRule ($row.ruletype + ' ' + $row.rule) }
    $ik = $row.int; if (-not $ik) { $ik = '(none)' }
    if (-not $inter.Contains($ik)) { $inter[$ik] = @{ n = 0; s1 = $row.seq; s2 = $row.seq; t1 = $row.time; t2 = $row.time; first = '' } }
    $it = $inter[$ik]; $it.n++; $it.s2 = $row.seq; $it.t2 = $row.time
    if (-not $it.first -and $row.event -eq 'Activity Begin') { $it.first = $row.rule }
    $ms = ToMs $row.ms
    if ($null -ne $ms -and ($RULE_END_TYPES -contains $row.event) -and $row.rule) {
        $rk = $row.ruletype + ' ' + $row.rule
        if (-not $ruleTime.ContainsKey($rk)) { $ruleTime[$rk] = @(0, 0.0, 0.0); $ruleOrder.Add($rk) }
        $rt = $ruleTime[$rk]; $rt[0]++; $rt[1] += $ms; if ($ms -gt $rt[2]) { $rt[2] = $ms }
    }
    if ($null -ne $ms -and ($STEP_TYPES -contains $row.event)) {
        $slow.Add([pscustomobject]@{ ms = $ms; line = $line; seq = $row.seq })
        if ($slow.Count -gt ($Top * 8 + 200)) { $keep = @($slow | Sort-Object ms -Descending | Select-Object -First $Top); $slow.Clear(); foreach ($k in $keep) { $slow.Add($k) } }
    }
    $isErr = $false; $why = ''
    if ($row.status -eq 'Fail' -or $row.status -eq 'Warn') {
        $isErr = $true; $why = $row.status.ToUpperInvariant()
        $mm = $row.message; if ($mm.Length -gt 150) { $mm = $mm.Substring(0, 150) }
        Inc $errors ('{0}: {1} {2} step {3} {4} :: {5}' -f $row.status, $row.ruletype, $row.rule, $row.step, $row.method, $mm)
    }
    if ($row.exception) { $isErr = $true; $why = ($why + ' EXCEPTION').Trim(); Inc $errors ('EXCEPTION: {0} (in {1} {2})' -f $row.exception, $row.ruletype, $row.rule) }
    elseif ($row.hasstack) { $diagStacks++ }
    if ($row.flags) { foreach ($flx in ($row.flags -split '; ')) { Inc $flags $flx; if (-not $flagFirst.ContainsKey($flx)) { $flagFirst[$flx] = $line } } }
    if ($isErr) {
        $nErr++
        if ($errBlocks.Count -lt 400) {
            $errBlocks.Add(">>> $why (seq $($row.seq))"); foreach ($r in $ring) { $errBlocks.Add('    ' + $r) }; $errBlocks.Add('  * ' + $line)
        }
    }
    if ($hasFilter) {
        $ok = $true; $where = ''
        if ($ok -and ($FromSeq -ge 0 -or $ToSeq -ge 0)) {
            $sn = 0L; [void][long]::TryParse($row.seq, [ref]$sn)
            if ($FromSeq -ge 0 -and $sn -lt $FromSeq) { $ok = $false }
            if ($ToSeq -ge 0 -and $sn -gt $ToSeq) { $ok = $false }
        }
        if ($ok -and $Interaction -and $row.int -ne $Interaction) { $ok = $false }
        if ($ok -and $Rule -and ($row.rule.IndexOf($Rule, [System.StringComparison]::OrdinalIgnoreCase) -lt 0)) { $ok = $false }
        if ($ok -and $hasFind) {
            if ($findHits.Count -gt 0) { $where = ($findHits -join '; ') }
            elseif ($line) {
                $hitLine = $false
                foreach ($t in $findTerms) { if ($line.IndexOf($t, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $hitLine = $true; break } }
                if (-not $hitLine) { $ok = $false }
            } else { $ok = $false }
        }
        if ($ok -and $Query) {
            if ($line.IndexOf($Query, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
                $qh = $false
                foreach ($k in @($flagProps.Keys)) {
                    if ($k.IndexOf($Query, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or ($flagProps[$k] -and $flagProps[$k].IndexOf($Query, [StringComparison]::OrdinalIgnoreCase) -ge 0)) {
                        $where = '{0}={1}' -f $k, (Clean $flagProps[$k] 120); $qh = $true; break
                    }
                }
                if (-not $qh) { $ok = $false }
            }
        }
        if ($ok) {
            $nMatch++
            if ($nMatch -le $MaxMatches -and -not $matchTruncated) {
                $blk = New-Object System.Collections.Generic.List[string]
                if ($after -le 0) { foreach ($r in $ring) { $blk.Add('    ' + $r) } }
                $blk.Add('  * ' + $line); if ($where) { $blk.Add('      ^ found: ' + $where) }
                foreach ($b in $blk) { $matchChars += $b.Length + 1; $matchOut.Add($b) }
                if ($matchChars -gt $matchBudget) { $matchTruncated = $true }
                $after = $Context
            }
        } elseif ($after -gt 0 -and -not $matchTruncated) {
            $matchOut.Add('    ' + $line); $matchChars += $line.Length + 5; $after--
            if ($after -eq 0) { $matchOut.Add('    ...') }
        }
    }
    $ring.Enqueue($line); if ($ring.Count -gt $Context) { [void]$ring.Dequeue() }

    if ($MaxEvents -gt 0 -and $n -ge $MaxEvents) { break }
}
$reader.Close(); if ($fc) { $fc.Close() }

# Mirror condensed next to the XML when possible
if (-not $NoCondensed -and (Test-Path -LiteralPath $condPath)) {
    try { Copy-Item -LiteralPath $condPath -Destination $condBeside -Force } catch { }
}

# ---------- report ----------
$script:Rep = New-Object System.Text.StringBuilder
function L([string]$s = "") { [void]$script:Rep.AppendLine($s) }
$srcInfo = Get-Item -LiteralPath $src
L "# Tracer analysis: $($srcInfo.Name)"
L "_$($script:AiLabel)_"
L ''
L ('Source: {0}  ({1:N1} MB, modified {2})' -f $src, ($srcInfo.Length / 1MB), $srcInfo.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
L ('Events: {0:N0}   Time range (GMT): {1} .. {2}   Interactions: {3}   Runtime: {4:F1}s' -f $n, $firstDt, $lastDt, $inter.Count, $sw.Elapsed.TotalSeconds)
L ('Page dumps: {0:N0} parsed, {1:N0} identical skipped (clipboard dedupe)' -f $nPageParse, $nPageSkip)
if ($MaxEvents -gt 0 -and $n -ge $MaxEvents) { L ("Stopped early at -MaxEvents $MaxEvents.") }
$filt = @(); if ($hasFind) { $filt += ('Find=' + ($findTerms -join ',')) }; if ($Query) { $filt += "Query='$Query'" }; if ($Rule) { $filt += "Rule='$Rule'" }; if ($Interaction) { $filt += "Interaction=$Interaction" }; if ($FromSeq -ge 0) { $filt += "FromSeq=$FromSeq" }; if ($ToSeq -ge 0) { $filt += "ToSeq=$ToSeq" }
if ($filt.Count) { L ('Filter: {0}   Matching events: {1:N0}' -f ($filt -join ' '), $nMatch) }
if (-not $NoCondensed) {
    L "Condensed log (one line per event, changed props only): $condPath"
    if (Test-Path -LiteralPath $condBeside) { L "Also next to XML: $condBeside" }
}
L ('Line format: ' + ($COLS -join '|'))
L ''
L '## Counts'
L ('Status: ' + ((@(MostCommon $cntStatus | ForEach-Object { '{0}={1}' -f $_.Key, $_.Value })) -join ', '))
L ('Event types: ' + ((@(MostCommon $cntType | Select-Object -First 15 | ForEach-Object { '{0}={1}' -f $_.Key, $_.Value })) -join ', '))
L ('Rule types: ' + ((@(MostCommon $cntRuletype | Select-Object -First 15 | ForEach-Object { '{0}={1}' -f $_.Key, $_.Value })) -join ', '))
L ''
L "## Errors: Fail / Warn / Java exceptions ($nErr events, $($errors.Count) distinct)"
if ($errors.Count -eq 0) { L 'None found (0 Fail, 0 Warn, 0 real Java exceptions).' } else { foreach ($e in @(MostCommon $errors | Select-Object -First $Top)) { L ('{0,6}  {1}' -f $e.Value, $e.Key) } }
if ($diagStacks) { L "Note: $diagStacks events carry a diagnostic java.lang.Throwable stack (Tracer stack capture option), not errors." }
if ($errBlocks.Count) {
    L ''; L "First error events with $Context preceding events of context:"
    $budget = [int]($MaxKB * 1024 * 0.15); $used = 0
    foreach ($b in $errBlocks) { $used += $b.Length; if ($used -gt $budget) { L '  [more error events omitted; use -Query FAIL or -FromSeq/-ToSeq]'; break }; L $b }
}
L ''
L "## Soft flags in page/parameter data (status/error-like values): $($flags.Count) distinct"
if ($flags.Count -eq 0) { L 'None.' } else {
    foreach ($e in @(MostCommon $flags | Select-Object -First $Top)) { L ('{0,6}  {1}' -f $e.Value, $e.Key); L ('        first: ' + $flagFirst[$e.Key]) }
}
L ''
L "## Page/property values (deduped; first/last event)"
if ($propLife.Count -eq 0) { L 'None (no page dumps, or all empty).' }
else {
    $shown = 0
    foreach ($pl in @($propLife.Values | Sort-Object first | Select-Object -First 80)) {
        L ('  {0} = {1}  (first seq ~{2}, last ~{3}, seen {4}x)' -f $pl.key, (Clean $pl.value 100), $pl.first, $pl.last, $pl.count)
        $shown++
    }
    if ($propLife.Count -gt $shown) { L ("  ... {0} more distinct values; search the condensed log." -f ($propLife.Count - $shown)) }
}
L ''
L "## Top $Top slowest rules (from *End events; ms includes nested calls)"
L ('{0,9} {1,10} {2,6} {3,9}  rule' -f 'max_ms', 'total_ms', 'count', 'avg_ms')
$ord = 0
$rs = @($ruleOrder | ForEach-Object { $ord++; [pscustomobject]@{ k = $_; c = $ruleTime[$_][0]; tot = $ruleTime[$_][1]; mx = $ruleTime[$_][2]; o = $ord } } |
        Sort-Object -Property @{Expression = 'mx'; Descending = $true}, @{Expression = 'o'; Ascending = $true} | Select-Object -First $Top)
foreach ($r in $rs) { L ('{0,9} {1,10} {2,6} {3,9:F1}  {4}' -f $r.mx, $r.tot, $r.c, ($r.tot / $r.c), $r.k) }
L ''
L "## Top $Top slowest steps (Step End / DB Query / DT End / Locking ...)"
foreach ($s in @($slow | Sort-Object ms -Descending | Select-Object -First $Top)) { L ('  ' + $s.line) }
L ''
L "## Interactions ($($inter.Count); top 30 by events)"
L 'interaction | events | seq range | time range (GMT) | first activity'
$io = @($inter.Keys | ForEach-Object { [pscustomobject]@{ k = $_; v = $inter[$_] } } | Sort-Object { $_.v.n } -Descending | Select-Object -First 30)
foreach ($i in $io) { L ('{0} | {1} | {2}..{3} | {4}..{5} | {6}' -f $i.k, $i.v.n, $i.v.s1, $i.v.s2, $i.v.t1, $i.v.t2, $i.v.first) }
L ''
L ('## Top 25 rules by event count: ' + ((@(MostCommon $cntRule | Select-Object -First 25 | ForEach-Object { '{0} ({1})' -f $_.Key, $_.Value })) -join '; '))
if ($hasFilter) {
    L ''
    L ("## Matching events: {0:N0} (showing up to {1}; '*' = match, indented = context)" -f $nMatch, $MaxMatches)
    if ($nMatch -eq 0) { L 'No events matched. Check spelling, or try -Find <property> / a shorter -Query.' }
    foreach ($m in $matchOut) { L $m }
    if ($matchTruncated -or $nMatch -gt $MaxMatches) { L ''; L '[Matches truncated to fit the output cap. Narrow with -FromSeq/-ToSeq, -Interaction, -Find or -Query.]' }
}
L ''
L '## Drill down'
L '- Prefer the condensed log first (re-queries are instant): work\_shared\analysis\<name>_condensed.txt (also next to the XML).'
L '- Property / value:  tools/Analyze-Tracer.ps1 -Path "<file>" -Find <nameOrValue>[,more]'
L '- One rule:          tools/Analyze-Tracer.ps1 -Path "<file>" -Rule <RuleName> -Context 2'
L '- One interaction:   tools/Analyze-Tracer.ps1 -Path "<file>" -Interaction <n>'
L '- A seq window:      tools/Analyze-Tracer.ps1 -Path "<file>" -FromSeq <a> -ToSeq <b> -Context 0'
L '- Early stop:        -MaxEvents <n>   Rebuild condensed: -Force'
if (-not $NoCondensed) { L "- Condensed: $condPath" }

$report = Limit-Text $script:Rep.ToString() $MaxKB 'Narrow with -Find, -Rule, -Interaction, -FromSeq/-ToSeq or -Query.'
$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
$repPath = Join-Path $OutDir ('tracer_{0}_{1}.md' -f $name, $stamp)
Write-TextFile $repPath $report
Write-TextFile (Join-Path $OutDir 'latest-tracer-analysis.md') $report
if ($Item) {
    if ($Item -eq 'current') { throw "-Item current is no longer supported (several chats can work on different items): pass -Item <ID>." }
    [void](Test-ItemId $Item)
    $td = Get-ItemSubDir $Item 'tracers'
    $ip = Join-Path $td ('tracer_{0}_{1}.md' -f $name, $stamp)
    Write-TextFile $ip $report
    Write-TextFile (Join-Path $td ('tracer_{0}_{1}.source.txt' -f $name, $stamp)) ("Source tracer file (not copied): " + $src)
    Add-ItemJournal $Item 'tool' 'tracer' ("Tracer analysis {0}: {1:N0} events, {2} errors, {3} soft flags -> tracers/{4} [AI-assisted]" -f $name, $n, $nErr, $flags.Count, (Split-Path $ip -Leaf))
    Write-Host "[Analyze-Tracer] Copied report to $ip"
}
if (-not $Quiet) { Write-Output $report }
Write-Host ('[Analyze-Tracer] {0:N0} events, {1} errors, {2} soft flags, {3} matches, page-skip {4:N0}, {5:F1}s. Report: {6} ({7:N0} chars)' -f $n, $nErr, $flags.Count, $nMatch, $nPageSkip, $sw.Elapsed.TotalSeconds, $repPath, $report.Length)
