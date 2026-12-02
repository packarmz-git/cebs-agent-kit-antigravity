<#
.SYNOPSIS
  Maintain dashboard\SCOPE.md (current story, AC, scope, rules, questions, test cases, links, notes)
  and render the static dashboard\index.html (no server, no CDN - open the file in a browser).
.EXAMPLE
  ... Update-Dashboard.ps1 -Action SetItem -Id B-1234567 -Type Story -Title "Revamped auto-assign"   (SetStory = same)
  ... Update-Dashboard.ps1 -Action AddAC -Text "Cases with a preset secondary agent are assigned to that agent"
  ... Update-Dashboard.ps1 -Action SetAC -Number 1 -State done -Note "TC-001 passed in tracer run"
  ... Update-Dashboard.ps1 -Action AddRule -Text "FedEx-FW-EBSFW-Work|ToSecondaryWorkBasket|Rule-Obj-Activity -- step 9 toggle"
  ... Update-Dashboard.ps1 -Action AddQuestion -Text "Should blocked teams be skipped?"
  ... Update-Dashboard.ps1 -Action ResolveQuestion -Number 1 -Note "Yes - confirmed by PO"
  ... Update-Dashboard.ps1 -Action AddTestCases -File work\B-1234567\test-cases\TestCases.csv
  ... Update-Dashboard.ps1 -Action AddScope -Text "Only EBSFW work types"   (-Out for out-of-scope)
  ... Update-Dashboard.ps1 -Action AddLink -Text "Story" -Url "https://..."
  ... Update-Dashboard.ps1 -Action AddNote -Text "Tracer shows TeamStatus=FAILED for 142 events"
  ... Update-Dashboard.ps1 -Action SetStatus -State in-progress
  ... Update-Dashboard.ps1 -Action Render | Show
  (... = powershell -NoProfile -ExecutionPolicy Bypass -File tools\)
#>
param(
    [ValidateSet('Render', 'Show', 'SetItem', 'SetStory', 'SetStatus', 'AddAC', 'SetAC', 'AddScope', 'AddRule', 'AddQuestion', 'ResolveQuestion', 'AddTestCases', 'SetTestStatus', 'AddLink', 'AddNote')]
    [string]$Action = 'Render',
    [string]$Story,
    [Alias('Item')][string]$Id,
    [ValidateSet('', 'Story', 'Defect', 'Feature')][string]$Type = '',
    [string]$Title,
    [string]$Text,
    [int]$Number = 0,
    [string]$State,
    [string]$Note,
    [string]$File,
    [string]$Url,
    [string]$TestId,
    [string]$ScopeFile,
    [switch]$Out,
    [switch]$Open
)
. "$PSScriptRoot\_Common.ps1"
if ($Action -eq 'SetItem') { $Action = 'SetStory' }
if ($Id -and -not $Story) { $Story = $Id }
$scopePath = Get-ScopePath
$altScope = $false
if ($ScopeFile) { $scopePath = $ScopeFile; $altScope = $true }   # edit a non-current item's SCOPE.md (no dashboard render)
if (-not (Test-Path -LiteralPath $scopePath)) { Copy-Item -LiteralPath (Join-Kit 'templates\SCOPE.template.md') -Destination $scopePath }
$SECTIONS = @('Story', 'Acceptance Criteria', 'Scope', 'Rules touched', 'Open questions', 'Test cases', 'Links', 'Notes')

function Read-Scope([string]$path) {
    $doc = @{ head = New-Object System.Collections.Generic.List[string]; order = New-Object System.Collections.Generic.List[string]; sec = @{} }
    $cur = $null
    foreach ($line in ((Read-TextFile $path) -split "`r?`n")) {
        if ($line -match '^## (.+?)\s*$') { $cur = $Matches[1]; if (-not $doc.sec.ContainsKey($cur)) { $doc.order.Add($cur); $doc.sec[$cur] = New-Object System.Collections.Generic.List[string] }; continue }
        if ($null -eq $cur) { $doc.head.Add($line) } else { $doc.sec[$cur].Add($line) }
    }
    foreach ($s in $SECTIONS) { if (-not $doc.sec.ContainsKey($s)) { $doc.order.Add($s); $doc.sec[$s] = New-Object System.Collections.Generic.List[string] } }
    return $doc
}
function Write-Scope($doc, [string]$path) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($l in $doc.head) { [void]$sb.Append($l + "`n") }
    while ($sb.Length -gt 1 -and $sb.ToString().EndsWith("`n`n")) { $sb.Length-- }
    foreach ($s in $doc.order) {
        [void]$sb.Append("`n## $s`n")
        $items = @($doc.sec[$s] | Where-Object { $_.Trim() -ne '' })
        foreach ($l in $items) { [void]$sb.Append($l + "`n") }
    }
    Write-TextFile $path $sb.ToString()
}
function Items($doc, [string]$s) { return @($doc.sec[$s] | Where-Object { $_ -match '^\s*- ' }) }
function Get-Field($doc, [string]$name) { foreach ($l in $doc.sec['Story']) { if ($l -match "^- ${name}:[ \t]*(.*)$") { return $Matches[1].Trim() } }; return '' }
function Set-Field($doc, [string]$name, [string]$value) {
    $lst = $doc.sec['Story']
    for ($i = 0; $i -lt $lst.Count; $i++) { if ($lst[$i] -match "^- ${name}:") { $lst[$i] = "- ${name}: $value"; return } }
    $lst.Add("- ${name}: $value")
}
$AC_RX = '^- \[( |x|X)\] AC(\d+):\s*(.*?)\s*(?:\{([a-z-]+)\})?\s*(?:--\s*(.*))?$'
function Parse-AC([string]$l) {
    $m = [regex]::Match($l, $AC_RX); if (-not $m.Success) { return $null }
    $st = $m.Groups[4].Value; if (-not $st) { if ($m.Groups[1].Value -match '[xX]') { $st = 'done' } else { $st = 'not-started' } }
    return [pscustomobject]@{ n = [int]$m.Groups[2].Value; text = $m.Groups[3].Value; state = $st; note = $m.Groups[5].Value }
}
function Format-AC($a) { $b = ' '; if ($a.state -eq 'done') { $b = 'x' }; $l = "- [$b] AC$($a.n): $($a.text) {$($a.state)}"; if ($a.note) { $l += " -- $($a.note)" }; return $l }
function Next-Num($doc, [string]$s, [string]$rx) { $mx = 0; foreach ($l in (Items $doc $s)) { $m = [regex]::Match($l, $rx); if ($m.Success -and [int]$m.Groups[1].Value -gt $mx) { $mx = [int]$m.Groups[1].Value } }; return $mx + 1 }
function Need([string]$v, [string]$what) { if (-not $v) { throw "-$what is required for -Action $Action" } }
function Assert-Clean([string]$t) { $w = Test-Sensitive $t; if ($w.Count) { throw ("Refused: text " + ($w -join '; ') + '. Do not put credentials, personal, HIPAA, SOX or PCI data in the dashboard.') } }

