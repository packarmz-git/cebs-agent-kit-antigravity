<#
.SYNOPSIS
  Summarize open KB gaps and kit bug reports (for the kit owner), or print the counts for Kit-Health.
.DESCRIPTION
  1.1.46. Reads the one-file-per-entry folders in the synced Enterprise Case Documents library
  (<library>\<kitFeedbackFolder, default 'CaseCrusadersSystems\CEBS Agent Kit'>\KB Gaps and \Bug Reports) plus this PC's local queue.
  Default: a summary of OPEN items grouped by KB doc / tool, newest first, with each file name (for -Resolve).
  -All includes resolved items. -Team <CODE> filters. -Health (Kit-Health and the daily run): first moves queued
  entries into the library when it is synced, then prints one line of counts (and AGENT: SETUP-SHAREPOINT-SYNC or SETUP-KIT-FEEDBACK-FOLDER when
  entries are waiting because the library is not synced).
.EXAMPLE
  .\tools\Show-KitFeedback.ps1
  .\tools\Show-KitFeedback.ps1 -All -Team PP
  .\tools\Show-KitFeedback.ps1 -Health
#>
param([switch]$Health, [switch]$All, [string]$Team)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
. "$PSScriptRoot\_KitFeedback.ps1"

$fl = $null
if ($Health) { $fl = Invoke-KfFlush -Quiet }
$kfb = Resolve-KfBase; $synced = ($kfb.State -eq 'ok')
$gaps = @(Get-KfEntries 'gap' -IncludeQueue)
$bugs = @(Get-KfEntries 'bug' -IncludeQueue)
if ($Team) { $tc = $Team.Trim().ToUpperInvariant(); $gaps = @($gaps | Where-Object { $_['team'] -eq $tc }); $bugs = @($bugs | Where-Object { $_['team'] -eq $tc }) }
$og = @($gaps | Where-Object { $_['status'] -ne 'resolved' }); $ob = @($bugs | Where-Object { $_['status'] -ne 'resolved' })
$qd = @($gaps + $bugs | Where-Object { $_.Location -eq 'queue' }).Count

if ($Health) {
    $line = "[Feedback] Open KB gaps: $($og.Count); open kit bug reports: $($ob.Count)"
    if ($fl -and $fl.Moved) { $line += "; moved $($fl.Moved) queued entr$(if ($fl.Moved -eq 1) { 'y' } else { 'ies' }) to the library" }
    if ($qd) { $line += "; $qd waiting in local\kit-feedback-queue" }
    if (-not $synced) { $line += ' (library folder not reachable: counts are this PC only)' }
    Write-Output ($line + '. Details: .\tools\Show-KitFeedback.ps1')
    if ($qd -and -not $synced) { Write-KfNotSynced }
    exit 0
}

if (-not $synced) { Write-Output '[Kit] The feedback folder in the Enterprise Case Documents library is not reachable on this PC; showing this PC''s queue only.'; Write-KfNotSynced }
else { Write-Output ("[Kit] Feedback folder: " + $kfb.Path) }
$sg = @($(if ($All) { $gaps } else { $og })); $sb = @($(if ($All) { $bugs } else { $ob }))
Write-Output ''
Write-Output ("KB GAPS ($(if ($All) { 'all' } else { 'open' })): $($sg.Count) of $($gaps.Count)")
foreach ($grp in @($sg | Group-Object { $s = [string]$_['Body']; $m = [regex]::Match($s, '(?i)\bKB-?\s?(\d{2})\b'); if ($m.Success) { 'KB-' + $m.Groups[1].Value } else { '(no KB doc named)' } } | Sort-Object Name)) {
    Write-Output ("  " + $grp.Name + " (" + $grp.Count + ")")
    foreach ($e in @($grp.Group | Sort-Object { $_['date'] } -Descending)) { Write-Output ("    - [{0}] {1} {2} {3}: {4} -> {5}" -f $e['status'], $e['date'], $e['team'], $e['initials'], $e['topic'], $e.Name) }
}
Write-Output ''
Write-Output ("KIT BUGS ($(if ($All) { 'all' } else { 'open' })): $($sb.Count) of $($bugs.Count)")
foreach ($grp in @($sb | Group-Object { [string]$_['tool'] } | Sort-Object Count -Descending)) {
    Write-Output ("  " + $grp.Name + " (" + $grp.Count + ")")
    foreach ($e in @($grp.Group | Sort-Object { $_['date'] } -Descending)) { Write-Output ("    - [{0}] {1} {2} {3} kit {4}: {5} -> {6}" -f $e['status'], $e['date'], $e['team'], $e['initials'], $e['kitVersion'], $e['title'], $e.Name) }
}
Write-Output ''
Write-Output 'Resolve: .\tools\Log-KbGap.ps1 -Resolve <file> -Note "..." | .\tools\Report-KitBug.ps1 -Resolve <file> -Note "..."'
exit 0
