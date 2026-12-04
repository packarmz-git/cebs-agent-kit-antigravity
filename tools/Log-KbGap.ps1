<#
.SYNOPSIS
  Log a KB gap WITH the agent's findings (ready to drop into the KB), append findings to an open gap, search or
  resolve gaps. One file per gap in the kit repo: kb/gaps/<yyyy-MM-dd-HHmm>_<TEAM>_<initials>_<slug>.md.
.DESCRIPTION
  1.1.47. The agent runs this by itself (no asking, no explaining) at the point it has found an answer the knowledge
  base should have held (a DB query, a rule export, a web or docs search, asking the dev). The file holds the actual
  findings so the KB update needs no new research: the answer (-Findings), how it was found (-HowFound: exact
  queries, rule names, classes, tables, file paths, steps), caveats (-Caveats), the env and version it applies to
  (-Env, -AppliesTo), a proposed KB text block (-ProposedKbText) and its target KB file and section (-KbTarget).
  -FindingsFile <md or txt> adds a prepared findings write-up (it can stand in for -Findings / -HowFound /
  -ProposedKbText). A bare stub is refused (AGENT: KB-GAP-INPUT).
  Before researching a topic: -Search '<words>' lists earlier gaps (open and resolved) to reuse their findings.
  An OPEN gap with the same topic already exists -> the new findings are APPENDED to that file (dated, with
  initials) instead of a second file (AGENT: KB-GAP-UPDATED).
  Published like Update-TeamScope (tools\_RepoPublish.ps1): that one file is committed, main fast-forwarded and
  pushed; push rejected -> branch + PR compare URL (AGENT: KIT-FEEDBACK-PR). Offline / denied -> local\
  kit-feedback-queue\ (AGENT: KIT-FEEDBACK-QUEUED; 403/404 also AGENT: KIT-REPO-ACCESS); Kit-Health and the daily
  update publish it later. Secrets are always stripped. Never data values beyond what the KB needs; never credentials.
  -Resolve <file> -KbCommit <sha> | -KbFile '<KB file / section>' [-Note] marks the gap resolved and records where it went.
.EXAMPLE
  .\tools\Log-KbGap.ps1 -Topic 'Where OverallSLA is calculated' -LookedUp 'Which rule sets OverallSLA on Package Research cases' -Findings 'Declare Expression OverallSLA on FedEx-EBS-Work computes it from ...' -HowFound "Db-Query.ps1 -Env L1 -RuleName OverallSLA -RuleType Rule-Declare-Expressions; exported FedEx-EBS-Work|OverallSLA|Rule-Declare-Expressions" -Env L1 -AppliesTo 'EBS 03-59-12' -KbTarget 'KB-04 SLA Calculation, section Expressions' -ProposedKbText 'OverallSLA is a Declare Expression on FedEx-EBS-Work ...'
  .\tools\Log-KbGap.ps1 -Search 'overallsla'
  .\tools\Log-KbGap.ps1 -Resolve 2026-12-04-1410_PP_MP_where-overallsla-is-calculated.md -KbCommit 1a2b3c4 -KbFile 'KB-04 section Expressions'
