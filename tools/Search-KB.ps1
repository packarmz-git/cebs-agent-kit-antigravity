<#
.SYNOPSIS
  Search the imported CEBS knowledge base (kb\*.txt, kb\*.md) without loading it all into chat.
.DESCRIPTION
  Returns matching lines with doc number, document name (title from kb\manifest.json), page (from '=== Page N ===' markers written by the PDF extractors), file and line number, plus -Context lines around each hit.
  Default: lines containing ALL query words rank first, then lines with most words. -Phrase = exact phrase, -Regex = .NET regex.
  Output is capped (-MaxKB, default 40) so it fits in a model context.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Search-KB.ps1 -Query "auto assign toggle" -Context 2
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Search-KB.ps1 -Query "ExportRuleXMLBatch" -Doc 05
#>
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$Query,
    [int]$Context = 1,
    [int]$Max = 40,
    [string]$Doc,
    [switch]$Phrase,
    [switch]$Regex,
    [int]$MaxKB = 40,
    [string]$KbDir,
    [string]$Agent
)
. "$PSScriptRoot\_Common.ps1"
if (-not $KbDir) { $KbDir = Join-Kit 'kb' }
$files = @(Get-ChildItem -LiteralPath $KbDir -File -ErrorAction SilentlyContinue | Where-Object { ($_.Extension -in @('.txt', '.md')) -and $_.Name -notin @('_INDEX.md', 'README.md') } | Sort-Object Name)
$files = @($files | Where-Object { $_.Name -notlike '_INDEX-*' -and $_.Name -ne 'urls.md' })
$titles = Get-KbTitles $KbDir
function Get-DocName([string]$f) { if ($titles.ContainsKey($f) -and $titles[$f].title) { $n = $titles[$f].title; if ($n.Length -gt 80) { $n = $n.Substring(0, 80) + '...' }; return $n }; return [System.IO.Path]::GetFileNameWithoutExtension($f).Substring(3).Trim() }
if ($Doc) { $files = @($files | Where-Object { $_.Name.StartsWith($Doc) }) }
if ($Agent -and $files.Count) {
    $mine = Get-KbDocsForAgent $Agent $KbDir
    if ($mine.Count) {
        $files = @($files | Where-Object { $mine -contains $_.Name.Substring(0, [Math]::Min(2, $_.Name.Length)) })
        Write-Host "[Search-KB] Agent scope $Agent : docs $($mine -join ' ') ($($files.Count) file(s)). Not found? re-run WITHOUT -Agent to widen to the full KB."
    }
}
if ($files.Count -eq 0) { Write-Host "Knowledge base is empty ($KbDir). Run tools\Import-KnowledgeBase.ps1 first."; exit 1 }

$ic = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
if ($Regex) { $rxs = @(New-Object System.Text.RegularExpressions.Regex($Query, $ic)) }
elseif ($Phrase) { $rxs = @(New-Object System.Text.RegularExpressions.Regex([System.Text.RegularExpressions.Regex]::Escape($Query), $ic)) }
else {
    $terms = @($Query -split '\s+' | Where-Object { $_.Length -ge 2 })
    $rxs = @($terms | ForEach-Object { New-Object System.Text.RegularExpressions.Regex([System.Text.RegularExpressions.Regex]::Escape($_), $ic) })
}
$phraseRx = New-Object System.Text.RegularExpressions.Regex([System.Text.RegularExpressions.Regex]::Escape($Query), $ic)
$need = $rxs.Count

$hits = New-Object System.Collections.Generic.List[object]
$perDoc = [ordered]@{}
$cache = @{}
$pages = @{}
foreach ($f in $files) {
    $lines = [System.IO.File]::ReadAllLines($f.FullName)
    $cache[$f.Name] = $lines
    $pg = New-Object int[] ($lines.Length); $cp = 0
    for ($i = 0; $i -lt $lines.Length; $i++) { if ($lines[$i] -match '^=== Page (\d+) ===$') { $cp = [int]$Matches[1] }; $pg[$i] = $cp }
    $pages[$f.Name] = $pg
    $n = 0
    for ($i = 0; $i -lt $lines.Length; $i++) {
        $l = $lines[$i]; if (-not $l -or $l -match '^=== Page \d+ ===$') { continue }
        $score = 0; foreach ($r in $rxs) { if ($r.IsMatch($l)) { $score++ } }
        if ($score -eq 0) { continue }
        if ($need -gt 1 -and $score -lt [Math]::Min(2, $need) -and -not $Regex) { $score = $score * 0.5 }
        if ($phraseRx.IsMatch($l)) { $score += $need }
        $hits.Add([pscustomobject]@{ file = $f.Name; doc = $f.Name.Substring(0, 2); line = $i; score = $score })
        $n++
    }
    if ($n) { $perDoc[$f.Name] = $n }
}
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("# KB search: '$Query'  ($($hits.Count) matching lines in $($perDoc.Count) of $($files.Count) docs)")
foreach ($k in $perDoc.Keys) { [void]$sb.AppendLine(('  [KB-{0}] {1} ({2}): {3} lines' -f $k.Substring(0, 2), (Get-DocName $k), $k, $perDoc[$k])) }
[void]$sb.AppendLine('')
$top = @($hits | Sort-Object -Property @{Expression = 'score'; Descending = $true}, @{Expression = 'file'; Ascending = $true}, @{Expression = 'line'; Ascending = $true} | Select-Object -First $Max)
foreach ($h in ($top | Sort-Object file, line)) {
    $lines = $cache[$h.file]
    $pn = $pages[$h.file][$h.line]; $cite = "[KB-$($h.doc)]"; $pg = 'page ?'; if ($pn -gt 0) { $cite = "[KB-$($h.doc) p.$pn]"; $pg = "page $pn" }
    [void]$sb.AppendLine(('--- {0} {1}, {2}  ({3} line {4})' -f $cite, (Get-DocName $h.file), $pg, $h.file, ($h.line + 1)))
    $a = [Math]::Max(0, $h.line - $Context); $b = [Math]::Min($lines.Length - 1, $h.line + $Context)
    for ($j = $a; $j -le $b; $j++) {
        $t = $lines[$j]
        if ($t.Length -gt 400) {
            # 1.1.15: a long line (PDF text is often one line per paragraph) is cut around its first match, not at the start
            $mp = -1; foreach ($r in @(@($phraseRx) + $rxs)) { $mm = $r.Match($t); if ($mm.Success -and ($mp -lt 0 -or $mm.Index -lt $mp)) { $mp = $mm.Index } }
            $s0 = 0; if ($mp -gt 150) { $s0 = [Math]::Min($mp - 150, $t.Length - 400) }
            $t = $(if ($s0 -gt 0) { '...' } else { '' }) + $t.Substring($s0, 400) + $(if ($s0 + 400 -lt $t.Length) { '...' } else { '' })
        }
        $mark = '   '; if ($j -eq $h.line) { $mark = '>> ' }
        [void]$sb.AppendLine($mark + $t)
    }
}
if ($hits.Count -gt $top.Count) { [void]$sb.AppendLine(''); [void]$sb.AppendLine("[$($hits.Count - $top.Count) more hits not shown. Narrow with -Doc NN, -Phrase, or more specific words; raise -Max.]") }
Write-Output (Limit-Text $sb.ToString() $MaxKB 'Narrow the query or use -Doc NN.')
