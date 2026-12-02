<#
.SYNOPSIS
  Code-review style listing of a Pega rule export (ExportRuleXMLBatch zip/folder), with a review checklist and optional diff.
.DESCRIPTION
  Parses each rule XML (<pagedata> root) and prints: identity (class, type, ruleset:version, status, checked-out / branch),
  parameters, pages & classes, and the rule body:
    Activities / Validate:   step table + per-step detail (label, precondition, method, step page, params, loop, jumps, on-exception)
    Data transforms (Model): action tree (SET, WHEN, FOR_EACH_PAGE_IN, APPLY_MODEL ...) with disabled rows marked
    When rules:               conditions and logic string
    Data pages:               data sources, parameters
    Flows:                    shapes and connectors
    Properties:               type, mode, usage
    Other types (e.g. Report Definitions): generic listing of repeating groups (best effort)
  plus _summary.txt NOT FOUND lines and a checklist: missing toggle guard, hard-coded values, Obj-Browse/Obj-Open without
  error handling, StepStatusFail not handled, commits inside loops, failure paths without Log-Message.
  -CompareTo <other export> adds a line diff per rule (old = CompareTo, new = Path).
  Operator names/IDs from the XML are NOT printed.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Review-RuleExport.ps1 -Path latest
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Review-RuleExport.ps1 -Path exports\RuleExports_B -CompareTo exports\RuleExports_A
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Review-RuleExport.ps1 -Path latest -Rule RunAutoAssignQueued -Story B-1234567
#>
param(
    [string]$Path = 'latest',
    [string]$CompareTo,
    [string]$Rule,
    [string]$Story,
    [int]$MaxKB = 0,
    [switch]$NoDetail,
    [switch]$Quiet
)
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig
if ($MaxKB -le 0) { $MaxKB = [int]$cfg.maxOutputKB }
$exportsDir = Ensure-Dir (Join-Kit 'work\_shared\exports')

function Resolve-Export([string]$p) {
    if ($p -eq 'latest') {
        $last = Join-Path $exportsDir '_last_export.txt'
        $d = @(Get-ChildItem -LiteralPath $exportsDir -Directory | Sort-Object LastWriteTime -Descending | Select-Object -First 1)
        if ($d.Count -eq 0) { throw 'No exports yet. Run tools\Export-Rules.ps1 first.' }
        if (Test-Path -LiteralPath $last) { $lp = (Read-TextFile $last).Trim(); if ($lp -and (Test-Path -LiteralPath $lp)) { return $lp } }
        return $d[0].FullName
    }
    if (-not (Test-Path -LiteralPath $p)) {
        $alt = Join-Path $exportsDir $p
        if (Test-Path -LiteralPath $alt) { $p = $alt } else { throw "Not found: $p" }
    }
    $full = (Resolve-Path -LiteralPath $p).ProviderPath
    if ($full.ToLowerInvariant().EndsWith('.zip')) {
        $dest = Join-Path $exportsDir ([System.IO.Path]::GetFileNameWithoutExtension($full))
        Expand-ZipTo $full $dest | Out-Null
        return $dest
    }
    if ($full.ToLowerInvariant().EndsWith('.xml')) { return $full }
    return $full
}