function Sync-AC($doc) {
    # Mirror the current item's AC + scope into work\<ID>\ac\ac.md, work\<ID>\SCOPE.md and the README status block.
    $iid = Get-Field $doc 'ID'
    if (-not $iid -or $iid -like '(*') { return }
    $sd = Find-ItemDir $iid
    if (-not $sd) { return }   # never creates a work item folder (only New-WorkItem does)
    $acs2 = @(Items $doc 'Acceptance Criteria')
    $lines = @("# Acceptance criteria - $iid $(Get-Field $doc 'Title')", '<!-- Synced from dashboard\SCOPE.md by Update-Dashboard.ps1. Edit SCOPE.md (or Update-Dashboard -Action AddAC/SetAC), not this file. -->', '')
    $lines += $acs2
    # 1.1.6: images and files pulled from the V1 description / AC (ac\files\) - part of the AC, view them
    $fdir = Join-Path (Join-Path $sd 'ac') 'files'
    if (Test-Path -LiteralPath $fdir) {
        $fl = @(Get-ChildItem -LiteralPath $fdir -File | Where-Object { $_.Name -notmatch '^(index\.md|files\.json)$' } | Sort-Object Name)
        if ($fl.Count) {
            $lines += @('', "## Images and files from V1 ($($fl.Count))", 'Part of the acceptance criteria - open / view each one. Formatted V1 text with the images in place: [v1-ac.md](v1-ac.md). List: [files/index.md](files/index.md).')
            foreach ($f in $fl) { $u = 'files/' + ($f.Name -replace ' ', '%20'); if ($f.Extension -match '^(?i)\.(png|jpe?g|gif|bmp|svg|webp)$') { $lines += "- ![$($f.Name)]($u)" } else { $lines += "- [$($f.Name)]($u)" } }
        }
    }
    Write-TextFile (Join-Path (Ensure-Dir (Join-Path $sd 'ac')) 'ac.md') (($lines -join "`n") + "`n")
    $dst = Join-Path $sd 'SCOPE.md'
    if ([System.IO.Path]::GetFullPath($dst) -ne [System.IO.Path]::GetFullPath($scopePath)) { Copy-Item -LiteralPath $scopePath -Destination $dst -Force }
    $rp = Join-Path $sd 'README.md'
    if (Test-Path -LiteralPath $rp) {
        $parsed = @($acs2 | ForEach-Object { Parse-AC $_ } | Where-Object { $_ })
        $dn = @($parsed | Where-Object { $_.state -eq 'done' }).Count
        $tcs = @(Items $doc 'Test cases'); $tp = @($tcs | Where-Object { $_ -match '\{Pass\}' }).Count; $tf = @($tcs | Where-Object { $_ -match '\{Fail\}' }).Count
        $oq = @(Items $doc 'Open questions' | Where-Object { $_ -match '^- \[ \]' }).Count
        $blk = @('<!-- STATUS:BEGIN (maintained by Update-Dashboard.ps1 - do not edit inside) -->',
            "- Status: $(Get-Field $doc 'Status')",
            "- AC: $dn / $($parsed.Count) done",
            "- Test cases: $($tcs.Count) (Pass $tp, Fail $tf)",
            "- Rules touched: $(@(Items $doc 'Rules touched').Count)",
            "- Open questions: $oq",
            "- Updated: $(Get-NowStamp)",
            '<!-- STATUS:END -->') -join "`n"
        $rt = Read-TextFile $rp
        if ($rt -match '<!-- STATUS:BEGIN') { $rt = [regex]::Replace($rt, '(?s)<!-- STATUS:BEGIN.*?<!-- STATUS:END -->', { param($m) $blk }) }
        else { $rt = $rt.TrimEnd() + "`n`n## Status`n" + $blk + "`n" }
        Write-TextFile $rp $rt
    }
}

