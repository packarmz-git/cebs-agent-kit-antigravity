<#
.SYNOPSIS
  Summarize open KB gaps (with their proposed KB targets) and kit bug reports for the kit owner, or publish queued
  entries and print the counts for Kit-Health / the daily update.
.DESCRIPTION
  1.1.47. Reads kb/gaps/*.md and kit-bugs/*.md in this clone (pull first: /update-kit or the daily update) plus this
  PC's queue (local\kit-feedback-queue\). Default: open gaps grouped by KB target (file and section) with topic,
  date, team, initials and file name; open bugs grouped by tool. -All includes resolved items, -Team <CODE> filters.
  -Health: imports any 1.1.46 entries once (local queue / SharePoint folder), publishes queued operations through
  the repo (AGENT: KIT-REPO-ACCESS on 403 / 404), then prints one line of counts.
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
if ($Health) { $fl = Invoke-KfFlush -Quiet; foreach ($l in @($fl.Lines)) { Write-Output $l } }
$gaps = @(Get-KfEntries 'gap')
$bugs = @(Get-KfEntries 'bug')
if ($Team) { $tc = $Team.Trim().ToUpperInvariant(); $gaps = @($gaps | Where-Object { $_['team'] -eq $tc }); $bugs = @($bugs | Where-Object { $_['team'] -eq $tc }) }
$og = @($gaps | Where-Object { $_['status'] -ne 'resolved' }); $ob = @($bugs | Where-Object { $_['status'] -ne 'resolved' })
$qd = @(Get-KfQueuedOps).Count

if ($Health) {
    $line = "[Feedback] Open KB gaps: $($og.Count); open kit bug reports: $($ob.Count)"
    if ($fl -and $fl.Done) { $line += "; published $($fl.Done) queued entr$(if ($fl.Done -eq 1) { 'y' } else { 'ies' })" }
    if ($qd) { $line += "; $qd waiting in local\kit-feedback-queue (published on the next run)" }
    Write-Output ($line + '. Details: .\tools\Show-KitFeedback.ps1')
    exit 0
}

$sg = @($(if ($All) { $gaps } else { $og })); $sb = @($(if ($All) { $bugs } else { $ob }))
Write-Output ("KB GAPS ($(if ($All) { 'all' } else { 'open' })): $($sg.Count) of $($gaps.Count) - grouped by proposed KB target")
foreach ($grp in @($sg | Group-Object { $k = [string]$_['kbTarget']; if (-not $k) { $m0 = [regex]::Match([string]$_['Body'], '(?m)^## Suggested KB section\s*\n\s*\n(.+)$'); if ($m0.Success -and $m0.Groups[1].Value -notmatch '^\(none') { $k = $m0.Groups[1].Value.Trim() + ' (1.1.46 suggestion)' } }; if (-not $k) { $m = [regex]::Match([string]$_['Body'], '(?i)\bKB-?\s?(\d{2})\b'); $k = $(if ($m.Success) { 'KB-' + $m.Groups[1].Value } else { '(no KB target)' }) }; $k } | Sort-Object Name)) {
    Write-Output ("  " + $grp.Name + " (" + $grp.Count + ")")
    foreach ($e in @($grp.Group | Sort-Object { $_['date'] } -Descending)) {
        $upd = ([regex]::Matches([string]$e['Body'], '(?m)^## Update ')).Count
        Write-Output ("    - [{0}] {1} {2} {3}: {4}{5}{6} -> {7}" -f $e['status'], $e['date'], $e['team'], $e['initials'], $e['topic'], $(if ($e['env']) { " (env $($e['env']))" } else { '' }), $(if ($upd) { " +$upd update(s)" } else { '' }), ($e['Rel'] + $(if ($e['Location'] -eq 'queue') { ' (queued)' } else { '' })))
    }
}
Write-Output ''
Write-Output ("KIT BUGS ($(if ($All) { 'all' } else { 'open' })): $($sb.Count) of $($bugs.Count)")
foreach ($grp in @($sb | Group-Object { [string]$_['tool'] } | Sort-Object Count -Descending)) {
    Write-Output ("  " + $grp.Name + " (" + $grp.Count + ")")
    foreach ($e in @($grp.Group | Sort-Object { $_['date'] } -Descending)) { Write-Output ("    - [{0}] {1} {2} {3} kit {4}: {5} -> {6}" -f $e['status'], $e['date'], $e['team'], $e['initials'], $e['kitVersion'], $e['title'], ($e['Rel'] + $(if ($e['Location'] -eq 'queue') { ' (queued)' } else { '' }))) }
}
if ($qd) { Write-Output ''; Write-Output "$qd operation(s) wait in local\kit-feedback-queue (publish: .\tools\Show-KitFeedback.ps1 -Health)." }
Write-Output ''
Write-Output 'Resolve: .\tools\Log-KbGap.ps1 -Resolve <file> -KbCommit <sha> -KbFile "<KB file, section>" | .\tools\Report-KitBug.ps1 -Resolve <file> -FixCommit <sha> -Note "..."'
exit 0
