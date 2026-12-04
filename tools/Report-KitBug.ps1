<#
.SYNOPSIS
  File a kit bug report: a kit tool or workflow failed or misbehaved.
.DESCRIPTION
  1.1.46. The agent files one by itself when a kit tool fails or misbehaves (a parser error, an exception, a wrong or
  missing result, a step that contradicts the instructions), without the dev asking, and also when the dev asks.
  One file per bug in the synced Enterprise Case Documents library: <library>\<kitFeedbackFolder, default
  'CaseCrusadersSystems\CEBS Agent Kit'>\Bug Reports\<yyyy-MM-dd-HHmm>_<TEAM>_<initials>_<slug>.md (front matter: type, status, date, team,
  initials, kitVersion, tool, title). Body: the tool or workflow, what happened, the expected result, the error text,
  the steps. Secrets and passwords are stripped (host names and IDs are fine: SharePoint is internal).
  Dedupe: an OPEN bug with the same tool and title -> AGENT: KIT-BUG-DUPLICATE, nothing written.
  Library not synced -> local\kit-feedback-queue\Bug Reports\ + AGENT: SETUP-SHAREPOINT-SYNC (folder not found: SETUP-KIT-FEEDBACK-FOLDER); moved later by Kit-Health /
  the daily run.
.EXAMPLE
  .\tools\Report-KitBug.ps1 -Tool Export-Rules.ps1 -Title 'Resolve fails on PS 7' -Happened 'Db-Query got -Sql as MaxRows' -Expected 'RESOLVED lines' -ErrorText $err -Steps '1. Export-Rules -Resolve -DbEnv L1'
  .\tools\Report-KitBug.ps1 -Tool Pipeline.ps1 -Title 'Status parser error' -ErrorFile work\_shared\err.txt
  .\tools\Report-KitBug.ps1 -List
  .\tools\Report-KitBug.ps1 -Resolve 2026-12-04-1410_PP_MP_resolve-fails-on-ps-7.md -Note 'Fixed in 1.1.47'
#>
param(
    [string]$Tool,
    [string]$Title,
    [string]$Happened,
    [string]$Expected,
    [string]$ErrorText,
    [string]$ErrorFile,
    [string]$Steps,
    [switch]$DevAsked,
    [string]$Item,
    [string]$Initials,
    [string]$Resolve,
    [string]$Note,
    [switch]$List,
    [switch]$All,
    [switch]$Flush,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
. "$PSScriptRoot\_KitFeedback.ps1"

if ($Flush) {
    $r = Invoke-KfFlush
    if (-not $r.Synced -and $r.Left) { Write-KfNotSynced }
    Write-Output ("[Kit] Feedback queue: moved $($r.Moved), still queued $($r.Left).")
    exit 0
}

if ($List) {
    $es = @(Get-KfEntries 'bug' -IncludeQueue | Where-Object { $All -or $_['status'] -ne 'resolved' })
    if (-not $es.Count) { Write-Output '[Kit] No open kit bug reports.'; exit 0 }
    foreach ($e in $es) { Write-Output ("{0} | {1} | {2} {3} | {4} | {5} | {6}" -f $e['status'], $e['date'], $e['team'], $e['initials'], $e['tool'], $e['title'], ($e.Name + $(if ($e.Location -eq 'queue') { ' (queued)' } else { '' }))) }
    exit 0
}

if ($Resolve) {
    $e = Find-KfEntry 'bug' $Resolve
    if ($null -eq $e) { Write-Output 'AGENT: KIT-BUG-NOT-FOUND'; Write-Output "[Kit] No bug report file matches '$Resolve'. List them: .\tools\Report-KitBug.ps1 -List"; if ((Resolve-KfBase).State -ne 'ok') { Write-KfNotSynced }; exit 1 }
    if ($e.Contains('Ambiguous')) { Write-Output 'AGENT: KIT-BUG-AMBIGUOUS'; $e.Ambiguous | ForEach-Object { Write-Output "  $_" }; exit 1 }
    if ($e['status'] -eq 'resolved') { Write-Output "AGENT: KIT-BUG-ALREADY-RESOLVED $($e.Name)"; exit 0 }
    Set-KfResolved $e (ConvertTo-KfOneLine $Note 300) (Get-KfInitials $Initials)
    Write-Output "AGENT: KIT-BUG-RESOLVED $($e.Name)"
    exit 0
}

$tl = ConvertTo-KfOneLine $Tool 80
$ti = ConvertTo-KfOneLine $Title 120
if (-not $tl -or -not $ti) { Write-Output 'AGENT: KIT-BUG-INPUT'; Write-Output '[Kit] -Tool (tool or workflow) and -Title are required (plus -Happened, -Expected, -ErrorText or -ErrorFile, -Steps).'; exit 2 }
$key = (Get-KfKey $tl) + '|' + (Get-KfKey $ti)
$dup = @(Get-KfEntries 'bug' -IncludeQueue | Where-Object { $_['status'] -ne 'resolved' -and ((Get-KfKey $_['tool']) + '|' + (Get-KfKey $_['title'])) -eq $key })
if ($dup.Count) { Write-Output "AGENT: KIT-BUG-DUPLICATE $($dup[0].Name)"; Write-Output '[Kit] Already reported as an open bug; nothing written.'; exit 0 }

$err = [string]$ErrorText
if ($ErrorFile) {
    if (-not (Test-Path -LiteralPath $ErrorFile -PathType Leaf)) { Write-Output "AGENT: KIT-BUG-INPUT"; Write-Output "[Kit] -ErrorFile '$ErrorFile' not found."; exit 2 }
    $err = (($err + "`n") + [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $ErrorFile).ProviderPath)).Trim()
}
$err = Protect-KfText $err
if ($err.Length -gt 6000) { $err = $err.Substring(0, 6000) + "`n[... cut at 6000 characters]" }
$err = $err -replace '```', "'''"
function Get-Para([string]$s, [string]$dflt) { $t = (Protect-KfText ([string]$s)).Trim(); if (-not $t) { return $dflt }; if ($t.Length -gt 3000) { $t = $t.Substring(0, 3000) + ' [...]' }; return $t }

$fm = [ordered]@{
    type = 'bug'; status = 'open'; date = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm'); team = (Get-KfTeam)
    initials = (Get-KfInitials $Initials); kitVersion = (Get-KfKitVersion); tool = $tl; title = $ti
    reportedBy = $(if ($DevAsked) { 'dev' } else { 'agent (automatic)' })
    host = ('PowerShell ' + $PSVersionTable.PSVersion.ToString() + ' ' + [string]$PSVersionTable.PSEdition)
}
if ($Item) { $fm['item'] = (ConvertTo-KfOneLine $Item 40) }
$body = "# Kit bug: $ti`n`n## Tool or workflow`n`n$tl`n`n## What happened`n`n$(Get-Para $Happened '(not given)')`n`n" +
    "## Expected result`n`n$(Get-Para $Expected '(not given)')`n`n## Error text`n`n" + $(if ($err) { "``````text`n$err`n``````" } else { '(none)' }) +
    "`n`n## Steps to reproduce`n`n$(Get-Para $Steps '(not given)')`n"
if ($DryRun) { Write-Output '[Kit] Dry run - would write:'; Write-Output (Format-KfFile $fm $body); exit 0 }
$w = Write-KfNew 'bug' ($tl + ' ' + $ti) $fm $body
if ($w.Queued) { Write-Output "AGENT: KIT-BUG-QUEUED $($w.Name)"; Write-KfNotSynced }
else { Write-Output "AGENT: KIT-BUG-FILED $($w.Name)" }
exit 0
