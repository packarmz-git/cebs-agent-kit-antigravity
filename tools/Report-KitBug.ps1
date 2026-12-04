<#
.SYNOPSIS
  File a kit bug report (one file per bug in the kit repo: kit-bugs/<yyyy-MM-dd-HHmm>_<TEAM>_<initials>_<slug>.md).
.DESCRIPTION
  1.1.47. The agent files one by itself when a kit tool or workflow fails or misbehaves (a parser error, an exception,
  a wrong or missing result, a step that contradicts the instructions), without the dev asking, and also when the
  dev asks (-DevAsked). Body: the tool or workflow, what happened, the expected result, the error text, the steps.
  Secrets and passwords are always stripped. An OPEN bug with the same tool and title -> AGENT: KIT-BUG-DUPLICATE,
  nothing written. Published like Update-TeamScope (tools\_RepoPublish.ps1): that file only, push to main, else a
  branch + PR compare URL. Offline / denied -> local\kit-feedback-queue\ (AGENT: KIT-FEEDBACK-QUEUED; 403/404 also
  AGENT: KIT-REPO-ACCESS), published later by Kit-Health / the daily update.
  -Resolve <file> [-FixCommit <sha>] [-Note] marks it resolved.
.EXAMPLE
  .\tools\Report-KitBug.ps1 -Tool Export-Rules.ps1 -Title 'Resolve fails on PS 7' -Happened 'Db-Query got -Sql as MaxRows' -Expected 'RESOLVED lines' -ErrorText $err -Steps '1. Export-Rules -Resolve -DbEnv L1'
  .\tools\Report-KitBug.ps1 -List
  .\tools\Report-KitBug.ps1 -Resolve 2026-12-04-1410_PP_MP_export-rules-ps1-resolve-fails.md -FixCommit 2f0b97f -Note 'Fixed in 1.1.46'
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
    [string]$FixCommit,
    [string]$Note,
    [switch]$List,
    [switch]$All,
    [switch]$Flush,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
. "$PSScriptRoot\_KitFeedback.ps1"
$kind = 'bug'

if ($Flush) { $r = Invoke-KfFlush; Write-KfLines $r; Write-Output ("[Kit] Feedback queue: published $($r.Done), still queued $($r.Left)."); exit 0 }

if ($List) {
    $es = @(Get-KfEntries $kind | Where-Object { $All -or $_['status'] -ne 'resolved' })
    if (-not $es.Count) { Write-Output '[Kit] No open kit bug reports.'; exit 0 }
    foreach ($e in $es) { Write-Output ("{0} | {1} | {2} {3} | {4} | {5} | {6}" -f $e['status'], $e['date'], $e['team'], $e['initials'], $e['tool'], $e['title'], ($e['Rel'] + $(if ($e['Location'] -eq 'queue') { ' (queued)' } else { '' }))) }
    exit 0
}

$team = Get-KfTeam; $ini = Get-KfInitials $Initials; $now = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm')

if ($Resolve) {
    $e = Find-KfEntry $kind $Resolve
    if ($null -eq $e) { Write-Output 'AGENT: KIT-BUG-NOT-FOUND'; Write-Output "[Kit] No bug report file matches '$Resolve'. List them: .\tools\Report-KitBug.ps1 -List"; exit 1 }
    if ($e.Contains('Ambiguous')) { Write-Output 'AGENT: KIT-BUG-AMBIGUOUS'; $e.Ambiguous | ForEach-Object { Write-Output "  $_" }; exit 1 }
    if ($e['status'] -eq 'resolved') { Write-Output "AGENT: KIT-BUG-ALREADY-RESOLVED $($e['Rel'])"; exit 0 }
    $op = @{ kind = $kind; op = 'resolve'; rel = $e['Rel']; msg = "Resolve kit bug: $($e['title']) ($team/$ini)"; prefix = ('kit-bugs/' + $team)
        fields = @{ resolved = $now; resolvedBy = $ini; fixCommit = (ConvertTo-KfOneLine $FixCommit 60); resolution = (ConvertTo-KfOneLine $Note 300) } }
    if ($DryRun) { Write-Output "[Kit] Dry run: would mark $($e['Rel']) resolved."; exit 0 }
    $r = Invoke-KfPublish $op; Write-KfLines $r
    if (@('PUSHED', 'PR', 'QUEUED') -contains $r.Status) { Write-Output "AGENT: KIT-BUG-RESOLVED $($e['Rel'])"; exit 0 }
    exit 1
}

$tl = ConvertTo-KfOneLine $Tool 80
$ti = ConvertTo-KfOneLine $Title 120
if (-not $tl -or -not $ti) { Write-Output 'AGENT: KIT-BUG-INPUT'; Write-Output '[Kit] -Tool (tool or workflow) and -Title are required (plus -Happened, -Expected, -ErrorText or -ErrorFile, -Steps).'; exit 2 }
$key = (Get-KfKey $tl) + '|' + (Get-KfKey $ti)
$dup = @(Get-KfEntries $kind | Where-Object { $_['status'] -ne 'resolved' -and ((Get-KfKey $_['tool']) + '|' + (Get-KfKey $_['title'])) -eq $key })
if ($dup.Count) { Write-Output "AGENT: KIT-BUG-DUPLICATE $($dup[0]['Rel'])"; Write-Output '[Kit] Already reported as an open bug; nothing written.'; exit 0 }

$err = [string]$ErrorText
if ($ErrorFile) {
    if (-not (Test-Path -LiteralPath $ErrorFile -PathType Leaf)) { Write-Output 'AGENT: KIT-BUG-INPUT'; Write-Output "[Kit] -ErrorFile '$ErrorFile' not found."; exit 2 }
    $err = (($err + "`n") + [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $ErrorFile).ProviderPath)).Trim()
}
$err = (ConvertTo-KfBlock $err '' 6000) -replace '```', "'''"

$fm = [ordered]@{
    type = 'bug'; status = 'open'; date = $now; team = $team; initials = $ini; kitVersion = (Get-KfKitVersion); tool = $tl; title = $ti
    reportedBy = $(if ($DevAsked) { 'dev' } else { 'agent (automatic)' })
    host = ('PowerShell ' + $PSVersionTable.PSVersion.ToString() + ' ' + [string]$PSVersionTable.PSEdition)
}
if ($Item) { $fm['item'] = (ConvertTo-KfOneLine $Item 40) }
$body = "# Kit bug: $ti`n`n## Tool or workflow`n`n$tl`n`n## What happened`n`n$(ConvertTo-KfBlock $Happened '(not given)' 3000)`n`n" +
    "## Expected result`n`n$(ConvertTo-KfBlock $Expected '(not given)' 3000)`n`n## Error text`n`n" + $(if ($err) { "``````text`n$err`n``````" } else { '(none)' }) +
    "`n`n## Steps to reproduce`n`n$(ConvertTo-KfBlock $Steps '(not given)' 3000)`n"
$text = Format-KfFile $fm $body
$rel = New-KfName $kind $team $ini ($tl + ' ' + $ti)
$op = @{ kind = $kind; op = 'new'; rel = $rel; msg = "Kit bug: $tl - $ti ($team/$ini)"; prefix = ('kit-bugs/' + $team); text = $text }
if ($DryRun) { Write-Output "[Kit] Dry run: would add ${rel}:"; Write-Output $text; exit 0 }
$r = Invoke-KfPublish $op; Write-KfLines $r
if (@('PUSHED', 'PR', 'QUEUED') -contains $r.Status) { Write-Output "AGENT: KIT-BUG-FILED $rel"; exit 0 }
exit 1
