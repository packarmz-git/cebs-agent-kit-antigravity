<#
.SYNOPSIS
  Build the auto-loaded application primer and Pega fundamentals primer (local\instructions\app-primer / pega-primer
  .instructions.md) from the local KB (1.1.13).
.DESCRIPTION
  Runs on the user's PC (Setup-Workspace.ps1 run it). Reads kb\_INDEX.md, kb\manifest.json, the kb\NN-*.txt|md text,
  kb\app-primer-notes.md (optional, maintainer-written overview, copied first) and memory\shared\glossary.md, and writes a
  compact overview: case types, flows, rulesets, naming conventions, environments L1-L6, glossary, and a links index to the
  full KB files. The output holds application content, so it stays local (local/* is git-ignored); it is read on demand
  chat (applyTo '**'). The Pega primer covers rule types, rule resolution, rulesets / branches / versions, flows / assignments /
  routing, data pages, activities vs data transforms, check-in / out, guardrails and team practices, each with KB links; it is
  reference, kept apart from agent memory. Capped (app 8,000 chars, Pega 6,000) so chat start stays fast. Check understanding with /app-check.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Build-AppPrimer.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Build-AppPrimer.ps1 -Check
#>
param([switch]$Check, [int]$MaxChars = 8000, [Parameter(ValueFromRemainingArguments = $true)]$Rest)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
$MaxChars = [Math]::Max(2000, [Math]::Min($MaxChars, 12000))
$out = Join-Kit 'local\instructions\app-primer.instructions.md'
$kb = Join-Kit 'kb'
if ($Check) {
    if (Test-Path -LiteralPath $out) { $i = Get-Item -LiteralPath $out; Write-Output "App primer: $($i.Length) bytes, built $($i.LastWriteTime.ToString('yyyy-MM-dd HH:mm')) (local\instructions\app-primer.instructions.md)." } else { Write-Output 'App primer: not built yet - run tools\Build-AppPrimer.ps1.' }
    exit 0
}
function Cut([string]$s, [int]$n) { $s = ($s -replace '\s+', ' ').Trim(); if ($s.Length -gt $n) { $s = $s.Substring(0, $n - 3).TrimEnd() + '...' }; return $s }
function TopN($counts, [int]$n) { return @($counts.GetEnumerator() | Sort-Object @{ e = { $_.Value }; Descending = $true }, @{ e = { $_.Key } } | Select-Object -First $n | ForEach-Object { $_.Key }) }

# ---- KB documents (index rows) + text
$docs = @()
$idx = Join-Path $kb '_INDEX.md'
if (Test-Path -LiteralPath $idx) {
    foreach ($l in ((Read-TextFile $idx) -split "`r?`n")) {
        if ($l -match '^\|\s*(\d{1,3})\s*\|\s*([^|]+?)\s*\|\s*([^|]*?)\s*\|(.*)$') { $c = @($Matches[4] -split '\|'); $kw = ''; if ($c.Count -ge 6) { $kw = $c[5].Trim() }; $docs += [pscustomobject]@{ doc = $Matches[1]; file = $Matches[2]; title = $Matches[3]; kw = $kw } }
    }
}
if (-not $docs.Count -and (Test-Path -LiteralPath $kb)) {
    foreach ($f in (Get-ChildItem -LiteralPath $kb -File | Where-Object { $_.Name -match '^(\d{2,3})-.+\.(txt|md)$' } | Sort-Object Name)) { $docs += [pscustomobject]@{ doc = ($f.Name -replace '^(\d+)-.*$', '$1'); file = $f.Name; title = ($f.BaseName -replace '^\d+-', '' -replace '[-_]+', ' '); kw = '' } }
}
$ct = @{}; $rs = @{}; $fl = @{}; $nm = New-Object System.Collections.Generic.List[string]; $gl = [ordered]@{}
foreach ($d in $docs) {
    $p = Join-Path $kb $d.file; if (-not (Test-Path -LiteralPath $p)) { continue }
    $t = Read-TextFile $p
    foreach ($m in [regex]::Matches($t, '\b[A-Z][A-Za-z0-9]*(-[A-Za-z0-9]+)*-Work(-[A-Za-z0-9_]+)+\b')) { $ct[$m.Value] = 1 + [int]$ct[$m.Value] }
    foreach ($m in [regex]::Matches($t, '(?im)\bcase\s+types?\s*[:\-]\s*([^\r\n]{3,120})')) { $k = Cut $m.Groups[1].Value 90; $ct[$k] = 2 + [int]$ct[$k] }
    foreach ($m in [regex]::Matches($t, '\b([A-Z][A-Za-z0-9_]{2,}):\d{2}-\d{2}-\d{2}\b')) { $rs[$m.Groups[1].Value] = 1 + [int]$rs[$m.Groups[1].Value] }
    foreach ($m in [regex]::Matches($t, '(?i)\bruleset\s*[:\-]\s*([A-Z][A-Za-z0-9_]{2,})\b')) { $rs[$m.Groups[1].Value] = 1 + [int]$rs[$m.Groups[1].Value] }
    foreach ($m in [regex]::Matches($t, '\b[A-Z][A-Za-z0-9_]*Flow[A-Za-z0-9_]*\b|(?i)\bflow\s*(rule)?\s*[:\-]\s*([A-Za-z][A-Za-z0-9_]{2,})')) { $k = $(if ($m.Groups[2].Success) { $m.Groups[2].Value } else { $m.Value }); if ($k -notmatch '^(Flow|Flows|Workflow|Workflows|DataFlow)$') { $fl[$k] = 1 + [int]$fl[$k] } }
    foreach ($m in [regex]::Matches($t, '(?im)^[^\r\n]*\b(naming convention|naming standard|prefix(ed)? with|must start with|named like)\b[^\r\n]*$')) { if ($nm.Count -lt 8) { $nm.Add((Cut $m.Value 160) + " [KB-$($d.doc)]") } }
    foreach ($m in [regex]::Matches($t, '(?m)^\s*([A-Z][A-Z0-9&/]{1,9})\s+(?:-|\u2013|:|=)\s+([A-Z][^\r\n]{4,110})$')) { $k = $m.Groups[1].Value; if (-not $gl.Contains($k) -and $gl.Count -lt 30) { $gl[$k] = (Cut $m.Groups[2].Value 100) } }
}
# entry-point rules per feature / case area (the KB is the app map an agent built by walking the application)
$ep = [ordered]@{}
foreach ($d in $docs) {
    $p = Join-Path $kb $d.file; if (-not (Test-Path -LiteralPath $p)) { continue }
    $t = Read-TextFile $p; $c = [ordered]@{}
    foreach ($m in [regex]::Matches($t, '(?i)\b(data\s*transform|DT|activity|flow\s*action|flow|data\s*page|section|decision\s*table|when\s*rule|report\s*definition|connector)\b\s*(?:rule)?\s*[:=\-]?\s*`?((?-i)D_[A-Za-z0-9_]+|[A-Za-z][A-Za-z0-9_]*[A-Z_][A-Za-z0-9_]*)`?')) {
        $nmv = $m.Groups[2].Value; if ($nmv -match '^(and|the|for|from|with|rule|rules|name|type|then|that|this|which|calls?|uses?)$') { continue }
        $ty = ($m.Groups[1].Value -replace '\s+', ' ').ToLowerInvariant(); if ($ty -eq 'dt') { $ty = 'data transform' }
        $k2 = "$nmv ($ty)"; if (-not $c.Contains($k2) -and $c.Count -lt 8) { $c[$k2] = 1 }
    }
    foreach ($m in [regex]::Matches($t, '\bD_[A-Za-z0-9_]{2,}\b')) { $k2 = "$($m.Value) (data page)"; if (-not $c.Contains($k2) -and $c.Count -lt 8) { $c[$k2] = 1 } }
    if ($c.Count) { $ep[$d.doc] = "- $(Cut $d.title 60) [KB-$($d.doc)]: " + (@($c.Keys) -join ', ') }
}
$gf = Join-Path (Join-Path (Get-MemoryRoot) 'shared') 'glossary.md'
if (Test-Path -LiteralPath $gf) { foreach ($l in ((Read-TextFile $gf) -split "`r?`n")) { if ($l -match '^\s*-\s*\**([^:*]{2,40})\**\s*[:\-]\s*(.{3,})$' -and $gl.Count -lt 40) { $gl[$Matches[1].Trim()] = (Cut $Matches[2] 100) } } }

# ---- environments (config + shared URL list; names only)
$cfg = Get-KitConfig; $envs = [ordered]@{}
foreach ($e in @('L1', 'L2', 'L3', 'L4', 'L5', 'L6')) { $envs[$e] = @() }
if ($cfg.Contains('apiEnvs') -and $cfg.apiEnvs) { foreach ($pp in $cfg.apiEnvs.PSObject.Properties) { if ($envs.Contains($pp.Name)) { $envs[$pp.Name] += $(if ($pp.Value.PSObject.Properties['apim'] -and $pp.Value.apim) { 'API via APIM' } else { 'API direct (non-APIM)' }) } } }
try { $ur = Read-UrlRegistry; foreach ($n in $ur.Keys) { if ($n -match '\b(L[1-6])\b') { $envs[$Matches[1]] += "URL '$n'" } } } catch { }

# ---- compose (sections are trimmed to the cap, links index kept)
$S = New-Object System.Collections.Generic.List[string]
$S.Add("---`napplyTo: '**'`ndescription: 'CEBS application primer (local, generated by tools/Build-AppPrimer.ps1 from the KB).'`n---")
$S.Add("# Application primer (local, generated $(Get-NowStamp) - do not edit; rebuilt by Setup-Workspace.ps1)")
$S.Add("Know the application from this first; open a KB file (links below) or ``Search-KB.ps1 -Query`` only for detail. Cite [KB-NN p.N].")
$notes = Join-Path $kb 'app-primer-notes.md'
if (Test-Path -LiteralPath $notes) { $S.Add("`n## Overview (maintainer notes)`n" + ((Read-TextFile $notes).Trim())) }
if ($docs.Count) { $S.Add("`n## What the KB covers`n" + ((@($docs | ForEach-Object { "- KB-$($_.doc) $(Cut $_.title 80)" + $(if ($_.kw) { " - $(Cut $_.kw 70)" } else { '' }) }) -join "`n"))) }
if ($ep.Count) { $S.Add("`n## Entry-point rules by feature / case area (start analysis here)`n" + (@($ep.Values) -join "`n")) }
$x = @(TopN $ct 12); if ($x.Count) { $S.Add("`n## Case types`n" + ((@($x | ForEach-Object { "- $_" })) -join "`n")) }
$x = @(TopN $fl 15); if ($x.Count) { $S.Add("`n## Flows`n" + ($x -join ', ')) }
$x = @(TopN $rs 12); if ($x.Count) { $S.Add("`n## Key rulesets`n" + ($x -join ', ')) }
if ($nm.Count) { $S.Add("`n## Naming conventions`n" + ((@($nm | ForEach-Object { "- $_" })) -join "`n")) }
$S.Add("`n## Environments (none is Prod; Prod is always refused)`n" + ((@($envs.Keys | ForEach-Object { "- ${_}: " + $(if ($envs[$_].Count) { ($envs[$_] | Select-Object -Unique) -join '; ' } else { 'test env' }) })) -join "`n") + "`n- DB (read-only): ``Db-Query.ps1 -Env <L1..L6>``; API test cases: ``Api-Case.ps1``")
if ($gl.Count) { $S.Add("`n## Glossary`n" + ((@($gl.Keys | ForEach-Object { "- ${_}: $($gl[$_])" })) -join "`n")) }
$links = "`n## Links index (full files)`n" + $(if ($docs.Count) { (@($docs | ForEach-Object { "- [KB-$($_.doc)] kb/$($_.file)" }) -join "`n") } else { '- (no KB imported yet: tools\Import-KnowledgeBase.ps1)' }) + "`n- Per-role reading lists: kb/_INDEX-<role>.md; search: tools/Search-KB.ps1"
$body = ''; foreach ($s in $S) { if (($body.Length + $s.Length + $links.Length + 2) -le $MaxChars) { $body += $s + "`n" } else { $room = $MaxChars - $body.Length - $links.Length - 40; if ($room -gt 200) { $body += $s.Substring(0, [Math]::Min($s.Length, $room)) + "`n[...trimmed to the size cap]`n" }; break } }
$txt = $body + $links + "`n"
if ($txt.Length -gt $MaxChars) { $txt = $txt.Substring(0, $MaxChars - 30) + "`n[primer truncated]`n" }
Ensure-Dir (Split-Path $out -Parent) | Out-Null
Write-TextFile $out $txt
Write-Output "App primer written: local\instructions\app-primer.instructions.md ($($txt.Length) chars, cap $MaxChars; $($docs.Count) KB docs). Check it with /app-check."

# ---- 1.1.13: Pega fundamentals primer (reference, separate from agent memory) -> local\instructions\pega-primer.instructions.md
# Topic lines are generic Pega platform facts (kit-authored); the KB lines and links come from the local KB files.
$pegaOut = Join-Kit 'local\instructions\pega-primer.instructions.md'
$topics = [ordered]@{
    'Rule types' = @('rule type|rule types|rule-obj|rule category', 'Everything is a rule (Class|Name|Type): flows, flow actions, sections, data transforms, activities, when, decision tables, data pages, properties.')
    'Rule resolution' = @('rule resolution|class hierarchy|inheritance|pattern inheritance|directed inheritance', 'At run time Pega picks the rule by name + class (pattern then directed inheritance), the user''s ruleset stack, version, circumstance and availability.')
    'Rulesets, branches, versions' = @('ruleset|branch|ruleset version|application stack|patch version', 'Rules live in ruleset versions (NN-NN-NN); develop in a branch ruleset, merge when done; lock released versions; never edit locked rules.')
    'Flows, assignments, routing' = @('flow|assignment|routing|router|work queue|worklist|stage|case lifecycle|sla', 'Case life cycle: stages -> processes (flows) -> steps; assignments wait for a user or work queue (routing, SLAs); flow actions complete them.')
    'Data pages' = @('data page|d_|declare_|load management|data source', 'Data pages (D_...) load data on demand from a source (data transform, activity, connector, report), scoped thread / requestor / node, refreshed by strategy.')
    'Activities vs data transforms' = @('activity|activities|data transform|pxbase|java step', 'Prefer data transforms (and declaratives) for mapping; activities only for procedural logic no other rule type covers - guardrail warnings otherwise.')
    'Check-in / check-out' = @('check in|check-in|checkin|check out|check-out|checkout|private edit|save as', 'Check out to edit (private copy), check in with a comment; private edit is for locked rules only; Save As into your branch / ruleset.')
    'Guardrails' = @('guardrail|warning|compliance score|best practice', 'Keep guardrail score high: no unjustified warnings, no hand-coded Java, small activities, reuse over copy, justify any warning.')
    'Team best practices' = @('naming convention|code review|peer review|standards|unit test|pega unit|deployment', 'Follow team naming, one rule per change with a clear check-in comment, unit-test (PegaUnit), code review before merge, never change Prod.')
}
$pkb = @()
foreach ($d in $docs) { $p = Join-Path $kb $d.file; if (Test-Path -LiteralPath $p) { $pkb += [pscustomobject]@{ d = $d; t = (Read-TextFile $p) } } }
$P = New-Object System.Collections.Generic.List[string]
$P.Add("---`napplyTo: '**'`ndescription: 'Pega fundamentals primer (reference, local, generated by tools/Build-AppPrimer.ps1 from the KB). Not agent memory.'`n---")
$P.Add("# Pega fundamentals primer (reference - not learned memory; generated $(Get-NowStamp), rebuilt by Setup-Workspace.ps1)")
$P.Add("Use for Pega concepts; your memory brief holds what you learned. Detail: the KB pages linked per topic or ``Search-KB.ps1 -Query``.")
foreach ($tp in $topics.Keys) {
    $re = '(?i)\b(' + $topics[$tp][0] + ')'
    $hits = @(); $line = ''
    foreach ($x in $pkb) {
        $n = ([regex]::Matches($x.t, $re)).Count + 5 * ([regex]::Matches(($x.d.title + ' ' + $x.d.kw), $re)).Count
        if ($n) { $hits += [pscustomobject]@{ x = $x; n = $n } }
    }
    $hits = @($hits | Sort-Object n -Descending | Select-Object -First 3)
    if ($hits.Count) { $m = [regex]::Match($hits[0].x.t, '(?m)^[^\r\n]{0,160}' + $re + '[^\r\n]{0,160}$'); if ($m.Success) { $line = (Cut $m.Value 200) + " [KB-$($hits[0].x.d.doc)]" } }
    $s = "`n## $tp`n- $($topics[$tp][1])"
    if ($line) { $s += "`n- KB: $line" }
    if ($hits.Count) { $s += "`n- Read: " + ((@($hits | ForEach-Object { "kb/$($_.x.d.file)" })) -join ', ') }
    $P.Add($s)
}
$pmax = [Math]::Min($MaxChars, 6000)
$ptxt = ''; foreach ($s in $P) { if (($ptxt.Length + $s.Length + 1) -le ($pmax - 30)) { $ptxt += $s + "`n" } else { $ptxt += "[...trimmed to the size cap]`n"; break } }
Write-TextFile $pegaOut $ptxt
Write-Output "Pega primer written: local\instructions\pega-primer.instructions.md ($($ptxt.Length) chars, cap $pmax)."
