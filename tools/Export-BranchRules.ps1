<#
.SYNOPSIS
  List and export every rule in a Pega branch (by branch id), with optional BEFORE (base) / AFTER (branch) pairs.
.DESCRIPTION
  Branch rulesets are named <BaseRuleset>_Branch_<BranchID> (KB 01 / 11). Given only a branch id
  (e.g. PP_B2950259, B2950259_Fix, B-2950259), this tool:
    1. Lists matching branch rulesets and their rules via read-only Db-Query on config.ruleLookupView
       (default pr4_rule_vw).
    2. Writes rule-list files (Class|RuleName|RuleClass|RuleSet|Version).
    3. Exports AFTER (branch copies) through tools\Export-Rules.ps1 (batched).
    4. By default also exports BEFORE: the same rule key in the base ruleset (name with _Branch_*
       stripped), highest version. Rules with no base copy are marked NEW.
    5. Arranges side-by-side copies under exports\branch-<id>-<stamp>\rules\<key>\{before,after}.xml
       plus index.md (NEW / CHANGED / UNCHANGED / AFTER-ONLY). Optional Review-RuleExport -CompareTo
       when both sides exist (-Review).
  -AfterOnly skips the base export. -ListOnly stops after writing the rule lists (no browser export).
  Env: -Env for Pega export; -DbEnv for the DB list (defaults to -Env). Ask the user when neither is set.
  Large branches: -MaxRules caps the list (default 500); -BatchSize caps rules per Export-Rules call (40).
  Never Prod. Never writes to the DB. Pure ASCII / Windows PowerShell 5.1.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Export-BranchRules.ps1 -Branch PP_B2950259 -Env L1 -DbEnv L1 -NoItem -ListOnly
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Export-BranchRules.ps1 -Branch B2950259_Fix -Env L1 -Item B-2950259
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Export-BranchRules.ps1 -Branch PP_B3104702 -Env L1 -NoItem -AfterOnly
#>
param(
    [Parameter(Mandatory = $true)][string]$Branch,
    [ValidateSet('', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')][string]$Env = '',
    [ValidateSet('', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')][string]$DbEnv = '',
    [string]$Item,
    [switch]$NoItem,
    [switch]$AfterOnly,
    [switch]$ListOnly,
    [switch]$Review,
    [switch]$UrlOnly,
    [int]$MaxRules = 500,
    [int]$BatchSize = 40,
    [string]$Agent
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig

function Out-Line([string]$s) { Write-Output $s }
function Sql-Lit([string]$s) { if ($null -eq $s) { return '' }; return ($s -replace "'", "''") }
function Fail([string]$code, [string]$msg) { Out-Line "BRANCH: $code $msg"; exit $(if ($code -eq 'NEEDS-ENV') { 3 } elseif ($code -eq 'NOT-FOUND') { 4 } elseif ($code -eq 'EMPTY') { 5 } else { 6 }) }

# --- normalize branch id ---
$raw = ($Branch -replace '\s+', '').Trim()
if (-not $raw) { Fail 'BAD-BRANCH' 'Pass -Branch <id> (e.g. PP_B2950259 or B2950259_Fix).' }
if ($raw -match '(?i)_Branch_(.+)$') { $raw = $Matches[1] }
if ($raw -notmatch '^[A-Za-z0-9][A-Za-z0-9_-]{1,80}$') { Fail 'BAD-BRANCH' "Branch id '$Branch' has unsupported characters (use letters, digits, _ -)." }
$branchId = $raw
# alternate spellings: B-123 vs B123
$alts = New-Object System.Collections.Generic.List[string]
[void]$alts.Add($branchId)
if ($branchId -match '^(.*?)B-?(\d{5,})(.*)$') {
    $pre = $Matches[1]; $num = $Matches[2]; $suf = $Matches[3]
    foreach ($b in @("B$num", "B-$num")) {
        $c = "$pre$b$suf"; if (-not $alts.Contains($c)) { [void]$alts.Add($c) }
    }
}
$view = [string]$cfg.ruleLookupView; if (-not $view) { $view = 'pr4_rule_vw' }
if ($view -notmatch '^[A-Za-z0-9_$#]+(\.[A-Za-z0-9_$#]+)?$') { Fail 'BAD-CONFIG' "config ruleLookupView '$view' is not a table/view name." }

if (-not $NoItem -and -not $Item) { Fail 'BAD-ITEM' 'Pass -Item <ID> or -NoItem.' }
if ($Item) { [void](Test-ItemId $Item) }
if ($MaxRules -lt 1) { $MaxRules = 500 }
if ($BatchSize -lt 1 -or $BatchSize -gt 80) { $BatchSize = 40 }

$exportEnv = $Env
$db = $DbEnv; if (-not $db) { $db = $Env }
if (-not $db) { Fail 'NEEDS-ENV' 'Which env (L1..L6) holds this branch? Re-run with -DbEnv <L?> (and -Env <L?> for the export).' }
if (-not $exportEnv -and -not $ListOnly) { Fail 'NEEDS-ENV' 'Which Pega env (L1..L6) should receive the export URL? Re-run with -Env <L?>.' }

function Invoke-DbTsv([string]$sql, [int]$maxRows) {
    $dq = Join-Path $PSScriptRoot 'Db-Query.ps1'
    $qa = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $dq, '-Env', $db, '-Sql', $sql, '-MaxRows', "$maxRows", '-Tsv')
    if ($Item) { $qa += @('-Item', $Item) }
    if ($Agent) { $qa += @('-Agent', $Agent) }
    $o = @(& powershell @qa 2>&1 | ForEach-Object { [string]$_ })
    $qc = $LASTEXITCODE
    return @{ code = $qc; lines = $o }
}

function Safe-Key([string]$cls, [string]$nm, [string]$oc) {
    $s = ($cls + '__' + $nm + '__' + ($oc -replace '^Rule-', '')) -replace '[^A-Za-z0-9_.-]', '_'
    if ($s.Length -gt 120) { $s = $s.Substring(0, 120) }
    return $s
}

# --- find branch rulesets ---
$rsHits = New-Object System.Collections.Generic.List[string]
foreach ($a in $alts) {
    $pat = '%' + ($a.ToUpperInvariant() -replace '_', '~_') + '%'
    $sql = "select distinct pyruleset from $view where upper(pyruleset) like '%\_BRANCH\_%' escape '\' and upper(pyruleset) like '$pat' escape '~' and rownum <= 50"
    $r = Invoke-DbTsv $sql 50
    if ($r.code -ne 0) {
        $r.lines | Select-Object -First 8 | ForEach-Object { Out-Line "  $_" }
        if (($r.lines -join ' ') -match 'ORA-00942') { Out-Line "  Hint: $view not visible - set config ruleLookupView to <schema>.pr4_rule_vw (user is the DBA)." }
        Fail 'DB-FAIL' "Db-Query failed on $db (exit $($r.code))."
    }
    foreach ($l in $r.lines) {
        $t = $l.Trim()
        if (-not $t -or $t -match '^(pyruleset|PX|PY|BLOCKED|Driver|rows? )' -or $t -notmatch '_Branch_') { continue }
        $rs = ($t -split "`t")[0].Trim()
        if ($rs -and -not $rsHits.Contains($rs)) { [void]$rsHits.Add($rs) }
    }
    if ($rsHits.Count) { break }
}
if (-not $rsHits.Count) {
    Fail 'NOT-FOUND' ("No branch ruleset matched '$branchId' (tried: " + ($alts -join ', ') + ") in $view on $db. Check the branch id / env, or list branches in Dev Studio App Explorer.")
}
Out-Line ("BRANCH: RULESETS " + ($rsHits -join ', '))

# --- list rules in those rulesets ---
$rules = New-Object System.Collections.Generic.List[object]
foreach ($rs in $rsHits) {
    if ($rs -notmatch '^[A-Za-z0-9_$@.-]+$') { continue }
    $sql = "select pxobjclass, pyclassname, pyrulename, pxinsname, pyruleset, pyrulesetversion from $view where upper(pyruleset) = upper('$rs') and pxobjclass like 'Rule-%' and rownum <= $($MaxRules + 1)"
    $r = Invoke-DbTsv $sql ($MaxRules + 1)
    if ($r.code -ne 0) {
        $r.lines | Select-Object -First 6 | ForEach-Object { Out-Line "  $_" }
        Fail 'DB-FAIL' "Db-Query list failed for ruleset $rs on $db."
    }
    foreach ($l in $r.lines) {
        $c = $l.Split("`t")
        if ($c.Count -lt 6 -or $c[0] -notmatch '^Rule-') { continue }
        $oc = $c[0].Trim(); $cls = $c[1].Trim(); $rn = $c[2].Trim(); $ins = $c[3].Trim(); $rrs = $c[4].Trim(); $rv = $c[5].Trim()
        $bi = $ins.IndexOf('!'); $nm = $(if ($bi -ge 0) { $ins.Substring($bi + 1) } else { $ins })
        if ($rn) { $nm = $rn }
        if (-not $cls -and $bi -gt 0) { $cls = $ins.Substring(0, $bi) }
        if (-not $cls -or $nm -notmatch '^[A-Za-z0-9_.@:-]+$' -or $oc -notmatch '^Rule-[A-Za-z0-9-]+$') { continue }
        $rules.Add([pscustomobject]@{ oc = $oc; cls = $cls; nm = $nm; ins = $ins; rs = $rrs; ver = $rv; baseRs = ($rrs -replace '(?i)_Branch_.*$', ''); key = "$cls|$nm|$oc" })
    }
}
if ($rules.Count -gt $MaxRules) {
    Out-Line "BRANCH: TRUNCATED listed $($rules.Count) (cap $MaxRules) - raise -MaxRules or filter the branch."
    $rules = [System.Collections.Generic.List[object]]@($rules | Select-Object -First $MaxRules)
}
if (-not $rules.Count) { Fail 'EMPTY' "Branch ruleset(s) found but no Rule-* rows in $view on $db." }
Out-Line "BRANCH: RULES $($rules.Count) across $($rsHits.Count) ruleset(s)"

# --- resolve BEFORE (base) keys ---
$pairs = New-Object System.Collections.Generic.List[object]
foreach ($a in $rules) {
    $status = 'NEW'; $beforeKey = ''; $bRs = $a.baseRs; $bVer = ''
    if (-not $AfterOnly -and $bRs -and $bRs -ne $a.rs -and $bRs -notmatch '(?i)_Branch_') {
        $sql = "select pxobjclass, pyclassname, pyrulename, pxinsname, pyruleset, pyrulesetversion from $view where upper(pyruleset) = upper('$(Sql-Lit $bRs)') and upper(pxobjclass) = upper('$(Sql-Lit $a.oc)') and (upper(pxinsname) = upper('$(Sql-Lit $a.ins)') or (upper(pyclassname) = upper('$(Sql-Lit $a.cls)') and upper(pyrulename) = upper('$(Sql-Lit $a.nm)'))) and rownum <= 20"
        # Order in SQL: Oracle may not honor ORDER BY with rownum wrapper; fetch and sort locally
        $r = Invoke-DbTsv $sql 20
        if ($r.code -eq 0) {
            $cands = @()
            foreach ($l in $r.lines) {
                $c = $l.Split("`t"); if ($c.Count -lt 6 -or $c[0] -notmatch '^Rule-') { continue }
                $cands += [pscustomobject]@{ oc = $c[0].Trim(); cls = $c[1].Trim(); rn = $c[2].Trim(); ins = $c[3].Trim(); rs = $c[4].Trim(); ver = $c[5].Trim() }
            }
            $best = @($cands | Sort-Object ver -Descending | Select-Object -First 1)
            if ($best.Count) {
                $b = $best[0]
                $bnm = $b.rn; if (-not $bnm) { $bi2 = $b.ins.IndexOf('!'); $bnm = $(if ($bi2 -ge 0) { $b.ins.Substring($bi2 + 1) } else { $b.ins }) }
                $bcls = $b.cls; if (-not $bcls) { $bi2 = $b.ins.IndexOf('!'); if ($bi2 -gt 0) { $bcls = $b.ins.Substring(0, $bi2) } }
                if ($bcls -and $bnm) {
                    $beforeKey = "$bcls|$bnm|$($b.oc)|$($b.rs)|$($b.ver)"
                    $bVer = $b.ver; $status = 'CHANGED' # refined to UNCHANGED after file compare
                }
            }
        }
    }
    $afterKey = "$($a.cls)|$($a.nm)|$($a.oc)|$($a.rs)|$($a.ver)"
    $pairs.Add([pscustomobject]@{ after = $afterKey; before = $beforeKey; status = $status; sk = (Safe-Key $a.cls $a.nm $a.oc); a = $a; bVer = $bVer })
}

# --- output folder + rule lists ---
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$safeBranch = ($branchId -replace '[^A-Za-z0-9_-]', '_')
if ($Item) { $root = Get-ItemSubDir $Item 'exports' } else { $root = Ensure-Dir (Join-Kit 'work\_shared\exports') }
$outDir = Ensure-Dir (Join-Path $root ("branch-$safeBranch-$stamp"))
$afterList = Join-Path $outDir 'rules-after.txt'
$beforeList = Join-Path $outDir 'rules-before.txt'
$afLines = @($pairs | ForEach-Object { $_.after } | Select-Object -Unique)
$bfLines = @($pairs | Where-Object { $_.before } | ForEach-Object { $_.before } | Select-Object -Unique)
[System.IO.File]::WriteAllLines($afterList, $afLines)
if (-not $AfterOnly) { [System.IO.File]::WriteAllLines($beforeList, $bfLines) }
Out-Line "BRANCH: LIST after=$($afLines.Count) before=$($bfLines.Count) dir=$outDir"

# index draft
$idx = New-Object System.Collections.Generic.List[string]
$idx.Add("# Branch export: $branchId")
$idx.Add("")
$idx.Add("- Env (Pega): $(if ($exportEnv) { $exportEnv } else { '(list only)' })")
$idx.Add("- Env (DB): $db")
$idx.Add("- Rulesets: $($rsHits -join ', ')")
$idx.Add("- Rules: $($pairs.Count) (MaxRules=$MaxRules)")
$idx.Add("- Mode: $(if ($AfterOnly) { 'AFTER only' } else { 'BEFORE + AFTER (default)' })")
$idx.Add("")
$idx.Add('| Key | Type | Status | After ruleset:ver | Before ruleset:ver |')
$idx.Add('|---|---|---|---|---|')
foreach ($p in $pairs) {
    $idx.Add("| $($p.a.cls).$($p.a.nm) | $($p.a.oc) | $($p.status) | $($p.a.rs):$($p.a.ver) | $(if ($p.before) { "$($p.a.baseRs):$($p.bVer)" } else { '(none - NEW)' }) |")
}
[System.IO.File]::WriteAllLines((Join-Path $outDir 'index.md'), $idx)

if ($ListOnly) {
    Out-Line "BRANCH: OK LIST-ONLY $outDir"
    Out-Line "Next: re-run without -ListOnly to export (opens ExportRuleXMLBatch via Export-Rules.ps1)."
    exit 0
}

function Invoke-ExportBatches([string[]]$lines, [string]$tag) {
    if (-not $lines.Count) { return @{ code = 0; dirs = @() } }
    $ex = Join-Path $PSScriptRoot 'Export-Rules.ps1'
    $dirs = New-Object System.Collections.Generic.List[string]
    $n = 0
    for ($i = 0; $i -lt $lines.Count; $i += $BatchSize) {
        $n++
        $chunk = @($lines[$i..([Math]::Min($i + $BatchSize - 1, $lines.Count - 1))])
        $rf = Join-Path $outDir ("$tag-batch-$n.txt")
        [System.IO.File]::WriteAllLines($rf, $chunk)
        $qa = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ex, '-Env', $exportEnv, '-RulesFile', $rf, '-DbEnv', $db)
        if ($Item) { $qa += @('-Item', $Item) } else { $qa += '-NoItem' }
        if ($UrlOnly) { $qa += '-UrlOnly' }
        if ($Agent) { $qa += @('-Agent', $Agent) }
        Out-Line "BRANCH: EXPORT $tag batch $n/$([Math]::Ceiling($lines.Count / [double]$BatchSize)) ($($chunk.Count) rules)"
        $o = @(& powershell @qa 2>&1 | ForEach-Object { [string]$_ })
        $qc = $LASTEXITCODE
        $o | ForEach-Object { Out-Line $_ }
        $m = [regex]::Match(($o -join "`n"), '(?m)^EXPORT: OK\s+(.+)$')
        if ($m.Success) { [void]$dirs.Add($m.Groups[1].Value.Trim()) }
        if ($qc -ne 0) { return @{ code = $qc; dirs = @($dirs); out = $o } }
    }
    return @{ code = 0; dirs = @($dirs) }
}

$afterRun = Invoke-ExportBatches $afLines 'after'
if ($afterRun.code -ne 0) { Fail 'EXPORT-FAIL' "AFTER export failed (exit $($afterRun.code)). See BRANCH/EXPORT lines above." }
$beforeRun = @{ code = 0; dirs = @() }
if (-not $AfterOnly -and $bfLines.Count) {
    $beforeRun = Invoke-ExportBatches $bfLines 'before'
    if ($beforeRun.code -ne 0) { Out-Line "BRANCH: WARN BEFORE export failed (exit $($beforeRun.code)) - keeping AFTER; before.xml may be missing." }
}

# --- map XML files by Class|Name|Type ---
function Map-ExportDir([string]$dir) {
    $map = @{}
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { return $map }
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Filter '*.xml' -File -Recurse -ErrorAction SilentlyContinue)) {
        try {
            $doc = New-Object System.Xml.XmlDocument
            $doc.PreserveWhitespace = $false
            $doc.Load($f.FullName)
            $root = $doc.DocumentElement
            $oc = ''; $nm = ''; $cls = ''
            $n1 = $root.SelectSingleNode('pxObjClass'); if ($n1) { $oc = $n1.InnerText.Trim() }
            $n2 = $root.SelectSingleNode('pyRuleName'); if ($n2) { $nm = $n2.InnerText.Trim() }
            $n3 = $root.SelectSingleNode('pyClassName'); if ($n3) { $cls = $n3.InnerText.Trim() }
            if ($oc -and $nm) {
                $k = "$cls|$nm|$oc"
                $map[$k] = $f.FullName
            }
        } catch { }
    }
    return $map
}
$afterMap = @{}
foreach ($d in $afterRun.dirs) { $m = Map-ExportDir $d; foreach ($k in $m.Keys) { $afterMap[$k] = $m[$k] } }
$beforeMap = @{}
foreach ($d in $beforeRun.dirs) { $m = Map-ExportDir $d; foreach ($k in $m.Keys) { $beforeMap[$k] = $m[$k] } }

$rulesDir = Ensure-Dir (Join-Path $outDir 'rules')
$newN = 0; $chgN = 0; $uncN = 0; $missN = 0
$idx2 = New-Object System.Collections.Generic.List[string]
$idx2.Add("# Branch export: $branchId")
$idx2.Add("")
$idx2.Add("- Env (Pega): $exportEnv   DB: $db")
$idx2.Add("- Rulesets: $($rsHits -join ', ')")
$idx2.Add("- Mode: $(if ($AfterOnly) { 'AFTER only' } else { 'BEFORE + AFTER' })")
$idx2.Add("- After export dirs: $((@($afterRun.dirs) -join '; '))")
if (-not $AfterOnly) { $idx2.Add("- Before export dirs: $((@($beforeRun.dirs) -join '; '))") }
$idx2.Add("")
$idx2.Add('| Rule | Type | Status | Diff bytes | Folder |')
$idx2.Add('|---|---|---|---|---|')

foreach ($p in $pairs) {
    $rk = $p.a.key
    $dir = Ensure-Dir (Join-Path $rulesDir $p.sk)
    $aPath = $afterMap[$rk]
    $status = $p.status
    $diffBytes = ''
    if ($aPath -and (Test-Path -LiteralPath $aPath)) {
        Copy-Item -LiteralPath $aPath -Destination (Join-Path $dir 'after.xml') -Force
    } else {
        $status = 'MISSING-AFTER'; $missN++
        [System.IO.File]::WriteAllText((Join-Path $dir 'MISSING-AFTER.txt'), "No XML for $rk in the AFTER export.`n")
    }
    if ($AfterOnly) {
        if ($status -ne 'MISSING-AFTER') { $status = 'AFTER-ONLY' }
    } elseif ($p.before) {
        # before map key is Class|Name|Type (without ruleset)
        $bk = ($p.before -split '\|')[0..2] -join '|'
        $bPath = $beforeMap[$bk]
        if ($bPath -and (Test-Path -LiteralPath $bPath)) {
            Copy-Item -LiteralPath $bPath -Destination (Join-Path $dir 'before.xml') -Force
            if ((Test-Path -LiteralPath (Join-Path $dir 'after.xml'))) {
                $ba = [System.IO.File]::ReadAllBytes((Join-Path $dir 'before.xml'))
                $aa = [System.IO.File]::ReadAllBytes((Join-Path $dir 'after.xml'))
                # strip volatile operator / datetime-ish noise? keep raw compare for status; diff size = byte delta
                if ($ba.Length -eq $aa.Length) {
                    $same = $true
                    for ($i = 0; $i -lt $ba.Length; $i++) { if ($ba[$i] -ne $aa[$i]) { $same = $false; break } }
                    if ($same) { $status = 'UNCHANGED'; $uncN++ } else { $status = 'CHANGED'; $chgN++; $diffBytes = [string][Math]::Abs($aa.Length - $ba.Length) }
                } else {
                    $status = 'CHANGED'; $chgN++; $diffBytes = [string][Math]::Abs($aa.Length - $ba.Length)
                }
            }
        } else {
            # DB said base exists but export missed it
            if ($status -ne 'MISSING-AFTER') { $status = 'CHANGED' }; $chgN++
            [System.IO.File]::WriteAllText((Join-Path $dir 'MISSING-BEFORE.txt'), "DB had base key $($p.before) but no XML in the BEFORE export.`n")
        }
    } else {
        if ($status -ne 'MISSING-AFTER') { $status = 'NEW'; $newN++; [System.IO.File]::WriteAllText((Join-Path $dir 'NEW.txt'), "No base ruleset copy (new in branch).`n") }
    }
    $idx2.Add("| $($p.a.cls).$($p.a.nm) | $($p.a.oc) | $status | $diffBytes | rules\$($p.sk)\ |")
}
$idx2.Add("")
$idx2.Add("Summary: NEW=$newN CHANGED=$chgN UNCHANGED=$uncN MISSING-AFTER=$missN AFTER-ONLY=$(if ($AfterOnly) { $pairs.Count } else { 0 })")
[System.IO.File]::WriteAllLines((Join-Path $outDir 'index.md'), $idx2)
Write-TextFile (Join-Path $root '_last_branch_export.txt') $outDir

if ($Review -and -not $AfterOnly -and $beforeRun.dirs.Count -and $afterRun.dirs.Count) {
    $rv = Join-Path $PSScriptRoot 'Review-RuleExport.ps1'
    $qa = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $rv, '-Path', $afterRun.dirs[0], '-CompareTo', $beforeRun.dirs[0])
    if ($Item) { $qa += @('-Story', $Item) }
    Out-Line 'BRANCH: REVIEW running Review-RuleExport -CompareTo (first after vs first before batch)'
    & powershell @qa 2>&1 | ForEach-Object { Out-Line $_ }
}

Out-Line "BRANCH: OK $outDir"
Out-Line "Summary: NEW=$newN CHANGED=$chgN UNCHANGED=$uncN MISSING-AFTER=$missN"
exit 0