#>
param(
    [string]$Topic,
    [string]$LookedUp,
    [string]$Findings,
    [string]$HowFound,
    [string]$Caveats,
    [string]$Env,
    [string]$AppliesTo,
    [string]$ProposedKbText,
    [Alias('Suggest')][string]$KbTarget,
    [string]$FoundIn,
    [string]$FindingsFile,
    [ValidateSet('', 'db-query', 'rule-export', 'web-search', 'docs', 'asked-dev', 'other')][string]$Source = '',
    [string]$Item,
    [string]$Initials,
    [string]$Resolve,
    [string]$KbCommit,
    [string]$KbFile,
    [string]$Note,
    [string]$Search,
    [string]$Show,
    [switch]$List,
    [switch]$All,
    [switch]$Flush,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
. "$PSScriptRoot\_KitFeedback.ps1"
$kind = 'gap'

if ($Flush) { $r = Invoke-KfFlush; Write-KfLines $r; Write-Output ("[Kit] Feedback queue: published $($r.Done), still queued $($r.Left)."); exit 0 }

if ($List -or $Search) {
    $es = @(Get-KfEntries $kind | Where-Object { $All -or $Search -or $_['status'] -ne 'resolved' })
    if ($Search) {
        $words = @(($Search.ToLowerInvariant() -split '\s+') | Where-Object { $_ })
        $es = @($es | Where-Object { $blob = ([string]$_['topic'] + ' ' + [string]$_['kbTarget'] + ' ' + [string]$_['Body']).ToLowerInvariant(); @($words | Where-Object { $blob.Contains($_) }).Count -eq $words.Count })
    }
    if (-not $es.Count) { Write-Output $(if ($Search) { "[Kit] No KB gap matches '$Search'. Research it, then log the gap with your findings." } else { '[Kit] No open KB gaps.' }); exit 0 }
    foreach ($e in $es) { Write-Output ("{0} | {1} | {2} {3} | {4} | KB target: {5} | {6}" -f $e['status'], $e['date'], $e['team'], $e['initials'], $e['topic'], $e['kbTarget'], ($e['Rel'] + $(if ($e['Location'] -eq 'queue') { ' (queued)' } else { '' }))) }
    if ($Search) { Write-Output '[Kit] Read a match with -Show <file> and reuse its findings; add new findings with the same -Topic (they are appended).' }
    exit 0
}

if ($Show) {
    $e = Find-KfEntry $kind $Show
    if ($null -eq $e -or $e.Contains('Ambiguous')) { Write-Output "[Kit] No single KB gap matches '$Show'."; exit 1 }
    if ($e['File']) { Write-Output ([System.IO.File]::ReadAllText($e['File'])) } else { Write-Output ($e['Body']) }
    exit 0
}

$team = Get-KfTeam; $ini = Get-KfInitials $Initials; $now = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm')

if ($Resolve) {
    $e = Find-KfEntry $kind $Resolve
    if ($null -eq $e) { Write-Output 'AGENT: KB-GAP-NOT-FOUND'; Write-Output "[Kit] No KB gap file matches '$Resolve'. List them: .\tools\Log-KbGap.ps1 -List"; exit 1 }
    if ($e.Contains('Ambiguous')) { Write-Output 'AGENT: KB-GAP-AMBIGUOUS'; $e.Ambiguous | ForEach-Object { Write-Output "  $_" }; exit 1 }
    if ($e['status'] -eq 'resolved') { Write-Output "AGENT: KB-GAP-ALREADY-RESOLVED $($e['Rel'])"; exit 0 }
    if (-not $KbCommit -and -not $KbFile) { Write-Output 'AGENT: KB-GAP-INPUT'; Write-Output '[Kit] -Resolve needs -KbCommit <sha> and/or -KbFile <KB file and section> (where the findings were added).'; exit 2 }
    $op = @{ kind = $kind; op = 'resolve'; rel = $e['Rel']; msg = "Resolve KB gap: $($e['topic']) ($team/$ini)"; prefix = ('kb-gaps/' + $team)
        fields = @{ resolved = $now; resolvedBy = $ini; kbCommit = (ConvertTo-KfOneLine $KbCommit 60); kbFile = (ConvertTo-KfOneLine $KbFile 200); resolution = (ConvertTo-KfOneLine $Note 300) } }
    if ($DryRun) { Write-Output "[Kit] Dry run: would mark $($e['Rel']) resolved."; exit 0 }
    $r = Invoke-KfPublish $op; Write-KfLines $r
    if (@('PUSHED', 'PR', 'QUEUED') -contains $r.Status) { Write-Output "AGENT: KB-GAP-RESOLVED $($e['Rel'])"; exit 0 }
    exit 1
}

# ---- new gap or appended findings ----
$t = ConvertTo-KfOneLine $Topic 120
$ff = ''
if ($FindingsFile) {
    if (-not (Test-Path -LiteralPath $FindingsFile -PathType Leaf)) { Write-Output 'AGENT: KB-GAP-INPUT'; Write-Output "[Kit] -FindingsFile '$FindingsFile' not found."; exit 2 }
    $ff = ConvertTo-KfBlock ([System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $FindingsFile).ProviderPath)) ''
}
if (-not $t) { Write-Output 'AGENT: KB-GAP-INPUT'; Write-Output '[Kit] -Topic is required.'; exit 2 }
$key = Get-KfKey $t
$open = @(Get-KfEntries $kind | Where-Object { $_['status'] -ne 'resolved' -and (Get-KfKey $_['topic']) -eq $key })

