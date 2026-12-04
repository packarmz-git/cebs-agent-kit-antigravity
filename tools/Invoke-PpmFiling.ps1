<#
.SYNOPSIS
  Automatic PPM filing: file whatever PPM docs, release workbook rows and story log entries are due for one item or all items.
.DESCRIPTION
  Filing is part of done and the agent does it without being asked (1.1.45). tools\Pipeline.ps1 runs this logic on its own
  at phase transitions; Kit-Health and the daily run call it with -All. For each story/defect in this kit:
    - Complete stage: once development or testing is complete (or the item is at sign-off / merged), and the human code review
      (PPM\CodeReview), the test case file (PPM\TestCases) and, when the story is flagged manual steps = yes, the manual steps
      (ManualSteps) exist -> File-PpmDocs.ps1 -Stage Complete -Auto (docs + release workbook row + story log).
    - L6 stage: when L6 results appear in PPM\L6-Attestation (normally after the L6 deploy) -> File-PpmDocs.ps1 -Stage L6 -Auto.
    - Pending retries: a locked workbook or a failed story-log push is retried here, never handed to the dev.
  Values the kit cannot derive (PI, initials, release month) are asked ONCE: the output names them; ask the dev that one short
  question and re-run with the answer (-Pi / -Reviewer / -Dev / -Release). They are remembered in <item>\ppm-filing.json.
  Never ask the dev "should I file the docs?".
  -Defer Complete|L6 -UserOk -Note "user: .." records the dev's explicit "not now" (Signoff / Merged then stop waiting for it);
  -Undefer removes it. -Check reports only.
.EXAMPLE
  .\tools\Invoke-PpmFiling.ps1 -All
  .\tools\Invoke-PpmFiling.ps1 -Id B-123456 -Pi 'CY25 PI 05' -Reviewer JC
  .\tools\Invoke-PpmFiling.ps1 -Id B-123456 -Defer Complete -UserOk -Note "user: CR comes next week 10:05"
#>
[CmdletBinding()]
param(
    [string]$Id,
    [switch]$All,
    [switch]$Check,
    [string]$Pi,
    [string]$Release,
    [string]$Dev,
    [string]$Reviewer,
    [string]$Title,
    [string]$ReleaseFolder,
    [switch]$CreateRelease,
    [switch]$CreatePi,
    [ValidateSet('', 'Complete', 'L6')][string]$Defer = '',
    [ValidateSet('', 'Complete', 'L6')][string]$Undefer = '',
    [switch]$UserOk,
    [string]$Note,
    [switch]$Quiet
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
. "$PSScriptRoot\_Ppm.ps1"
. "$PSScriptRoot\_PpmAuto.ps1"

if (-not $Id -and -not $All) { $All = $true }
if ($Defer -or $Undefer) {
    if (-not $Id) { throw '-Defer / -Undefer need -Id.' }
    if (-not (Find-ItemDir $Id)) { throw "No work item folder for $Id." }
    $rec = Read-PpmFiling $Id
    if ($Defer) {
        if (-not $UserOk -or -not $Note) { throw 'REFUSED: deferring PPM filing is the dev''s call. Only when the dev explicitly says so: re-run with -UserOk -Note "user: defer <why> <time>". Do not offer it as a question.' }
        $rec['deferred'][$Defer.ToLowerInvariant()] = ((Hide-Secrets $Note) + ' (' + (Get-Date).ToString('yyyy-MM-dd HH:mm') + ')')
        Write-PpmFiling $Id $rec
        Add-ItemJournal $Id 'user' 'ppm' ("PPM filing ($Defer) deferred: $Note")
        Write-Output "[PPM] $Id $Defer filing deferred: $Note. The kit stops waiting for it; -Undefer $Defer to resume."
    } else {
        $k = $Undefer.ToLowerInvariant(); if ($rec['deferred'].ContainsKey($k)) { $rec['deferred'].Remove($k) }
        Write-PpmFiling $Id $rec
        Add-ItemJournal $Id 'tool' 'ppm' ("PPM filing ($Undefer) no longer deferred")
        Write-Output "[PPM] $Id $Undefer filing no longer deferred."
    }
    exit 0
}

$ids = @()
if ($Id) { $ids = @($Id) }
else { $ids = @(Get-AllItemDirs | ForEach-Object { $_.id } | Select-Object -Unique) }

$extra = @{}
foreach ($k in @('Pi', 'Release', 'Dev', 'Reviewer', 'Title', 'ReleaseFolder')) { $v = Get-Variable -Name $k -ValueOnly; if ($v) { $extra[$k] = $v } }
if ($CreateRelease) { $extra['CreateRelease'] = $true }
if ($CreatePi) { $extra['CreatePi'] = $true }

$teamOk = $false
$tf = Get-RecordedPpmFolder
if ($tf -and (Test-Path -LiteralPath $tf -PathType Container) -and (Get-PpmRoot $tf)) { $teamOk = $true }
if (-not (Test-PpmAutoOn)) { if (-not $Quiet) { Write-Output '[PPM] Automatic filing is off (config.ppmAutoFile = false). Use /file-ppm-docs.' }; exit 0 }

$filed = @(); $due = @(); $asks = @(); $setupNeeded = $false
foreach ($i in $ids) {
    $s = $null
    try { $s = Get-PpmFilingState $i } catch { Write-Output "[PPM] $i - could not read its state: $($_.Exception.Message)"; continue }
    if (-not $s.Applies) { continue }
    $work = (($s.CompleteDue -and $s.CompleteReady) -or $s.L6Due -or @($s.Pending).Count)
    if ($Check -or -not $work -or -not $teamOk) {
        if ($work -and -not $teamOk) { $setupNeeded = $true }
        $ln = @(Get-PpmFilingLines $s)
        if ($ln.Count) { $due += $i; foreach ($l in $ln) { Write-Output "  $l" } }
        continue
    }
    $r = Invoke-ItemPpmFiling -Id $i -Extra $extra -ToolsDir $PSScriptRoot
    foreach ($l in $r.Lines) { if (-not $Quiet -or $l -notmatch '^(\[PPM\] (Story [BD]-|Release folder|Note:|RELEASE ROW)|Story log row|Pushed team/|AGENT: STORY-LOG-(PUSHED|UNCHANGED))') { Write-Output "  $l" } }
    if ($r.Asked) { $asks += $i }
    if ($r.Filed.Count) { $filed += ("$i (" + ($r.Filed -join ', ') + ')') }
    $after = @(Get-PpmFilingLines $r.State)
    if ($after.Count) { $due += $i; foreach ($l in $after) { Write-Output "  $l" } }
}
if ($setupNeeded) { Write-Output 'AGENT: SETUP-TEAM-PPM-FOLDER'; Write-Output '[PPM] PPM docs are due but the team SharePoint folder is not set up on this PC: run .\tools\Show-TeamPpmFolder.ps1 with the dev, then the kit files them on its own.' }
if ($asks.Count) { Write-Output ('[PPM] Needs ONE short answer from the dev for: ' + (($asks | Select-Object -Unique) -join ', ') + ' (only the value named above). Then re-run .\tools\Invoke-PpmFiling.ps1 -Id <ID> with it. Never ask whether to file.') }
if ($filed.Count) { Write-Output ('[PPM] Filed automatically: ' + ($filed -join '; ')) }
elseif (-not $due.Count) { Write-Output '[PPM] Nothing due: every item that reached done has its PPM docs filed.' }
exit 0