# ---------- helpers ----------
$META = @{}; foreach ($m in 'pxObjClass pyTempPlaceHolder pyExpressionGadget pyStepsParamUI pyStepsParamUIRemoved pxSubscript pyParametersParamType pxCreateOperator pxCreateDateTime pxCreateSystemID pxCreateOpName pxUpdateOperator pxUpdateOpName pxUpdateDateTime pzIndexOwnerKey pzIndexes pyExpanded pyColumnExpanded'.Split(' ')) { $META[$m] = 1 }
function T($node, [string]$xp) { if ($null -eq $node) { return '' }; $x = $node.SelectSingleNode($xp); if ($null -eq $x) { return '' }; return $x.InnerText.Trim() }
function Rows($node, [string]$name) { if ($null -eq $node) { return @() }; $x = $node.SelectSingleNode($name); if ($null -eq $x) { return @() }; return @($x.SelectNodes('rowdata')) }
function One([string]$s, [int]$n = 0) { $s = ($s -replace '\s+', ' ').Trim(); if ($n -gt 0 -and $s.Length -gt $n) { $s = $s.Substring(0, $n - 3) + '...' }; return $s }
function Leaves($node) {
    # name=value pairs of non-meta leaf children (one level), as list
    $o = New-Object System.Collections.Generic.List[string]
    if ($null -eq $node) { return ,$o }
    foreach ($c in $node.ChildNodes) {
        if ($c.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
        if ($META.ContainsKey($c.LocalName)) { continue }
        if ($c.SelectSingleNode('*')) { continue }
        $v = $c.InnerText.Trim(); if (-not $v) { continue }
        $o.Add(('{0}={1}' -f $c.LocalName, (One $v 200)))
    }
    return ,$o
}
$ACTMAP = @{ '1' = 'jump'; '2' = 'continue'; '3' = 'skip step'; '4' = 'exit iteration'; '5' = 'skip whens'; '6' = 'exit activity' }
function Act([string]$code, [string]$label) { $a = $ACTMAP[$code]; if (-not $a) { $a = "code $code" }; if ($code -eq '1' -and $label) { $a = "jump to $label" }; return $a }

function Get-StepInfo($s, [string]$num) {
    $m = T $s 'pyStepsActivityName'
    $label = T $s 'pyStepsBlockName'
    $page = T $s 'pyStepsObjectName'
    $desc = T $s 'pyStepsDescription'
    $pre = New-Object System.Collections.Generic.List[string]
    if (T $s 'pyStepsPreCondition') {
        foreach ($r in (Rows $s 'pyStepsPreCondParams')) {
            $w = T $r 'pyStepsPreCondParamsWhen'; if (-not $w) { continue }
            $pre.Add(('when {0} : true->{1}, false->{2}' -f (One $w 160), (Act (T $r 'pyStepsPreCondParamsWhenTrue') (T $r 'pyStepsPreCondParamsWhenTruePrms')), (Act (T $r 'pyStepsPreCondParamsWhenFalse') (T $r 'pyStepsPreCondParamsWhenFalsePrms'))))
        }
    }
    $tr = New-Object System.Collections.Generic.List[string]
    foreach ($r in (Rows $s 'pyStepsTransParams')) {
        $w = T $r 'pyStepsTransParamsWhen'; if (-not $w) { continue }
        $tr.Add(('if {0} : true->{1}, false->{2}' -f (One $w 160), (Act (T $r 'pyStepsTransParamsWhenTrue') (T $r 'pyStepsTransParamsWhenTruePrms')), (Act (T $r 'pyStepsTransParamsWhenFalse') (T $r 'pyStepsTransParamsWhenFalsePrms'))))
    }
    $params = New-Object System.Collections.Generic.List[string]
    $cp = $s.SelectSingleNode('pyStepsCallParams'); foreach ($l in (Leaves $cp)) { $params.Add($l) }
    foreach ($r in (Rows $s 'pyParamArray')) {
        $pn = T $r 'PropertiesName'; $pv = T $r 'PropertiesValue'
        if ($pn) { $params.Add(('{0} = {1}' -f $pn, (One $pv 200))); continue }
        $pn = T $r 'pyParametersParamName'
        if ($pn) { $params.Add(('{0} = {1}' -f $pn, (One (T $r 'pyParametersParamValue') 200))); continue }
        $lv = Leaves $r; if ($lv.Count) { $params.Add(($lv -join ', ')) }
    }
    $loop = ''
    $rd = $s.SelectSingleNode('pyStepsRepeatDef')
    if ($rd) {
        $hr = T $rd 'pyStepsRepeatDefHasRepeat'
        if ($hr) { $loop = $hr; $fe = T $rd 'pyForEachProperty'; if ($fe) { $loop += " $fe" }; $st = T $rd 'pyStepsRepeatDefStop'; if ($st) { $loop += " until $st" } }
    }
    $onex = T $s 'pyOnException'
    $kids = @(Rows $s 'pySteps')
    return [pscustomobject]@{ num = $num; method = $m; label = $label; page = $page; desc = $desc; pre = $pre; trans = $tr; params = $params; loop = $loop; onex = $onex; kids = $kids; node = $s }
}
function Flatten-Steps($rows, [string]$prefix, [bool]$inLoop, $acc) {
    $i = 0
    foreach ($s in $rows) {
        if ((T $s 'pxObjClass') -ne 'Embed-ActivitySteps' -and -not (T $s 'pyStepsActivityName')) { continue }
        $i++
        $num = if ($prefix) { "$prefix.$i" } else { "$i" }
        $si = Get-StepInfo $s $num
        $si | Add-Member -NotePropertyName inLoop -NotePropertyValue ($inLoop -or [bool]$si.loop)
        $acc.Add($si)
        if ($si.kids.Count) { Flatten-Steps $si.kids $num ($inLoop -or [bool]$si.loop) $acc }
    }
}

function Review-Activity($doc, $out, $chk) {
    $root = $doc.DocumentElement
    $steps = New-Object System.Collections.Generic.List[object]
    Flatten-Steps (Rows $root 'pySteps') '' $false $steps
    $out.Add(''); $out.Add("Steps ($($steps.Count)):")
    $out.Add('| # | Label | Method | Step page | When/Jumps | Description |'); $out.Add('|---|---|---|---|---|---|')
    foreach ($s in $steps) {
        $wj = @(); if ($s.pre.Count) { $wj += 'when' }; if ($s.trans.Count) { $wj += "jumps:$($s.trans.Count)" }; if ($s.loop) { $wj += "loop:$($s.loop.Split(' ')[0])" }
        $out.Add(('| {0} | {1} | {2} | {3} | {4} | {5} |' -f $s.num, $s.label, (One $s.method 50), (One $s.page 40), ($wj -join ' '), (One $s.desc 70)).Replace("`n", ' '))
    }
    if (-not $NoDetail) {
        $out.Add(''); $out.Add('Step detail:'); $out.Add('```')
        foreach ($s in $steps) {
            $hdr = "STEP $($s.num)"; if ($s.label) { $hdr += " [$($s.label)]" }; $hdr += "  $($s.method)"; if ($s.page) { $hdr += "  on $($s.page)" }
            $out.Add($hdr)
            if ($s.desc) { $out.Add("    desc: $(One $s.desc 200)") }
            if ($s.loop) { $out.Add("    loop: $($s.loop)") }
            foreach ($p in $s.pre) { $out.Add("    pre:  $p") }
            foreach ($p in $s.params) { $out.Add("    arg:  $p") }
            foreach ($p in $s.trans) { $out.Add("    post: $p") }
            if ($s.onex) { $out.Add("    on-exception: jump to $($s.onex)") }
        }
        $out.Add('```')
    }
    # ---------- checklist ----------
    $all = ($steps | ForEach-Object { ($_.pre -join ' ') + ' ' + ($_.trans -join ' ') + ' ' + ($_.params -join ' ') + ' ' + $_.method }) -join "`n"
    if ($all -notmatch '(?i)Toggle_|pzIsToggleEnabled|ToggleOn') { $chk.Add('WARN  No toggle guard found (no Toggle_* when / pzIsToggleEnabled). New logic should be behind a Toggle_<Feature> when rule (see Toggle_RevampedAutoAssign).') }
    else { $chk.Add('OK    Toggle guard present (' + (([regex]::Matches($all, 'Toggle_[A-Za-z0-9]+') | ForEach-Object { $_.Value } | Select-Object -Unique) -join ', ') + ').') }
    $labels = @{}; foreach ($s in $steps) { if ($s.label) { $labels[$s.label] = $s } }
    $idxOf = @{}; for ($k = 0; $k -lt $steps.Count; $k++) { $idxOf[$steps[$k].num] = $k }
    $hard = New-Object System.Collections.Generic.List[string]
    $rxLit = New-Object System.Text.RegularExpressions.Regex('"([^"]{2,})"')
    foreach ($s in $steps) {
        foreach ($p in $s.params) {
            if ($p -match '^(Message|LoggingLevel|GenerateStackTrace|SendToTracer)=') { continue }
            $v = $p; if ($p -match ' = (.*)$') { $v = $Matches[1] }
            $v2 = [regex]::Replace($v, '@(getDataSystemSetting|when|String\.\w+|Utilities\.\w+|equals\w*)\([^)]*\)', '')
            foreach ($m in $rxLit.Matches($v2)) { $lit = $m.Groups[1].Value; if ($lit -notmatch '^(true|false|Y|N|yes|no|\s+)$') { $hard.Add("step $($s.num): ""$lit"" in $(One $p 100)") } }
            if ($v2 -match '(?<![\w.])(\d{2,})(?![\w.])' -and $p -notmatch '^(MaxRecords|Limit)=') { $hard.Add("step $($s.num): number $($Matches[1]) in $(One $p 100)") }
        }
    }
    if ($hard.Count) { $chk.Add("INFO  Hard-coded values ($($hard.Count)) - consider a Data-Admin-System-Setting, parameter or data page:"); foreach ($h in @($hard | Select-Object -First 15)) { $chk.Add("        $h") }; if ($hard.Count -gt 15) { $chk.Add("        ... $($hard.Count - 15) more") } }
    else { $chk.Add('OK    No obvious hard-coded literals in step arguments.') }
    function Has-FailCheck($s) {
        if ($s.onex) { return $true }
        if (($s.trans -join ' ') -match '(?i)StepStatus(Fail|Good)|hasMessages|pxIsFailed|StepStatusWarn') { return $true }
        $k = $idxOf[$s.num]
        if ($k + 1 -lt $steps.Count -and (($steps[$k + 1].pre -join ' ') -match '(?i)StepStatus|hasMessages')) { return $true }
        return $false
    }
    $obj = @($steps | Where-Object { $_.method -match '^Obj-(Browse|Open|Open-By-Handle)$' -and -not (Has-FailCheck $_) })
    if ($obj.Count) { $chk.Add('WARN  Obj-Browse/Obj-Open without error handling (no StepStatusFail jump, on-exception, or next-step status check): steps ' + (($obj | ForEach-Object { "$($_.num) $($_.method)" }) -join ', ')) }
    else { $chk.Add('OK    Every Obj-Browse/Obj-Open step checks its status.') }
    $risky = @($steps | Where-Object { $_.method -match '^(Obj-Save|Obj-Delete|Commit|Connect-|Call |Apply-DataTransform|Queue-For-Processing|Page-Unlock)' -and -not (Has-FailCheck $_) })
    if ($risky.Count) { $chk.Add('WARN  StepStatusFail not handled after: ' + ((@($risky | Select-Object -First 25) | ForEach-Object { "$($_.num) $(One $_.method 40)" }) -join ', ') + $(if ($risky.Count -gt 25) { " ... +$($risky.Count - 25)" } else { '' })) }
    else { $chk.Add('OK    Save/Commit/Call/Connect steps all check status.') }
    $loopCommit = @($steps | Where-Object { $_.inLoop -and ($_.method -eq 'Commit' -or ($_.method -eq 'Obj-Save' -and (($_.params -join ' ') -match '(?i)WriteNow=true'))) })
    if ($loopCommit.Count) { $chk.Add('WARN  Commit / Obj-Save WriteNow inside a loop: steps ' + (($loopCommit | ForEach-Object { $_.num }) -join ', ') + ' (batch outside the loop if possible).') }
    else { $chk.Add('OK    No Commit inside a loop.') }
    # failure paths: transitions that react to a failure and jump/exit; is there a Log-Message on that path?
    $noLog = New-Object System.Collections.Generic.List[string]
    foreach ($s in $steps) {
        foreach ($t in $s.trans) {
            if ($t -notmatch '(?i)StepStatusFail|Fail') { continue }
            $tgt = $null
            if ($t -match 'true->jump to (\S+)') { $tgt = $Matches[1].TrimEnd(',') }
            $logged = $false
            if ($tgt -and $labels.ContainsKey($tgt)) {
                $k = $idxOf[$labels[$tgt].num]
                for ($j = $k; $j -lt [Math]::Min($steps.Count, $k + 4); $j++) { if ($steps[$j].method -eq 'Log-Message' -or $steps[$j].method -match 'Log') { $logged = $true; break } }
            } elseif ($t -match 'true->exit activity') { $logged = $false } else { continue }
            if (-not $logged) { $noLog.Add("step $($s.num) -> $(if ($tgt) { $tgt } else { 'exit activity' })") }
        }
    }
    if ($noLog.Count) { $chk.Add('INFO  Failure paths without a Log-Message within 3 steps of the target: ' + ((@($noLog | Select-Object -Unique -First 20)) -join '; ')) }
    else { $chk.Add('OK    Failure paths log (or there are none).') }
}

function Review-Model($doc, $out, $chk) {
    $root = $doc.DocumentElement
    $out.Add(''); $out.Add('Actions:'); $out.Add('```')
    $cnt = @{ n = 0; dis = 0 }
    $walk = $null
    $walk = {
        param($rows, [int]$depth)
        foreach ($r in $rows) {
            if ((T $r 'pxObjClass') -ne 'Embed-ModelParams') { continue }
            $cnt.n++
            $id = T $r 'pyPropertyStepId'; $a = T $r 'pyActionName'; $tg = T $r 'pyPropertiesName'; $v = T $r 'pyPropertiesValue'
            $dis = ''; if ((T $r 'pyDisabled') -eq 'true') { $dis = '[DISABLED] '; $cnt.dis++ }
            $line = ('{0}{1,-6} {2}{3,-16} {4}' -f ('  ' * $depth), $id, $dis, $a, $tg)
            if ($v) { $line += '  =  ' + (One $v 220) }
            $out.Add($line)
            $kids = @(Rows $r 'pyProperties'); if ($kids.Count) { & $walk $kids ($depth + 1) }
        }
    }
    & $walk (Rows $root 'pyProperties') 0
    $out.Add('```')
    $txt = ($out -join "`n")
    if ($txt -notmatch '(?i)Toggle_|pzIsToggleEnabled') { $chk.Add('WARN  No toggle guard (WHEN Toggle_*) in this data transform. Guard new logic with a Toggle_<Feature> when rule.') } else { $chk.Add('OK    Toggle guard present.') }
    if ($cnt.dis) { $chk.Add("INFO  $($cnt.dis) disabled row(s) - confirm they are intentional (or remove).") }
    $lits = @($out | Where-Object { $_ -match '=\s+"[^"]{2,}"' -and $_ -notmatch '"(true|false)"' })
    if ($lits.Count) { $chk.Add("INFO  Hard-coded string values in $($lits.Count) SET row(s), e.g.: " + (One ($lits[0].Trim()) 140)) }
}

function Review-When($doc, $out, $chk) {
    $root = $doc.DocumentElement
    $out.Add(''); $out.Add('Conditions (logic: ' + (T $root 'pyLogic') + '):')
    foreach ($r in (Rows $root 'pyCondition')) {
        $out.Add(('  {0}: {1}  [{2} {3}]  ({4})' -f (T $r 'pyConditionLabel'), (One (T $r 'pyConditionValue1') 200), (T $r 'pyConditionOperation'), (T $r 'pyConditionFieldName'), (One (T $r 'pyConditionValue1String') 120)))
    }
}

function Review-DataPage($doc, $out, $chk) {
    $root = $doc.DocumentElement
    foreach ($k in ('pyStructure pyClassName pyScope pyRefreshStrategy pyRefreshWhen pyReadOnly pyEditMode'.Split(' '))) { $v = T $root $k; if ($v) { $out.Add("  $k = $v") } }
    $out.Add(''); $out.Add('Data sources:')
    foreach ($r in (Rows $root 'pyDataSourceList')) {
        $out.Add(('  - {0}: {1}  (when: {2}, class {3})' -f (T $r 'pyDeclarePagesDataSource'), (T $r 'pyDataSourceHolder'), (T $r 'pySourceWhen'), (T $r 'pyClassName')))
        foreach ($p in (Rows $r 'pyActivityParams')) { $nm = T $p 'pyName'; if ($nm) { $out.Add("      param $nm ($((T $p 'pyParameterType')), $((T $p 'pyParameterInOut')))") } }
    }
}

function Review-Flow($doc, $out, $chk) {
    $root = $doc.DocumentElement
    $mp = $root.SelectSingleNode('pyModelProcess')
    $out.Add(''); $out.Add('Shapes:')
    foreach ($r in (Rows $mp 'pyShapes')) {
        $out.Add(('  {0,-12} {1,-28} {2}  {3}' -f $r.GetAttribute('REPEATINGINDEX'), ((T $r 'pxObjClass') -replace '^Data-MO-', ''), (T $r 'pyMOName'), (T $r 'pyImplementation')))
    }
    $out.Add('Connectors:')
    foreach ($r in (Rows $mp 'pyConnectors')) {
        $c = ('  {0} -> {1}  [{2}' -f (T $r 'pyFrom'), (T $r 'pyTo'), (T $r 'pyConditionType'))
        $e = T $r 'pyExpression'; if ($e) { $c += ": $e" }; $c += ']'
        $dt = T $r 'pyModel'; if ($dt) { $c += "  applies DT $dt" }
        $out.Add($c)
    }
}

function Review-Generic($doc, $out, $chk) {
    $root = $doc.DocumentElement
    $skip = @('pxRuleReferences', 'pxWarnings', 'pxNamedPageReferences', 'pySystemParameters', 'pyActivityRolesList', 'pyActivityPrivilegeList', 'pxAPIMethodReferences', 'pyParameters', 'pyPagesAndClasses', 'pyLocalParameters')
    foreach ($c in $root.ChildNodes) {
        if ($c.NodeType -ne [System.Xml.XmlNodeType]::Element -or -not $c.SelectSingleNode('rowdata') -or $skip -contains $c.LocalName) { continue }
        $rows = @($c.SelectNodes('rowdata'))
        $out.Add(''); $out.Add("$($c.LocalName) ($($rows.Count) rows):")
        foreach ($r in @($rows | Select-Object -First 60)) { $lv = Leaves $r; if ($lv.Count) { $out.Add('  - ' + (One ($lv -join '; ') 300)) } }
    }
}

function Review-File([string]$f) {
    $doc = New-Object System.Xml.XmlDocument
    $doc.PreserveWhitespace = $false
    try { $doc.Load($f) } catch { return @{ key = [System.IO.Path]::GetFileName($f); text = "## $([System.IO.Path]::GetFileName($f))`nCould not parse XML: $($_.Exception.Message)"; checks = @() } }
    $root = $doc.DocumentElement
    $oc = T $root 'pxObjClass'; $nm = T $root 'pyRuleName'; $cls = T $root 'pyClassName'
    $out = New-Object System.Collections.Generic.List[string]
    $chk = New-Object System.Collections.Generic.List[string]
    $out.Add("## $oc  $cls . $nm")
    $out.Add("File: $([System.IO.Path]::GetFileName($f))")
    $rs = T $root 'pyRuleSet'; $rv = T $root 'pyRuleSetVersion'
    $id = "Ruleset: ${rs}:$rv   Status: $(T $root 'pzStatus')   Available: $(T $root 'pyRuleAvailable')   Last saved (GMT): $(T $root 'pxSaveDateTime')"
    $out.Add($id)
    $co = 'no'
    if (T $root 'pxInstanceLockedBy') { $co = 'YES - rule is locked/checked out (pxInstanceLockedBy set)' }
    if ($rs.EndsWith('@')) { $co = 'YES - this is a private (checked-out) copy' }
    $br = ''; if ($rs -match '_Branch_') { $br = '   Branch ruleset: yes' }
    $out.Add("Checked out: $co$br")
    foreach ($k in @('pyLabel', 'pyDescription', 'pyUsage', 'pyMemo')) { $v = T $root $k; if ($v -and $v -ne $nm) { $out.Add("${k}: $(One $v 300)") } }
    $params = @(Rows $root 'pyParameters' | Where-Object { T $_ 'pyParametersParamName' })
    if ($params.Count) { $out.Add('Parameters: ' + (($params | ForEach-Object { '{0} ({1} {2}{3})' -f (T $_ 'pyParametersParamName'), (T $_ 'pyParametersParamInOut'), (T $_ 'pyParametersParamType'), $(if ((T $_ 'pyParametersParamReq') -match '^(-1|true)$') { ', required' } else { '' }) }) -join '; ')) }
    $locals = @(Rows $root 'pyLocalParameters' | Where-Object { T $_ 'pyParametersParamName' })
    if ($locals.Count) { $out.Add('Locals: ' + (($locals | ForEach-Object { '{0} ({1})' -f (T $_ 'pyParametersParamName'), (T $_ 'pyParametersParamType') }) -join '; ')) }
    $pc = @(Rows $root 'pyPagesAndClasses' | Where-Object { T $_ 'pyPagesAndClassesPage' })
    if ($pc.Count) { $out.Add('Pages & classes: ' + (($pc | ForEach-Object { '{0}={1}' -f (T $_ 'pyPagesAndClassesPage'), (T $_ 'pyPagesAndClassesClass') }) -join '; ')) }
    $warns = @(Rows $root 'pxWarnings' | Where-Object { T $_ 'pxWarningName' })
    if ($warns.Count) { $out.Add('Guardrail warnings: ' + (($warns | ForEach-Object { '{0}{1}' -f (T $_ 'pxWarningName'), $(if ((T $_ 'pxIsWarningJustified') -eq 'true') { ' (justified)' } else { ' (NOT justified)' }) }) -join '; ')) }
    switch ($oc) {
        'Rule-Obj-Activity' { Review-Activity $doc $out $chk }
        'Rule-Obj-Validate' { Review-Activity $doc $out $chk; Review-Generic $doc $out $chk }
        'Rule-Obj-Model' { Review-Model $doc $out $chk }
        'Rule-Obj-When' { Review-When $doc $out $chk }
        'Rule-Declare-Pages' { Review-DataPage $doc $out $chk }
        'Rule-Obj-Flow' { Review-Flow $doc $out $chk }
        'Rule-Obj-Property' { foreach ($k in ('pyStringType pyPropertyModeLabel pyPropertyMode pyPageClass pyTableType pyExpectedLength'.Split(' '))) { $v = T $root $k; if ($v) { $out.Add("  $k = $v") } } }
        default { $out.Add("(No dedicated parser for $oc - generic listing; verify against the rule form.)"); Review-Generic $doc $out $chk }
    }
    if ($chk.Count) { $out.Add(''); $out.Add('Checklist:'); foreach ($c in $chk) { if ($c.StartsWith(' ')) { $out.Add($c) } else { $out.Add('- ' + $c) } } }
    $fact = [ordered]@{ type = $oc; class = $cls; name = $nm; ruleset = $rs; version = $rv; saved = (T $root 'pxSaveDateTime'); checkedOut = ($co -ne 'no'); warn = @($chk | Where-Object { $_ -like 'WARN*' }).Count }
    return @{ key = "$oc|$cls|$nm"; text = ($out -join "`n"); checks = $chk; file = $f; fact = $fact }
}

function Review-Export([string]$dir) {
    $files = @()
    if ((Test-Path -LiteralPath $dir -PathType Leaf)) { $files = @(Get-Item -LiteralPath $dir) } else { $files = @(Get-ChildItem -LiteralPath $dir -Filter '*.xml' -File -Recurse | Sort-Object Name) }
    if ($Rule) { $files = @($files | Where-Object { $_.Name -like "*__${Rule}__*" -or $_.Name -like "*$Rule*" }) }
    $res = [ordered]@{}
    foreach ($f in $files) { $r = Review-File $f.FullName; $res[$r.key] = $r }
    $summary = @()
    $sp = $null; if (Test-Path -LiteralPath $dir -PathType Container) { $sp = Join-Path $dir '_summary.txt' }
    if ($sp -and (Test-Path -LiteralPath $sp)) { $summary = @(Get-Content -LiteralPath $sp) }
    return @{ dir = $dir; res = $res; summary = $summary }
}

function Diff-Lines([string[]]$a, [string[]]$b) {
    # LCS diff on the middle after trimming common prefix/suffix. Returns changed lines ('-' old, '+' new),
    # each group preceded by the nearest unchanged STEP/section header for context.
    $o = New-Object System.Collections.Generic.List[string]
    $hdrRx = '^(STEP |## |Steps|Actions|Shapes|Connectors|Conditions|Data sources|Parameters|Checklist)'
    $st = @{ hdr = ''; shown = '' }
    $p = 0; while ($p -lt $a.Length -and $p -lt $b.Length -and $a[$p] -eq $b[$p]) { if ($a[$p] -match $hdrRx) { $st.hdr = $a[$p] }; $p++ }
    $sa = $a.Length - 1; $sb = $b.Length - 1
    while ($sa -ge $p -and $sb -ge $p -and $a[$sa] -eq $b[$sb]) { $sa--; $sb-- }
    $xa = @(); if ($sa -ge $p) { $xa = $a[$p..$sa] }
    $xb = @(); if ($sb -ge $p) { $xb = $b[$p..$sb] }
    $emit = { param([string]$line) if ($st.hdr -and $st.shown -ne $st.hdr) { $o.Add('  @@ ' + $st.hdr); $st.shown = $st.hdr }; $o.Add($line) }
    $n = $xa.Length; $m = $xb.Length
    if ($n * $m -gt 4000000) { foreach ($x in $xa) { & $emit "- $x" }; foreach ($y in $xb) { & $emit "+ $y" }; return ,$o }
    $LCS = New-Object 'int[,]' ($n + 1), ($m + 1)
    for ($i = $n - 1; $i -ge 0; $i--) { for ($j = $m - 1; $j -ge 0; $j--) { if ($xa[$i] -eq $xb[$j]) { $LCS[$i, $j] = $LCS[($i + 1), ($j + 1)] + 1 } else { $down = $LCS[($i + 1), $j]; $right = $LCS[$i, ($j + 1)]; if ($down -ge $right) { $LCS[$i, $j] = $down } else { $LCS[$i, $j] = $right } } } }
    $i = 0; $j = 0
    while ($i -lt $n -and $j -lt $m) {
        if ($xa[$i] -eq $xb[$j]) { if ($xa[$i] -match $hdrRx) { $st.hdr = $xa[$i] }; $i++; $j++ }
        elseif ($LCS[($i + 1), $j] -ge $LCS[$i, ($j + 1)]) { if ($xa[$i] -match $hdrRx) { $st.hdr = $xa[$i] }; & $emit "- $($xa[$i])"; $i++ }
        else { & $emit "+ $($xb[$j])"; $j++ }
    }
    while ($i -lt $n) { & $emit "- $($xa[$i])"; $i++ }
    while ($j -lt $m) { & $emit "+ $($xb[$j])"; $j++ }
    return ,$o
}

# ---------- main ----------
$dir = Resolve-Export $Path
$new = Review-Export $dir
$out = New-Object System.Text.StringBuilder
function W([string]$s = '') { [void]$out.AppendLine($s) }
$ename = [System.IO.Path]::GetFileName($dir.TrimEnd('\', '/'))
W "# Rule export review: $ename"
W "_$($script:AiLabel) Review only - no rule was changed. Do not Save/check in without the owner's OK._"
W ''
W "Export: $dir   Rules parsed: $($new.res.Count)"
if ($new.summary.Count) {
    $nf = @($new.summary | Where-Object { $_ -match 'NOT FOUND' }); $fe = @($new.summary | Where-Object { $_ -match 'FOUND\(\)' })
    W "_summary.txt: $(@($new.summary | Where-Object { $_ -match ' : ' }).Count) requested, $($nf.Count) NOT FOUND, $($fe.Count) found without XML"
    foreach ($l in $nf) { W "  NOT FOUND: $l" }
    foreach ($l in $fe) { W "  FOUND, no XML file (type not exportable this way): $l" }
}
W ''
W '## Checklist summary'
foreach ($k in $new.res.Keys) { $r = $new.res[$k]; $w = @($r.checks | Where-Object { $_ -like 'WARN*' }).Count; $inf = @($r.checks | Where-Object { $_ -like 'INFO*' }).Count; W ('- {0}: {1} WARN, {2} INFO' -f $k, $w, $inf) }
W ''
if ($CompareTo) {
    $odir = Resolve-Export $CompareTo
    $old = Review-Export $odir
    W "## Diff vs $([System.IO.Path]::GetFileName($odir.TrimEnd('\','/')))  (- old, + new)"
    foreach ($k in $new.res.Keys) {
        if (-not $old.res.Contains($k)) { W "### NEW rule (not in old export): $k"; continue }
        $a = @($old.res[$k].text -split "`n" | Where-Object { $_ -notmatch '^(File|Ruleset):' })
        $b = @($new.res[$k].text -split "`n" | Where-Object { $_ -notmatch '^(File|Ruleset):' })
        $d = Diff-Lines $a $b
        $ch = @($d | Where-Object { $_ -match '^[+-] ' }).Count
        $ov = ($old.res[$k].text -split "`n" | Where-Object { $_ -match '^Ruleset:' } | Select-Object -First 1)
        $nv = ($new.res[$k].text -split "`n" | Where-Object { $_ -match '^Ruleset:' } | Select-Object -First 1)
        W "### $k  ($ch changed lines)"
        if ($ov -ne $nv) { W "  old $ov"; W "  new $nv" }
        if ($ch) { W '```diff'; foreach ($x in $d) { W $x }; W '```' }
    }
    foreach ($k in $old.res.Keys) { if (-not $new.res.Contains($k)) { W "### REMOVED (only in old export): $k" } }
    W ''
}
W '## Rules'
foreach ($k in $new.res.Keys) { W ''; W $new.res[$k].text }
$text = Limit-Text $out.ToString() $MaxKB 'Use -Rule <name> to review one rule, or -NoDetail for tables only.'
$revDir = Ensure-Dir (Join-Kit 'work\_shared\analysis\reviews')
$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
$name = 'review_' + $ename; if ($Rule) { $name += '_' + $Rule }; if ($CompareTo) { $name += '_diff' }
$rp = Join-Path $revDir ($name + '_' + $stamp + '.md')
Write-TextFile $rp $text
Write-TextFile (Join-Kit 'work\_shared\analysis\latest-review.md') $text
# Machine-readable gate evidence for Pipeline.ps1 Check -Stage build (full exports only).
$facts = $null
if (-not $Rule) {
    $nfc = 0; if ($new.summary.Count) { $nfc = @($new.summary | Where-Object { $_ -match 'NOT FOUND' }).Count }
    $fl = New-Object System.Collections.Generic.List[object]; $pe = 0
    foreach ($k in $new.res.Keys) { $r = $new.res[$k]; if ($r.Contains('fact')) { $fl.Add([pscustomobject]$r.fact) } else { $pe++ } }
    $facts = Join-Path $revDir ($name + '_' + $stamp + '.facts.json')
    Write-TextFile $facts (([pscustomobject]([ordered]@{ export = $ename; created = (Get-NowStamp); notFound = $nfc; parseErrors = $pe; rules = $fl.ToArray() })) | ConvertTo-Json -Depth 4)
}
if ($Story) {
    $sd = Ensure-Dir (Join-Path (Assert-ItemDir $Story) 'reviews')
    Copy-Item -LiteralPath $rp -Destination $sd -Force
    if ($facts) { Copy-Item -LiteralPath $facts -Destination $sd -Force }
}
if (-not $Quiet) { Write-Output $text }
Write-Host ("[Review-RuleExport] {0} rules, report {1} ({2:N0} chars){3}" -f $new.res.Count, $rp, $text.Length, $(if ($Story) { "; copied to story $Story" } else { '' }))