$doc = Read-Scope $scopePath
$stamp = Get-NowStamp
foreach ($t in @($Text, $Note, $Title)) { if ($t) { Assert-Clean $t } }
switch ($Action) {
    'SetStory' {
        Need $Story 'Story'; Test-StoryId $Story | Out-Null
        $old = Get-Field $doc 'ID'
        if ($old -and $old -notlike '(*' -and $old -ne $Story) { Sync-AC $doc }
        $saved = Join-Path (Get-StoryDir $Story) 'SCOPE.md'
        if ($old -ne $Story -and -not $altScope) {
            if ((Test-Path -LiteralPath $saved) -and ([System.IO.Path]::GetFullPath($saved) -ne [System.IO.Path]::GetFullPath($scopePath))) { Copy-Item -LiteralPath $saved -Destination $scopePath -Force }
            else { Copy-Item -LiteralPath (Join-Kit 'templates\SCOPE.template.md') -Destination $scopePath -Force }
            $doc = Read-Scope $scopePath
        }
        Set-Field $doc 'ID' $Story
        if ($Title) { Set-Field $doc 'Title' $Title }
        if ($Type) { Set-Field $doc 'Type' $Type } elseif ((Get-Field $doc 'Type') -eq '') { Set-Field $doc 'Type' (Get-ItemType $Story) }
        if ((Get-Field $doc 'Status') -eq '') { Set-Field $doc 'Status' 'not-started' }
        if ($Note) { Set-Field $doc 'Sprint' $Note }
    }
    'SetStatus' { Need $State 'State'; Set-Field $doc 'Status' $State }
    'AddAC' {
        # One AC per line; accepts pasted lists ("AC1: ...", "1. ...", "- ...", "* ..."). Blank lines are skipped.
        Need $Text 'Text'
        $added = 0
        foreach ($raw in ($Text -split "`r?`n")) {
            $t = $raw.Trim() -replace '^[-*]\s*', '' -replace '^\[[ xX]\]\s*', '' -replace '^(?i)AC\s*\d+\s*[:.)-]\s*', '' -replace '^\d+\s*[.)]\s*', ''
            $t = ($t -replace '\s+', ' ').Trim()
            if (-not $t) { continue }
            $dupe = $false; foreach ($ex in (Items $doc 'Acceptance Criteria')) { $pa = Parse-AC $ex; if ($pa -and $pa.text -eq $t) { $dupe = $true } }
            if ($dupe) { continue }
            $n = Next-Num $doc 'Acceptance Criteria' '^- \[.\] AC(\d+):'
            $doc.sec['Acceptance Criteria'].Add((Format-AC ([pscustomobject]@{ n = $n; text = $t; state = 'not-started'; note = '' })))
            $added++
        }
        Write-Host "Added $added AC"
    }
    'SetAC' {
        if ($Number -le 0) { throw '-Number is required (AC number).' }
        if ($State -and $State -notin @('done', 'in-progress', 'blocked', 'not-started')) { throw '-State must be done, in-progress, blocked or not-started.' }
        $lst = $doc.sec['Acceptance Criteria']; $hit = $false
        for ($i = 0; $i -lt $lst.Count; $i++) {
            $a = Parse-AC $lst[$i]
            if ($a -and $a.n -eq $Number) {
                if ($State) { $a.state = $State }
                if ($Note) { if ($a.note) { $a.note = "$($a.note); $Note" } else { $a.note = $Note } }
                $lst[$i] = Format-AC $a; $hit = $true
            }
        }
        if (-not $hit) { throw "AC$Number not found in SCOPE.md" }
    }
    'AddScope' { Need $Text 'Text'; $p = 'IN: '; if ($Out) { $p = 'OUT: ' }; $doc.sec['Scope'].Add("- $p$Text") }
    'AddRule' {
        Need $Text 'Text'
        $key = ($Text -split ' -- ')[0].Trim()
        $lst = $doc.sec['Rules touched']; $dup = $false
        for ($i = 0; $i -lt $lst.Count; $i++) { if ($lst[$i] -like "- $key*") { $lst[$i] = "- $Text"; $dup = $true } }
        if (-not $dup) { $lst.Add("- $Text") }
    }
    'AddQuestion' { Need $Text 'Text'; $n = Next-Num $doc 'Open questions' '^- \[.\] Q(\d+):'; $doc.sec['Open questions'].Add("- [ ] Q${n}: $Text"); Write-Host "Added Q$n" }
    'ResolveQuestion' {
        if ($Number -le 0) { throw '-Number is required (question number).' }
        $lst = $doc.sec['Open questions']; $hit = $false
        for ($i = 0; $i -lt $lst.Count; $i++) { if ($lst[$i] -match "^- \[.\] Q${Number}:\s*(.*)$") { $q = ($Matches[1] -split ' -- ')[0]; $l = "- [x] Q${Number}: $q"; if ($Note) { $l += " -- $Note" }; $lst[$i] = $l; $hit = $true } }
        if (-not $hit) { throw "Q$Number not found" }
    }
    'AddTestCases' {
        Need $File 'File'
        $rows = @(Import-Csv -LiteralPath $File)
        $lst = $doc.sec['Test cases']
        foreach ($r in $rows) {
            if (-not $r.TestID) { continue }
            Assert-Clean (($r.PSObject.Properties | ForEach-Object { [string]$_.Value }) -join ' ')
            $st = $r.Status; if (-not $st) { $st = 'Not Run' }
            $l = "- $($r.TestID) ($($r.AC)): $($r.Title) {$st}"
            $found = $false
            for ($i = 0; $i -lt $lst.Count; $i++) { if ($lst[$i] -like "- $($r.TestID) (*") { $lst[$i] = $l; $found = $true } }
            if (-not $found) { $lst.Add($l) }
        }
        $iid = Get-Field $doc 'ID'
        if ($iid -and $iid -notlike '(*') {
            $td = Ensure-Dir (Join-Path (Assert-ItemDir $iid) 'test-cases')
            $full = (Resolve-Path -LiteralPath $File).ProviderPath
            if (-not $full.StartsWith((Resolve-Path $td).ProviderPath)) { Copy-Item -LiteralPath $full -Destination $td -Force }
        }
        Write-Host "Test cases in SCOPE.md: $(@(Items $doc 'Test cases').Count)"
    }
    'SetTestStatus' {
        Need $TestId 'TestId'; Need $State 'State'
        $lst = $doc.sec['Test cases']; $hit = $false
        for ($i = 0; $i -lt $lst.Count; $i++) { if ($lst[$i] -like "- $TestId (*") { $lst[$i] = ($lst[$i] -replace '\{[^}]*\}\s*$', '').TrimEnd() + " {$State}"; if ($Note) { $lst[$i] += " -- $Note" }; $hit = $true } }
        if (-not $hit) { throw "$TestId not found in Test cases" }
    }
    'AddLink' { Need $Text 'Text'; Need $Url 'Url'; $doc.sec['Links'].Add("- [$Text]($Url)") }
    'AddNote' { Need $Text 'Text'; $doc.sec['Notes'].Add("- ${stamp}: $Text") }
    default { }
}
if ($Action -ne 'Render' -and $Action -ne 'Show') { Write-Scope $doc $scopePath; $doc = Read-Scope $scopePath }
Sync-AC $doc
if ($altScope) { Write-Host "[Update-Dashboard] $Action on $scopePath (not the current item; dashboard not re-rendered)"; exit 0 }

