<#
.SYNOPSIS
  Log a KB gap: something the agent had to find on its own that the knowledge base should have covered.
.DESCRIPTION
  1.1.46. The agent runs this by itself (no asking, no explaining) whenever it had to look something up that kb\ did
  not answer: a DB query, a rule export, a web or docs search, or asking the dev. One file per gap in the synced
  Enterprise Case Documents library: <library>\<kitFeedbackFolder, default 'CaseCrusadersSystems\CEBS Agent Kit'>\KB Gaps\
  <yyyy-MM-dd-HHmm>_<TEAM>_<initials>_<slug>.md (front matter: type, status, date, team, initials, kitVersion, topic).
  Dedupe: an OPEN gap with the same topic (library or queue) -> AGENT: KB-GAP-DUPLICATE, nothing written.
  Library not synced -> written to local\kit-feedback-queue\KB Gaps\ + AGENT: SETUP-SHAREPOINT-SYNC (folder not found: SETUP-KIT-FEEDBACK-FOLDER); Kit-Health and the
  daily run move it over (Show-KitFeedback.ps1 -Health). Secrets are stripped; record WHERE the answer is (rule,
  table or doc title), never data values or credentials.
.EXAMPLE
  .\tools\Log-KbGap.ps1 -Topic 'Where OverallSLA is calculated' -LookedUp 'Which Declare Expression sets OverallSLA' -FoundIn 'Rule-Declare-Expressions OverallSLA on FedEx-EBS-Work (pr4_rule_vw)' -Suggest 'KB-04 SLA calculation'
  .\tools\Log-KbGap.ps1 -List
  .\tools\Log-KbGap.ps1 -Resolve 2026-12-04-1410_PP_MP_where-overallsla-is-calculated.md -Note 'Added to KB-04'
#>
param(
    [string]$Topic,
    [string]$LookedUp,
    [string]$FoundIn,
    [string]$Suggest,
    [ValidateSet('', 'db-query', 'rule-export', 'web-search', 'docs', 'asked-dev', 'other')][string]$Source = '',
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
    $es = @(Get-KfEntries 'gap' -IncludeQueue | Where-Object { $All -or $_['status'] -ne 'resolved' })
    if (-not $es.Count) { Write-Output '[Kit] No open KB gaps.'; exit 0 }
    foreach ($e in $es) { Write-Output ("{0} | {1} | {2} {3} | {4} | {5}" -f $e['status'], $e['date'], $e['team'], $e['initials'], $e['topic'], ($e.Name + $(if ($e.Location -eq 'queue') { ' (queued)' } else { '' }))) }
    exit 0
}

if ($Resolve) {
    $e = Find-KfEntry 'gap' $Resolve
    if ($null -eq $e) { Write-Output "AGENT: KB-GAP-NOT-FOUND"; Write-Output "[Kit] No KB gap file matches '$Resolve'. List them: .\tools\Log-KbGap.ps1 -List"; if ((Resolve-KfBase).State -ne 'ok') { Write-KfNotSynced }; exit 1 }
    if ($e.Contains('Ambiguous')) { Write-Output 'AGENT: KB-GAP-AMBIGUOUS'; $e.Ambiguous | ForEach-Object { Write-Output "  $_" }; exit 1 }
    if ($e['status'] -eq 'resolved') { Write-Output "AGENT: KB-GAP-ALREADY-RESOLVED $($e.Name)"; exit 0 }
    Set-KfResolved $e (ConvertTo-KfOneLine $Note 300) (Get-KfInitials $Initials)
    Write-Output "AGENT: KB-GAP-RESOLVED $($e.Name)"
    exit 0
}

$t = ConvertTo-KfOneLine $Topic 120
$lu = ConvertTo-KfOneLine $LookedUp 600
if (-not $t -or -not $lu) { Write-Output 'AGENT: KB-GAP-INPUT'; Write-Output '[Kit] -Topic and -LookedUp are required (plus -FoundIn and -Suggest when known).'; exit 2 }
$key = Get-KfKey $t
$dup = @(Get-KfEntries 'gap' -IncludeQueue | Where-Object { $_['status'] -ne 'resolved' -and (Get-KfKey $_['topic']) -eq $key })
if ($dup.Count) { Write-Output "AGENT: KB-GAP-DUPLICATE $($dup[0].Name)"; Write-Output '[Kit] Already logged as an open gap; nothing written.'; exit 0 }

$fm = [ordered]@{
    type = 'kb-gap'; status = 'open'; date = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm'); team = (Get-KfTeam)
    initials = (Get-KfInitials $Initials); kitVersion = (Get-KfKitVersion); topic = $t
}
if ($Source) { $fm['source'] = $Source }
if ($Item) { $fm['item'] = (ConvertTo-KfOneLine $Item 40) }
$fi = ConvertTo-KfOneLine $FoundIn 600; if (-not $fi) { $fi = '(not found yet)' }
$sg = ConvertTo-KfOneLine $Suggest 300; if (-not $sg) { $sg = '(none given)' }
$body = "# KB gap: $t`n`n## What the agent had to look up`n`n$lu`n`n## Where the answer was found`n`n$fi`n`n## Suggested KB section`n`n$sg`n"
if ($DryRun) { Write-Output '[Kit] Dry run - would write:'; Write-Output (Format-KfFile $fm $body); exit 0 }
$w = Write-KfNew 'gap' $t $fm $body
if ($w.Queued) { Write-Output "AGENT: KB-GAP-QUEUED $($w.Name)"; Write-KfNotSynced }
else { Write-Output "AGENT: KB-GAP-LOGGED $($w.Name)" }
exit 0