function Get-Sections([string]$h) {
    $s = New-Object System.Text.StringBuilder
    $add = { param($title, $val) if ($val) { [void]$s.Append("$h $title`n`n$val`n`n") } }
    & $add 'What the agent had to look up' (ConvertTo-KfBlock $LookedUp '')
    & $add 'Answer (findings)' (ConvertTo-KfBlock $Findings '')
    & $add 'How it was found (queries, rules, classes, tables, files, steps)' (ConvertTo-KfBlock $HowFound '')
    & $add 'Sources' (ConvertTo-KfBlock $FoundIn '')
    & $add 'Caveats' (ConvertTo-KfBlock $Caveats '')
    $ap = @(); if ($Env) { $ap += ('Env: ' + (ConvertTo-KfOneLine $Env 60)) }; if ($AppliesTo) { $ap += ('Version: ' + (ConvertTo-KfOneLine $AppliesTo 120)) }
    & $add 'Applies to' ($ap -join "`n")
    if ($ProposedKbText -or $KbTarget) {
        $pt = ConvertTo-KfBlock $ProposedKbText '(no text proposed yet)'
        & $add 'Proposed KB text' ($(if ($KbTarget) { 'Target: ' + (ConvertTo-KfOneLine $KbTarget 200) + "`n`n" } else { '' }) + "``````text`n" + ($pt -replace '```', "'''") + "`n``````")
    }
    & $add 'Findings write-up (file)' $ff
    return $s.ToString().TrimEnd() + "`n"
}

if ($open.Count) {
    $e = $open[0]
    if (-not $Findings -and -not $ff -and -not $HowFound -and -not $ProposedKbText) { Write-Output 'AGENT: KB-GAP-INPUT'; Write-Output "[Kit] Open gap $($e['Rel']) already covers this topic. Add NEW findings (-Findings / -HowFound / -ProposedKbText / -FindingsFile) to append them."; exit 2 }
    $append = "## Update $now ($ini, team $team, kit $(Get-KfKitVersion))`n`n" + (Get-Sections '###')
    $append = ConvertTo-KfAscii $append
    $op = @{ kind = $kind; op = 'append'; rel = $e['Rel']; msg = ("KB gap findings: " + $e["topic"] + " ($team/$ini)"); prefix = ('kb-gaps/' + $team); append = $append; fallback = '' }
    if ($DryRun) { Write-Output "[Kit] Dry run: would append to $($e['Rel']):"; Write-Output $append; exit 0 }
    $r = Invoke-KfPublish $op; Write-KfLines $r
    if (@('PUSHED', 'PR', 'QUEUED') -contains $r.Status) { Write-Output "AGENT: KB-GAP-UPDATED $($e['Rel'])"; exit 0 }
    exit 1
}

$miss = @()
if (-not $LookedUp) { $miss += '-LookedUp' }
if (-not $Findings -and -not $ff) { $miss += '-Findings (or -FindingsFile)' }
if (-not $HowFound -and -not $ff) { $miss += '-HowFound (or -FindingsFile)' }
if (-not $KbTarget) { $miss += '-KbTarget' }
if (-not $ProposedKbText -and -not $ff) { $miss += '-ProposedKbText (or -FindingsFile)' }
if ($miss.Count) { Write-Output 'AGENT: KB-GAP-INPUT'; Write-Output ("[Kit] A KB gap holds the findings, not a stub. Missing: " + ($miss -join ', ') + '. Log it at the point the answer is found.'); exit 2 }

$fm = [ordered]@{ type = 'kb-gap'; status = 'open'; date = $now; team = $team; initials = $ini; kitVersion = (Get-KfKitVersion); topic = $t; kbTarget = (ConvertTo-KfOneLine $KbTarget 200) }
if ($Env) { $fm['env'] = (ConvertTo-KfOneLine $Env 60) }
if ($AppliesTo) { $fm['appliesTo'] = (ConvertTo-KfOneLine $AppliesTo 120) }
if ($Source) { $fm['source'] = $Source }
if ($Item) { $fm['item'] = (ConvertTo-KfOneLine $Item 40) }
$text = Format-KfFile $fm ("# KB gap: $t`n`n" + (Get-Sections '##'))
$rel = New-KfName $kind $team $ini $t
$op = @{ kind = $kind; op = 'new'; rel = $rel; msg = "KB gap: $t ($team/$ini)"; prefix = ('kb-gaps/' + $team); text = $text }
if ($DryRun) { Write-Output "[Kit] Dry run: would add ${rel}:"; Write-Output $text; exit 0 }
$r = Invoke-KfPublish $op; Write-KfLines $r
if (@('PUSHED', 'PR', 'QUEUED') -contains $r.Status) { Write-Output "AGENT: KB-GAP-LOGGED $rel"; exit 0 }
exit 1