# ------------------------------------------------------------------ render HTML
function HE([string]$s) { return ConvertTo-Html $s }
function Rel([string]$full) {
    $root = $script:KitRoot.TrimEnd('\', '/')
    if ($full.StartsWith($root)) { return '../' + ($full.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/') }
    return 'file:///' + ($full -replace '\\', '/')
}
function Md-Inline([string]$s) {
    $e = HE $s
    $e = [regex]::Replace($e, '\[([^\]]+)\]\(([^)\s]+)\)', { param($m) '<a href="' + $m.Groups[2].Value + '">' + $m.Groups[1].Value + '</a>' })
    $e = [regex]::Replace($e, '`([^`]+)`', '<code>$1</code>')
    return $e
}
$acs = @(Items $doc 'Acceptance Criteria' | ForEach-Object { Parse-AC $_ } | Where-Object { $_ })
$done = @($acs | Where-Object { $_.state -eq 'done' }).Count
$pct = 0; if ($acs.Count) { $pct = [int][Math]::Round(100.0 * $done / $acs.Count) }
$sid = Get-Field $doc 'ID'; $stitle = Get-Field $doc 'Title'; $sstatus = Get-Field $doc 'Status'; $ssprint = Get-Field $doc 'Sprint'

$sb = New-Object System.Text.StringBuilder
function A([string]$s) { [void]$sb.Append($s + "`n") }
A '<!DOCTYPE html><html><head><meta charset="utf-8"><meta http-equiv="refresh" content="60">'
A "<title>CEBS Agent Kit dashboard - $(HE $sid)</title><style>"
A 'body{font-family:Segoe UI,Arial,sans-serif;margin:0;background:#f4f4f7;color:#222}header{background:#4d148c;color:#fff;padding:14px 22px}header h1{margin:0;font-size:20px}header .sub{opacity:.85;font-size:13px}'
A 'main{display:grid;grid-template-columns:repeat(auto-fit,minmax(420px,1fr));gap:14px;padding:16px}section{background:#fff;border-radius:6px;padding:12px 16px;box-shadow:0 1px 2px rgba(0,0,0,.12)}h2{font-size:15px;margin:0 0 8px;color:#4d148c}'
A 'ul{margin:0;padding-left:18px}li{margin:3px 0;font-size:13px}.bar{background:#e5e5ea;border-radius:4px;height:16px;overflow:hidden}.bar div{background:#ff6200;height:16px}.st{display:inline-block;font-size:11px;padding:1px 6px;border-radius:8px;background:#ddd;margin-left:4px}'
A '.done{background:#c8ecd0}.claimed{background:#d7e6fb}.todo{background:#e3e3e8}.in-progress{background:#fde7b0}.blocked{background:#f7c4c4}.not-started{background:#e3e3e8}.Pass{background:#c8ecd0}.Fail{background:#f7c4c4}.Blocked{background:#f7c4c4}table{border-collapse:collapse;width:100%;font-size:12px}td,th{border-bottom:1px solid #eee;padding:3px 5px;text-align:left;vertical-align:top}'
A 'pre{white-space:pre-wrap;font-size:12px;margin:2px 0 8px}.muted{color:#777;font-size:12px}code{background:#f0f0f3;padding:0 3px}.ai{font-size:11px;color:#555;padding:4px 22px;background:#fff3e8}.cards{display:flex;flex-wrap:wrap;gap:8px}.card{display:flex;gap:8px;align-items:center;border:1px solid #ddd;border-radius:10px;padding:8px 10px;min-width:230px;background:#fff}.card.busy{border-color:#4c8bf5}.card.blocked{border-color:#d33;background:#fff4f4}.card .av{font-size:28px;line-height:1}.card .now{font-size:12px;color:#333;max-width:260px}.ph{display:inline-block;width:18px;text-align:center;border-radius:3px}.ph.run{background:#fde7b0}.ph.blk{background:#f7c4c4;color:#900;font-weight:bold}.ph.todo{color:#999;background:none}.phc,.phh{text-align:center;font-size:11px}tr.grp1 td{background:#ece6f5}tr.grp2 td{background:#f6f3fa}tr.grp3 td{background:#fff8f0;font-size:12px}</style></head><body>'
$stype = Get-Field $doc 'Type'
A "<header><h1>$(HE $stype) $(HE $sid) &mdash; $(HE $stitle)</h1><div class=`"sub`">Status: $(HE $sstatus) &nbsp; Sprint: $(HE $ssprint) &nbsp; Rendered $(HE $stamp) &nbsp; Source: dashboard/SCOPE.md</div></header>"
A "<div class=`"ai`">$(HE $script:AiLabel) Contains no credentials or personal data by design - keep it that way.</div><main>"
A "<section><h2>Acceptance criteria &mdash; $done / $($acs.Count) done ($pct%)</h2><div class=`"bar`"><div style=`"width:$pct%`"></div></div><ul>"
foreach ($a in $acs) { $n = ''; if ($a.note) { $n = " <span class=`"muted`">-- $(Md-Inline $a.note)</span>" }; A "<li><b>AC$($a.n)</b> $(Md-Inline $a.text) <span class=`"st $($a.state)`">$($a.state)</span>$n</li>" }
if (-not $acs.Count) { A '<li class="muted">No AC yet. Update-Dashboard.ps1 -Action AddAC -Text "..."</li>' }
A '</ul></section>'
function List-Section([string]$caption, [string]$sec, [string]$empty) {
    $it = @(Items $doc $sec)
    A "<section><h2>$caption ($($it.Count))</h2><ul>"
    foreach ($l in $it) {
        $t = $l -replace '^\s*- ', ''
        $cls = ''
        if ($t -match '^\[x\]') { $cls = ' style="color:#777;text-decoration:line-through"' }
        $t = $t -replace '^\[( |x|X)\]\s*', ''
        $badge = ''
        if ($t -match '\{([^}]+)\}\s*(--.*)?$') { $b = $Matches[1]; $badge = " <span class=`"st $($b -replace '\s', '')`">$(HE $b)</span>"; $t = $t -replace '\s*\{[^}]+\}', '' }
        A "<li$cls>$(Md-Inline $t)$badge</li>"
    }
    if (-not $it.Count) { A "<li class=`"muted`">$empty</li>" }
    A '</ul></section>'
}
List-Section 'Scope' 'Scope' 'Not defined yet.'
List-Section 'Rules touched' 'Rules touched' 'None yet.'
List-Section 'Open questions' 'Open questions' 'None.'
List-Section 'Test cases' 'Test cases' 'None yet - use the generate-test-cases prompt and AddTestCases.'
List-Section 'Links' 'Links' 'None.'
List-Section 'Notes' 'Notes' 'None.'

# latest analysis outputs
$an = Join-Kit 'work\_shared\analysis'
$files = @()
$roots2 = @(); if (Test-Path -LiteralPath $an) { $roots2 += $an }
if ($sid -and $sid -notlike '(*' -and (Test-Path -LiteralPath (Get-ItemDir $sid))) { $roots2 += (Get-ItemDir $sid) }
foreach ($r2 in $roots2) { $files += @(Get-ChildItem -LiteralPath $r2 -Recurse -File -ErrorAction SilentlyContinue | Where-Object { @('.md', '.txt', '.csv', '.json', '.png') -contains $_.Extension.ToLower() } | Where-Object { $_.Name -notlike 'latest-*' -and $_.FullName -notmatch 'tracer-unzipped' -and $_.FullName -notmatch '[\\/]exports[\\/][^\\/]+[\\/]' -and $_.Name -notin @('SCOPE.md', 'README.md') }) }
$files = @($files | Sort-Object LastWriteTime -Descending | Select-Object -First 14)
A '<section><h2>Latest outputs (analysis + current work item)</h2><table><tr><th>File</th><th>When</th><th>Size</th></tr>'
foreach ($f in $files) { A ('<tr><td><a href="{0}">{1}</a></td><td>{2}</td><td>{3:N0} KB</td></tr>' -f (Rel $f.FullName), (HE $f.Name), $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm'), [Math]::Ceiling($f.Length / 1024.0)) }
if (-not $files.Count) { A '<tr><td colspan="3" class="muted">None yet (Analyze-Tracer / Review-RuleExport write here).</td></tr>' }
A '</table></section>'

# sprint journal
$mr = Get-MemoryRoot
$jr = Read-TextFile (Join-Path (Join-Path $mr 'shared') 'sprint-journal.md')
$entries = @([regex]::Split($jr, '(?m)^(?=### )') | Where-Object { $_ -match '^### ' })
A "<section><h2>Sprint journal (latest $([Math]::Min(12, $entries.Count)) of $($entries.Count))</h2>"
$k = 0
for ($i = $entries.Count - 1; $i -ge 0 -and $k -lt 12; $i--) {
    $e = $entries[$i].Trim(); $hd = ($e -split "`n")[0] -replace '^### ', ''; $body = (($e -split "`n") | Select-Object -Skip 1) -join "`n"
    if ($body.Length -gt 400) { $body = $body.Substring(0, 400) + ' ...' }
    A "<div class=`"muted`">$(HE $hd)</div><pre>$(HE $body.Trim())</pre>"; $k++
}
if (-not $entries.Count) { A '<div class="muted">Empty. Agents append with tools\Memory.ps1 Add-Note -Scope shared.</div>' }
A '</section>'

# agent last activity (episodic: journal.md; semantic: memory.md; shared: sprint journal)
$AR = Get-AgentMemoryRoot
$sjEntries = $entries
# team cards: chosen name (or role) + optional emoji / initials avatar + current task (dev task board > running pipeline stage > last activity)
$ptx = ''; if ($sid -and $sid -notlike '(*') { $ptx = Read-TextFile (Join-Path (Get-ItemDir $sid) 'pipeline.md') }
$tkc = @(); if ($sid -and $sid -notlike '(*') { $tkc = Read-Tasks $sid }
A '<section><h2>Team</h2><div class="cards">'
foreach ($ak in $script:CebsAgents.Keys) {
    $cn = Get-AgentChosenName $ak; $role = Get-AgentRole $ak
    $av = Get-AgentEmojiHtml $ak; if (-not $av) { $av = HE ((@($(if ($cn) { $cn } else { $role }).Split(' ') | Where-Object { $_ } | ForEach-Object { $_.Substring(0, 1) }) -join '').ToUpperInvariant()) }
    $now = ''; $cls = 'idle'
    $mt = @($tkc | Where-Object { $_.owner -eq $ak -and ($_.status -eq 'claimed' -or $_.status -eq 'in-progress') })
    if ($mt.Count) { $now = "$($mt[0].id) $($mt[0].title) ($($mt[0].status))"; $cls = 'busy' }
    if (-not $now -and $sid -and $sid -notlike '(*') {
        $sx = Read-AgentStatus $sid $ak
        if ($null -ne $sx -and $sx.PSObject.Properties['state'] -and @('running', 'blocked', 'waiting') -contains [string]$sx.state) {
            $now = "$sid $($sx.step) ($($sx.state), $(Get-AgentStatusAgeMin $sx) min ago)"; $cls = $(if ([string]$sx.state -eq 'blocked') { 'blocked' } else { 'busy' })
        }
    }
    if (-not $now -and $ptx) {
        foreach ($m in [regex]::Matches($ptx, '(?m)^\| \d+ \| ([a-z]+) \| ([^|]*)\| (running|blocked) \|')) {
            if ($m.Groups[2].Value -match $ak) { $now = "$sid stage: $($m.Groups[1].Value) ($($m.Groups[3].Value))"; $cls = $(if ($m.Groups[3].Value -eq 'blocked') { 'blocked' } else { 'busy' }); break }
        }
    }
    if (-not $now) {
        $jt3 = Read-TextFile (Join-Path (Join-Path $AR $ak) 'journal.md')
        $hm = @([regex]::Matches($jt3, '(?m)^### ([^\r\n]+)'))
        if ($hm.Count) { $now = 'last: ' + $hm[$hm.Count - 1].Groups[1].Value.Trim() } else { $now = 'waiting for work' }
    }
    A ('<div class="card {0}"><div class="av">{1}</div><div><b>{2}</b> <span class="muted">{3}</span><div class="now">{4}</div></div></div>' -f $cls, $av, (HE $(if ($cn) { $cn } else { $role })), (HE $(if ($cn) { $role } else { 'unnamed' })), (HE $now))
}
A '</div></section>'
A '<section><h2>Agents - last activity</h2><table><tr><th>Agent</th><th>Last activity</th><th>Kind</th><th>Story</th><th>What</th><th>Journal</th><th>memory.md</th></tr>'
foreach ($ak in $script:CebsAgents.Keys) {
    $jt = Read-TextFile (Join-Path (Join-Path $AR $ak) 'journal.md')
    $je = @([regex]::Split($jt, '(?m)^(?=### )') | Where-Object { $_ -match '^### ' })
    $cands = @()
    if ($je.Count) { $cands += $je[$je.Count - 1] }
    $mine = @($sjEntries | Where-Object { ($_ -split "`n")[0] -match ('^### [^|]+\|\s*' + $ak + '\s*\|') })
    if ($mine.Count) { $cands += $mine[$mine.Count - 1] }
    $best = $null; $bestStamp = ''
    foreach ($c in $cands) { $h0 = ($c -split "`n")[0]; $st0 = ($h0 -replace '^### ', '').Split('|')[0].Trim(); if ($st0 -gt $bestStamp) { $bestStamp = $st0; $best = $c } }
    $mmLines = @((Read-TextFile (Join-Path (Join-Path $AR $ak) 'memory.md')) -split "`n" | Where-Object { $_ -match '^- ' }).Count
    if ($best) {
        $hp = @((($best -split "`n")[0] -replace '^### ', '').Split('|') | ForEach-Object { $_.Trim() })
        $what = ((($best -split "`n") | Select-Object -Skip 1) -join ' ').Trim(); if ($what.Length -gt 160) { $what = $what.Substring(0, 157) + '...' }
        $kd = ''; $sto = ''; if ($hp.Count -gt 2) { $kd = $hp[2] }; if ($hp.Count -gt 3) { $sto = $hp[3] }
        A ('<tr><td><b>{0}</b></td><td>{1}</td><td>{2}</td><td>{3}</td><td>{4}</td><td>{5}</td><td>{6}</td></tr>' -f (HE (Get-AgentLabel $ak)), (HE $hp[0]), (HE $kd), (HE $sto), (HE $what), $je.Count, $mmLines)
    } else {
        A ('<tr><td><b>{0}</b></td><td class="muted" colspan="4">no activity yet</td><td>0</td><td>{1}</td></tr>' -f (HE (Get-AgentLabel $ak)), $mmLines)
    }
}
A '</table></section>'

# dev task board + rule locks (current item)
if ($sid -and $sid -notlike '(*') {
    $tk = Read-Tasks $sid
    A "<section><h2>Dev task board &mdash; $(HE $sid) ($($tk.Count) tasks, $(@($tk | Where-Object { $_.status -eq 'done' }).Count) done)</h2><table><tr><th>Dev</th><th>Current task</th><th>Open tasks</th><th>Open estimate</th><th>Done</th></tr>"
    foreach ($dv in $script:DevAgents) {
        $op = @($tk | Where-Object { $_.owner -eq $dv -and $_.status -ne 'done' }); $sum = 0.0; foreach ($x in $op) { $sum += $x.est }
        $cu = @($op | Where-Object { $_.status -eq 'claimed' -or $_.status -eq 'in-progress' } | ForEach-Object { "$($_.id) $($_.title) ($($_.status))" }) -join '; '
        if (-not $cu) { $cu = '<span class="st blocked">idle - Claim-Task</span>' } else { $cu = HE $cu }
        A ('<tr><td><b>{0}</b></td><td>{1}</td><td>{2}</td><td>{3}h</td><td>{4}</td></tr>' -f (HE (Get-AgentLabel $dv)), $cu, $op.Count, $sum, @($tk | Where-Object { $_.owner -eq $dv -and $_.status -eq 'done' }).Count)
    }
    A '</table><table style="margin-top:8px"><tr><th>Task</th><th>Status</th><th>Owner</th><th>Est</th><th>Depends</th><th>Rules</th></tr>'
    foreach ($t in $tk) { A ('<tr><td>{0} {1}</td><td><span class="st {2}">{2}</span></td><td>{3}</td><td>{4}h</td><td>{5}</td><td><code>{6}</code></td></tr>' -f $t.id, (HE $t.title), (HE $t.status), (HE $t.owner), $t.est, (HE (@($t.depends) -join ',')), (HE (@($t.rules) -join '; '))) }
    if (-not $tk.Count) { A '<tr><td colspan="6" class="muted">No dev tasks yet. Pega Dev Lead: tools\Memory.ps1 Add-Task ... then Assign-Tasks.</td></tr>' }
    A '</table>'
    $lk = Read-Locks
    A "<div class=`"muted`" style=`"margin-top:6px`">Rule locks ($($lk.Count)): $((@($lk | ForEach-Object { HE ("$($_.rule) = $($_.agent) [$($_.task)]") })) -join ' &nbsp;|&nbsp; ')</div></section>"
}

# work items: Team > PI groups; features are group headers with a rollup; one row of phase checkmarks per story/defect
if ($sid -and (Test-PhaseItem $sid) -and (Find-ItemDir $sid)) {
    $dcs = Read-ItemDecisions $sid
    A ('<section><h2>PPM checklist &mdash; {0}</h2><ul>' -f (HE $sid))
    foreach ($k in $script:DecisionKeys.Keys) { $v = $dcs[$k].value; $cls = 'done'; if (-not $v) { $v = $(if ($script:DecisionRequired -contains $k) { 'MISSING - required before development' } else { 'not set' }); $cls = $(if ($script:DecisionRequired -contains $k) { 'blocked' } else { 'todo' }) }; A ('<li><span class="st {0}">{1}</span> {2}</li>' -f $cls, (HE $script:DecisionKeys[$k]), (HE $v)) }
    foreach ($pr in @(Get-PpmStatus $sid)) { $cls = 'blocked'; $tx = "missing - needed for $($pr.need)"; if ($pr.ok) { $cls = 'done'; $tx = "$($pr.files) file(s)" } elseif ($pr.need -like 'n/a*') { $cls = 'todo'; $tx = $pr.need }; A ('<li><span class="st {0}">{1}</span> <code>{2}</code> {3}</li>' -f $cls, (HE $pr.label), (HE ($pr.key -replace '\\', '/')), (HE $tx)) }
    A '</ul><div class="muted">Merged needs PPM/CodeReview (human review, uploaded by a person) + PPM/TestCases; Deployed (L6) needs PPM/L6-Attestation; flagged manual steps need a doc in ManualSteps.</div></section>'
}
$items = @(Get-AllItemDirs)
# releases: one table per release (work\<Team>\Releases\<yyyy-MM-dd>_<name>\), the user pastes it into the release email
$relList = @()
if (Test-Path -LiteralPath (Get-WorkRoot)) { foreach ($tdir in @(Get-ChildItem -LiteralPath (Get-WorkRoot) -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '_*' -and $_.Name -notlike '.*' })) { foreach ($rd in @(Get-ReleaseDirs $tdir.Name)) { try { $ro = Read-ReleaseFile $rd.FullName; $relList += [pscustomobject]@{ team = $tdir.Name; dir = $rd.FullName; name = $rd.Name; title = [string]$ro.release.title; n = $ro.rows.Count } } catch { } } } }
if ($relList.Count) {
    A '<section><h2>Releases</h2><table><tr><th>Release</th><th>Team</th><th>Items</th><th>Files</th></tr>'
    foreach ($rl in @($relList | Sort-Object name -Descending)) { A ('<tr><td><a href="{0}">{1}</a></td><td>{2}</td><td>{3}</td><td><a href="{4}">csv</a> &middot; <a href="{5}">json</a></td></tr>' -f (Rel (Join-Path $rl.dir 'release-table.html')), (HE $rl.title), (HE $rl.team), $rl.n, (Rel (Join-Path $rl.dir 'release-table.csv')), (Rel (Join-Path $rl.dir 'release.json'))) }
    A '<tr><td colspan="4" class="muted">Open the table, copy it and paste it into the release email (the kit never sends it). Rows update with tools\Pipeline.ps1 ReleaseRow -Id &lt;ID&gt;.</td></tr></table></section>'
}
$PHM = @{ 'done' = '<span class="ph done" title="done">&#10003;</span>'; 'in-progress' = '<span class="ph run" title="in progress">&#8230;</span>'; 'blocked' = '<span class="ph blk" title="blocked">!</span>'; 'not-started' = '<span class="ph todo" title="not started">&middot;</span>' }
$rowsOut = New-Object System.Collections.Generic.List[object]
$featTitle = @{}
foreach ($s in $items) {
    $ty = Get-ItemType $s.id
    $sp = Join-Path $s.dir 'SCOPE.md'
    $t = ''; $stt = ''; $acd = 0; $act = 0; $tc = 0
    if (Test-Path -LiteralPath $sp) {
        $d2 = Read-Scope $sp; $t = Get-Field $d2 'Title'; $stt = Get-Field $d2 'Status'
        $a2 = @(Items $d2 'Acceptance Criteria' | ForEach-Object { Parse-AC $_ } | Where-Object { $_ }); $act = $a2.Count; $acd = @($a2 | Where-Object { $_.state -eq 'done' }).Count
        $tc = @(Items $d2 'Test cases').Count
    }
    $par = ''
    $vj = Join-Path (Join-Path $s.dir 'ac') 'v1-item.json'
    if (Test-Path -LiteralPath $vj) { try { $vo = [System.IO.File]::ReadAllText($vj) | ConvertFrom-Json; if ($vo.PSObject.Properties['parent'] -and $vo.parent) { $par = [string]$vo.parent }; if (-not $t -and $vo.PSObject.Properties['title']) { $t = [string]$vo.title } } catch { } }
    if ($ty -eq 'Feature') { $featTitle[$s.id] = $t }
    $grpTeam = $s.team; $grpPi = $s.pi; if ($s.legacy) { $grpTeam = '(old flat layout)'; $grpPi = '-' }
    $rowsOut.Add([pscustomobject]@{ id = $s.id; type = $ty; title = $t; status = $stt; ac = "$acd/$act"; tc = $tc; team = $grpTeam; pi = $grpPi; parent = $par; dir = $s.dir })
}
$ph8 = $script:PhaseMain
A '<section><h2>Work items by Team &gt; PI (phase checkmarks per story/defect)</h2><table><tr><th>ID</th><th>Type</th><th>Title</th>'
foreach ($k in $ph8) { A ('<th class="phh">{0}</th>' -f (HE $script:PhaseShort[$k])) }
A '<th>Ruleset</th><th>Target</th><th title="PPM evidence: CR = human code review, TC = test case file, L6 = L6 attestation, MS = manual steps">PPM</th><th>AC</th><th>Tests</th></tr>'
$ncol = 8 + $ph8.Count
foreach ($tg in @($rowsOut | Group-Object team | Sort-Object Name)) {
    A ('<tr class="grp1"><td colspan="{0}"><b>Team: {1}</b></td></tr>' -f $ncol, (HE $tg.Name))
    foreach ($pg in @($tg.Group | Group-Object pi | Sort-Object Name)) {
        $work = @($pg.Group | Where-Object { $_.type -ne 'Feature' })
        A ('<tr class="grp2"><td colspan="{0}">PI: <b>{1}</b> <span class="muted">({2} stor{3}/defect{4})</span></td></tr>' -f $ncol, (HE $pg.Name), $work.Count, $(if ($work.Count -eq 1) { 'y' } else { 'ies' }), $(if ($work.Count -eq 1) { '' } else { 's' }))
        $feats = @(@($pg.Group | Where-Object { $_.type -eq 'Feature' } | ForEach-Object { $_.id }) + @($work | Where-Object { $_.parent -match '^E-' } | ForEach-Object { $_.parent }) | Sort-Object -Unique)
        $groups = @(); foreach ($f in $feats) { $groups += ,@($f, @($work | Where-Object { $_.parent -eq $f })) }
        $groups += ,@('', @($work | Where-Object { $feats -notcontains $_.parent }))
        foreach ($g in $groups) {
            $fid = $g[0]; $kids = @($g[1])
            if (-not $fid -and $kids.Count -eq 0) { continue }
            if ($fid) {
                $dn = 0; foreach ($kd in $kids) { if ((Read-ItemPhases $kd.id)['testcomplete'].status -eq 'done') { $dn++ } }
                $ft = ''; if ($featTitle.ContainsKey($fid)) { $ft = $featTitle[$fid] }
                $fd = Find-ItemDir $fid; $fl = HE $fid; if ($fd) { $fl = '<a href="' + (Rel (Join-Path $fd 'README.md')) + '">' + (HE $fid) + '</a>' }
                A ('<tr class="grp3"><td colspan="{0}">Feature {1} {2} <span class="muted">- {3} item(s) here, {4} testing complete</span></td></tr>' -f $ncol, $fl, (HE $ft), $kids.Count, $dn)
            } elseif ($feats.Count) { A ('<tr class="grp3"><td colspan="{0}" class="muted">No feature</td></tr>' -f $ncol) }
            foreach ($r in @($kids | Sort-Object id)) {
                $ph = Read-ItemPhases $r.id
                $cur = ''; if ($r.id -eq $sid) { $cur = ' <span class="st in-progress">current</span>' }
                $bpx = Get-ItemBreakpoint $r.id; if ($bpx) { $cur += ' <span class="st blocked" title="' + (HE $bpx) + '">Paused</span>' }
                $iv = Join-Kit "dashboard\items\$($r.id).md"; if (-not (Test-Path -LiteralPath $iv)) { Write-ItemPhaseView $r.id $ph }
                A ('<tr><td><a href="{0}">{1}</a>{2}</td><td>{3}</td><td>{4}</td>' -f (Rel $iv), (HE $r.id), $cur, (HE $r.type), (HE $r.title))
                foreach ($k in $ph8) { $o = $ph[$k]; A ('<td class="phc" title="{0}">{1}</td>' -f (HE ("$($script:PhaseList[$k]): $($o.status) $($o.updated) $($o.agent) $($o.note)")), $PHM[$o.status]) }
                $dx = Read-ItemDecisions $r.id
                $rsv = $dx.rulesetVersion.value; if (-not $rsv) { $rsv = '<span class="ph blk" title="required before development">!</span>' } else { $rsv = HE $rsv }
                $trd = $dx.targetReleaseDate.value; if (-not $trd) { $trd = '<span class="ph blk" title="required before development">!</span>' } else { $trd = HE $trd }
                $pm = @(); foreach ($pr in @(Get-PpmStatus $r.id)) { $ab = @{ 'PPM\CodeReview' = 'CR'; 'PPM\TestCases' = 'TC'; 'PPM\L6-Attestation' = 'L6'; 'ManualSteps' = 'MS' }[$pr.key]; if ($pr.ok) { $pm += ('<span class="ph done" title="{0}: {1} file(s)">{2}</span>' -f (HE $pr.label), $pr.files, $ab) } elseif ($pr.need -like 'n/a*') { $pm += ('<span class="ph todo" title="{0}: not needed">{1}</span>' -f (HE $pr.label), $ab) } else { $pm += ('<span class="ph run" title="{0}: missing (needed for {1})">{2}</span>' -f (HE $pr.label), (HE $pr.need), $ab) } }
                A ('<td>{0}</td><td>{1}</td><td class="phc">{2}</td><td>{3}</td><td>{4}</td></tr>' -f $rsv, $trd, ($pm -join ' '), $r.ac, $r.tc)
            }
        }
    }
}
if (-not $rowsOut.Count) { A ('<tr><td colspan="{0}" class="muted">No work items yet. Business Lead: pick your team (V1.ps1 List-Teams), then give an ID - only the IDs you name get a folder.</td></tr>' -f $ncol) }
A '</table><div class="muted">PPM: <b>CR</b> human code review, <b>TC</b> test case file, <b>L6</b> L6 attestation, <b>MS</b> manual steps (green = file present, amber = missing, grey = not needed). Ruleset / Target ! = decision missing (development cannot start).</div><div class="muted">&#10003; done &nbsp; &#8230; in progress &nbsp; ! blocked &nbsp; &middot; not started. Per-item view: dashboard/items/&lt;ID&gt;.md (Pipeline.ps1 Phase -Id &lt;ID&gt;).</div></section>'
A '</main><div class="ai">Static page from tools/Update-Dashboard.ps1 (auto-refreshes every 60 s if left open). Links to analysis files open locally.</div></body></html>'
$html = Join-Kit 'dashboard\index.html'
Write-TextFile $html $sb.ToString()
if ($Action -eq 'Show') { Write-Output (Read-TextFile $scopePath) }
Write-Host ("[Update-Dashboard] {0}: story {1}, AC {2}/{3} done, {4} rules, {5} test cases. {6}" -f $Action, $sid, $done, $acs.Count, @(Items $doc 'Rules touched').Count, @(Items $doc 'Test cases').Count, $html)
if ($Open) { Start-Process $html }
