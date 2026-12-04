<#
.SYNOPSIS
  Shared stage state of a work item: work\<ID>\pipeline.md (created by Memory.ps1 New-WorkItem).
.DESCRIPTION
  There is NO starting-gun command. The conversation the user talks to coordinates the story: it runs "Next",
  does each stage in this conversation (load the matching skill from docs\CONTEXT-MAP.md), ends each
  stage with a short result (DONE | ASK | BLOCKED | NEXT), and loops until BLOCKED, a hard stop or DONE. This script records
  and checks state (with file locks) so any conversation can resume the story.
  Stages                         Entry                                   Exit gate (checked by "Check")
  1 intake                       ID given; V1 token ok (Test-V1Auth)      README.md + ac\ac.md with >= 1 AC
  2 testcases                    intake done (runs in PARALLEL with 3)   test-cases\*.csv with >= 1 case; every AC id referenced
  3 spec                         intake done                             architecture\spec.md: >= 300 chars, a toggle, >= 1 Rule- line;
                                                                         (designGate) architecture\pega-notes.md + rules-inventory.md
                                                                         (Rule|Class|Type|Status|Evidence; existing/modify need evidence)
  4 plan                         testcases + spec done                   dev\plan.md; (designGate) dev\design-plan.md with a closed
                                                                         gap checklist; dev\tasks.md >= 1 task, every task has rules,
                                                                         no rule in two tasks; dev\rule-list.txt valid
  5 build      (pegadevlead + pegadev)  plan done                        all tasks done; no locks left for the item;
                                                                         journal has >= 1 change entry; latest exports\RuleExports_* has a
                                                                         review (*.facts.json): 0 NOT FOUND, nothing checked out, every
                                                                         rule-list rule present, task rules saved after build start
                                                                         (dry run: dev\dryrun-*.md instead of export + saves)
  6 review           build done                              "Review -Result approved" (revise -> back to build for that dev;
                                                                         max config.pipelineMaxReviewRounds (3) rounds, then BLOCKED for the user;
                                                                         approval needs the exact ruleset version)
  7 testdata           review approved (code built + deployed) test-data\test-data-spec.md (no TEMPLATE marker, names a test case)
                                                                         - the user sets the data up by hand (config.pipelineTestDataStage)
  8 signoff    (USER, optional)  testdata done; config.pipelineQaSignoff user said OK in chat -> "Signoff" (skipped when the flag is false)
  9 qaexec                   review + testdata (+ signoff)           test-cases\results.md: every case has Pass/Fail/Blocked, an
                                                                         Evidence file that exists, and every Fail a defect ID
  Flow overrides (1.1.9, user only): "Override -Rule <order|decisions|research|design-gaps|dev-ready|exact-version|testdata> -UserOk -Note ..."
  records the user's "override: skip X" in the journal; hard stops are never overridable.
  Breakpoint (1.1.9): "Pause -Note <next step> [-Questions ..] [-Baton <role>]" writes a checkpoint and stops the loop; "Resume" reads it.
  Limits (1.1.16 measure lack of progress): Hop BLOCKS after pipelineNoProgressHops (3) hops to the same agent with no state
  change (same item files + stage states); pipelineMaxHops (100) is only a backstop. Gate retries count the SAME failure
  (pipelineGateRetries): a different reason starts again at 1. pipelineMaxDefectCycles (Reopen) -> BLOCKED for the user.
  Tracks (1.1.16 proportional workflow): "Track -Track small -Note .." = small change: spec, plan and testdata are skipped
  (dev, review, required test cases + QA run stay); "-Track full" restores them. A question needs no pipeline.
  Review approval is bound to the export content hash ("- Approved export: <folder> sha256:<hash>"); a newer or changed
  export invalidates it (review back to todo). QA: the qaexec gate = execution complete; ACCEPTANCE is passed only when no
  Fail/Blocked case is open - "AcceptException -Case TC3 -UserOk -Note .." records the user's accepted exception.
  Merged / deployed refuse while acceptance is open.
  Set and -Force are admin only (user's own terminal: $env:CEBS_ADMIN='1') and journaled FORCED.
  Statuses: todo | running | done | failed | blocked | skipped.   Gate: pass | fail | -
  The file is the single source of truth: any agent can resume with "Next".
.EXAMPLE
  .\tools\Pipeline.ps1 Init -Id B-1234567
  .\tools\Pipeline.ps1 Next   -Id B-1234567
  .\tools\Pipeline.ps1 Start  -Id B-1234567 -Stage spec -Agent architect
  .\tools\Pipeline.ps1 Check  -Id B-1234567 -Stage spec
  .\tools\Pipeline.ps1 Review -Id B-1234567 -Result revise -Dev pegadev -Findings reviews\review_x.md [-Tasks T2,T3]
  .\tools\Pipeline.ps1 Review -Id B-1234567 -Result approved -Findings reviews\review_y.md
  .\tools\Pipeline.ps1 Signoff -Id B-1234567 -Note "user OK in chat 14:05"
  .\tools\Pipeline.ps1 Hop -Id B-1234567 -Agent qa -Note "testcases"
  .\tools\Pipeline.ps1 Heartbeat -Id B-1234567 -Stage build
  .\tools\Pipeline.ps1 Reopen -Id B-1234567 -Note "D-7654321 TC3 fails"
  .\tools\Pipeline.ps1 Status -Id B-1234567
  .\tools\Pipeline.ps1 Track -Id B-1234567 -Track small -Note "one rule, user: small change"
  .\tools\Pipeline.ps1 AcceptException -Id B-1234567 -Case TC3 -UserOk -Note "user: accept TC3 (D-7654321 next release) 14:05"
  .\tools\Pipeline.ps1 Override -Id B-1234567 -Rule design-gaps -UserOk -Note "user: override: skip design-gaps 14:05"
  .\tools\Pipeline.ps1 Pause -Id B-1234567 -Agent businesslead -Note "next: Dev Lead design plan" -Questions "toggle name?" -Baton pegadevlead
  .\tools\Pipeline.ps1 Resume -Id B-1234567 -Agent businesslead
  Phase tracker (stories/defects; <item>\status.json + dashboard\items\<ID>.md; stages tick it automatically):
  .\tools\Pipeline.ps1 Phase -Id B-1234567                      (show)
  .\tools\Pipeline.ps1 Phase -Id B-1234567 -Set analyzed.archspec [-Status done] [-Note "..."] [-Agent architect]
  .\tools\Pipeline.ps1 Phase -Id B-1234567 -Set merged -UserOk -Note "user OK in chat 14:05"   (merged/deployed: the user's OK only)
  Decisions (user-confirmed, allowed for agents; the feature RSV + targetReleaseDate are required before plan/build):
  .\tools\Pipeline.ps1 Set -Id B-1234567 -RulesetVersion 03-59 -TargetRelease 2026-12-15 -ReleaseName "Dec Release" -Note "user confirmed 14:05"
    feature RSV = MAJOR-MINOR for ALL rulesets: 03-59 (bare) or RuleSet:03-59. For each ruleset the story touches, use the next
    available patch under that RSV (e.g. EBSFW:03-59-xx). 03-59-50 = next available at or after 03-59-50. The Dev Lead resolves
    the exact version at code review: Set -RulesetVersion EBSFW:03-59-05 (inside the feature RSV; product version = 03.59.05).
    more: -ManualSteps yes|no -ProductVersion 03.59.05 (must equal the exact ruleset version) -PpmNumber 123456 -Octane <id> -DependentProduct "No|Yes - <what>"
          -SystemDependency "No|Yes - <what>" -Developer "<name>" -TestedBy "<name>" -Description "<text>"
  Release table (work\<Team>\Releases\<yyyy-MM-dd>_<name>\release-table.html/.csv/.json; automatic after Testing complete + L6 attestation):
  .\tools\Pipeline.ps1 ReleaseRow -Id B-1234567
  Phases: v1info, analyzed (.business .qacases .archspec), devstarted, devcomplete, testdata, teststarted, testcomplete, merged, deployed
  Status: not-started | in-progress | done | blocked
#>
param(
    [Parameter(Position = 0)][ValidateSet('Init', 'Status', 'Next', 'Start', 'Check', 'Set', 'Review', 'Signoff', 'Block', 'Hop', 'Heartbeat', 'Reopen', 'Phase', 'ReleaseRow', 'Override', 'Pause', 'Resume', 'Track', 'AcceptException')][string]$Command = 'Status',
    [string]$Id, [string]$Stage, [string]$Status, [string]$Gate = '-', [string]$Note = '', [string]$Agent = '',
    [ValidateSet('', 'approved', 'revise')][string]$Result = '', [string]$Dev, [string]$Findings, [string]$Tasks, [switch]$Force,
    [Alias('Phase')][string]$Set, [switch]$UserOk,
    [string]$RulesetVersion, [Alias('TargetReleaseDate')][string]$TargetRelease, [string]$ManualSteps,
    [string]$ReleaseName, [string]$ProductVersion, [string]$PpmNumber, [string]$Octane, [string]$DependentProduct, [string]$SystemDependency,
    [string]$Developer, [string]$TestedBy, [string]$Description,
    [string]$Rule, [switch]$Clear, [string]$Questions, [string]$Baton,
    [ValidateSet('', 'small', 'full')][string]$Track = '', [string]$Case
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig
$READONLY = @('Status', 'Next', 'Phase')
if (-not $Id -and $READONLY -contains $Command) { $Id = Get-CurrentItem $Agent }
if (-not $Id) { throw "$Command needs -Id <ID>." }
[void](Test-ItemId $Id)
if ($Command -ne 'Status') { Assert-NotPaused }
$isAdmin = ($env:CEBS_ADMIN -eq '1')
$decVals = @{}
foreach ($pn in $script:DecisionParams.Keys) { if ($PSBoundParameters.ContainsKey($pn) -and [string]$PSBoundParameters[$pn] -ne '') { $decVals[$script:DecisionParams[$pn]] = [string]$PSBoundParameters[$pn] } }
$isDecision = ($Command -eq 'Set' -and -not $Stage -and -not $Status -and $decVals.Count -gt 0)
if ((($Command -eq 'Set' -and -not $isDecision) -or $Force) -and -not $isAdmin) { throw "REFUSED: '$Command$(if ($Force) { ' -Force' })' is admin only. The user runs it in their own terminal with `$env:CEBS_ADMIN='1'. Agents: fix the gate instead, or Block and ask the user." }
$dir = Get-ItemDir $Id
# 1.1.6: never create work\<ID>\ (flat). The folder exists only after V1.ps1 To-WorkItem / Memory.ps1 New-WorkItem filed it
# under work\<Team>\<PI>\<Kind>\<ID>\ (that is where pipeline.md lives).
if (-not (Find-ItemDir $Id)) {
    $msg = "No work item folder for $Id yet - nothing written. File it first: tools\V1.ps1 To-WorkItem -Number $Id (work\<Team>\<PI>\Stories|Defects|Features\$Id\)."
    if ($Command -eq 'Status' -or $Command -eq 'Next') { Write-Output $msg; exit 4 }
    throw $msg
}
$pf = Join-Path $dir 'pipeline.md'
if ((Find-ItemDir $Id) -and (Test-PhaseItem $Id)) { Initialize-PpmFolders $dir }
# 1.1.45: PPM filing is part of done - the kit files the docs, the release workbook row and the story log entry on its own
. "$PSScriptRoot\_Ppm.ps1"
. "$PSScriptRoot\_PpmAuto.ps1"
function Invoke-PipePpm {
    # Files what is due (no prompt, no "should I file?"). Writes its lines; the state afterwards is in $script:PpmState ($null = n/a).
    $script:PpmState = $null
    if (-not (Test-PhaseItem $Id) -or -not (Test-PpmAutoOn)) { return }
    $s0 = Get-PpmFilingState $Id
    if (-not $s0.Applies) { return }
    $script:PpmState = $s0
    $work = (($s0.CompleteDue -and $s0.CompleteReady) -or $s0.L6Due -or @($s0.Pending).Count)
    if (-not $work) { return }
    $tf = Get-RecordedPpmFolder
    if (-not ($tf -and (Test-Path -LiteralPath $tf -PathType Container) -and (Get-PpmRoot $tf))) {
        Write-Output '  AGENT: SETUP-TEAM-PPM-FOLDER - PPM docs are due but the team SharePoint folder is not set up on this PC: run .\tools\Show-TeamPpmFolder.ps1 with the dev; the kit then files them on its own.'
        return
    }
    Write-Output "[PPM] filing $Id automatically (part of done; no need to ask)"
    $r = Invoke-ItemPpmFiling -Id $Id -ToolsDir $PSScriptRoot
    foreach ($l in $r.Lines) { Write-Output "  $l" }
    if ($r.Asked) { Write-Output "  PPM: ask the dev ONE short question for only the value named above, then run tools\Invoke-PpmFiling.ps1 -Id $Id -<Value> <answer> (never ask whether to file)." }
    $script:PpmState = $r.State
}
function Get-PpmBlockText($s) {
    $why = @(Get-PpmFilingLines $s | Where-Object { $_ -like 'PPM FILING due:*' }) -join ' '
    return "REFUSED: PPM FILING due for $Id - filing the PPM docs is part of done and comes first. $why"
}
# context-only siblings (filed with their feature) get no pipeline run until someone asks for them
if (-not (Test-Path -LiteralPath $pf) -and @('Init', 'Status', 'Phase', 'Set') -notcontains $Command -and (Get-ItemRole $Id) -eq 'context') {
    Write-Output "CONTEXT ONLY: $Id was filed as feature context (a sibling of the requested item) - no pipeline run until the user asks for it. To start it: tools\V1.ps1 To-WorkItem -Number $Id"
    if ($Command -eq 'Next') { exit 0 }; exit 4
}
function Show-Decisions([string]$id) {
    $dec = Read-ItemDecisions $id; $df = Get-DecisionDefaults $id
    Write-Output "[Pipeline] Decisions - $id"
    foreach ($k in $script:DecisionKeys.Keys) {
        $v = $dec[$k].value; $hint = ''
        if (-not $v) { $v = $(if ($script:DecisionRequired -contains $k) { 'MISSING (required before plan/build)' } else { '(not set)' }); if ($df.Contains($k) -and $df[$k]) { $hint = "  default to offer: $($df[$k]) [$($df[$k + 'Source'])]" } }
        else { $hint = "  ($($dec[$k].updated) $($dec[$k].by): $($dec[$k].note))"; if ($k -eq 'rulesetVersion') { $hint += "  - $(Get-RulesetVersionHint $v)" } }
        Write-Output ("  {0,-22} {1}{2}" -f $script:DecisionKeys[$k], $v, $hint)
    }
    Write-Output "[Pipeline] PPM checklist - $id"
    foreach ($r in @(Get-PpmStatus $id)) { $mk = 'missing'; if ($r.ok) { $mk = "ok ($($r.files) file(s))" } elseif ($r.need -like 'n/a*') { $mk = 'n/a' }; Write-Output ("  {0,-20} {1,-26} for {2,-18} {3}" -f $r.key, $r.label, $r.need, $mk) }
    $fl = Get-ItemFlagLine $id; if ($fl) { Write-Output "  $fl" }
    $g = Get-ReleaseRow $id; if ($g.missing.Count) { Write-Output "  Release table still needs: $($g.missing -join ', ')" }
}
if ($isDecision) {
    if (-not (Find-ItemDir $Id)) { throw "No work item folder for $Id." }
    $who = 'user'; if ($Agent) { $who = Resolve-AgentKey $Agent }
    [void](Set-ItemDecision -Id $Id -Values $decVals -Agent $who -Note $Note -UserOk:$UserOk)
    Show-Decisions $Id
    if (Test-ReleaseRowPresent $Id) { $rr = Update-ReleaseRow -Id $Id -Agent $who; Write-Output "[Release] row refreshed: $($rr.dir)"; if ($rr.moved.Count) { Write-Output "[Release] removed from: $($rr.moved -join ', ')" }; if ($rr.warn) { Write-Output "  $($rr.warn)" } }
    exit 0
}
if ($Command -eq 'ReleaseRow') {
    if (-not (Find-ItemDir $Id)) { throw "No work item folder for $Id." }
    $who = ''; if ($Agent) { $who = Resolve-AgentKey $Agent }
    $rr = Update-ReleaseRow -Id $Id -Agent $who
    if (-not $rr.ok) { Write-Output "[Release] $($rr.warn)"; exit 1 }
    Write-Output "[Release] $(if ($rr.updated) { 'updated' } else { 'added' }) $Id in: $($rr.title)"
    Write-Output "  $(Join-Path $rr.dir 'release-table.html')  (open in a browser, copy, paste into the Outlook email - the kit never sends it)"
    Write-Output "  $(Join-Path $rr.dir 'release-table.csv')"
    if ($rr.moved.Count) { Write-Output "  removed from the old release: $($rr.moved -join ', ')" }
    if ($rr.warn) { Write-Output "  $($rr.warn)" }
    exit 0
}
function Get-AcceptState {
    # 1.1.16: execution complete (qaexec gate) vs acceptance passed vs accepted exception.
    $acc = @(); if (Test-Path -LiteralPath $pf) { $m = [regex]::Match((Read-TextFile $pf), '(?m)^- Accepted exceptions: (.*)$'); if ($m.Success) { $acc = @($m.Groups[1].Value.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne '-' }) } }
    $rf = Join-Path (Join-Path $dir 'test-cases') 'results.md'; $bad = @(); $ran = $false
    if (Test-Path -LiteralPath $rf) {
        foreach ($l in ((Read-TextFile $rf) -split "`r?`n")) {
            if ($l -notmatch '^\|') { continue }
            $c = @($l.Trim().Trim('|').Split('|') | ForEach-Object { $_.Trim() })
            if ($c.Count -lt 2 -or $c[0] -match '^(?i)(TC|-+|:?-+:?)$' -or $c[0] -match '^-') { continue }
            $ran = $true; if ($c[1] -match '^(?i)(fail|blocked)$') { $bad += $c[0] }
        }
    }
    $open = @($bad | Where-Object { $acc -notcontains $_ })
    $txt = $(if (-not $ran) { 'not run' } elseif ($open.Count) { "open ($($open -join ', '))" } elseif ($bad.Count) { "passed with accepted exception(s) ($($bad -join ', '))" } else { 'passed' })
    return @{ ran = $ran; failing = $bad; accepted = $acc; open = $open; text = $txt }
}
if ($Command -eq 'Phase') {
    if (-not (Find-ItemDir $Id)) { throw "No work item folder for $Id." }
    if (-not (Test-PhaseItem $Id)) { throw "$Id is a feature - phases are tracked on its stories/defects (the dashboard shows the feature as a group header with a rollup)." }
    if ($Set) {
        $key = $Set.Trim().ToLowerInvariant()
        $ps = 'done'; if ($Status) { $ps = $Status }
        if ($script:PhaseUserOnly -contains $key) {
            if (-not $UserOk -and -not $isAdmin) { throw "REFUSED: '$key' is a hard stop - only with the user's explicit OK. Ask the user; when they say yes, re-run with -UserOk -Note `"user OK <time>`"." }
            if (-not $Note) { throw "-Note is required for '$key' (who OKed it and when, e.g. `"user OK in chat 14:05`")." }
            if ($ps -eq 'done' -and -not $isAdmin) { $as = Get-AcceptState; if ($as.open.Count) { throw "REFUSED: '$key' while ACCEPTANCE is open ($($as.open -join ', ') Fail/Blocked). Execution complete is not acceptance: fix and retest, or record the user's accepted exception - tools\Pipeline.ps1 AcceptException -Id $Id -Case <TC> -UserOk -Note `"user: ...`"." } }
        }
        if ($key -eq 'phase') { throw 'Pass a phase name to -Set.' }
        $who = 'user'; if ($Agent) { $who = Resolve-AgentKey $Agent }
        if ($key -eq 'merged' -and $ps -eq 'done' -and -not $isAdmin) { Invoke-PipePpm; if ($script:PpmState -and $script:PpmState.Block) { throw (Get-PpmBlockText $script:PpmState) } }
        Set-ItemPhase -Id $Id -Key $key -Status $ps -Agent $who -Note $Note
        Invoke-PipePpm
        if ($script:PpmState) { foreach ($l in @(Get-PpmFilingLines $script:PpmState)) { Write-Output "  $l" } }
    }
    $ph = Read-ItemPhases $Id
    if (-not (Test-Path -LiteralPath (Join-Kit "dashboard\items\$Id.md"))) { Write-ItemPhaseView $Id $ph }
    Write-Output "[Pipeline] Phases - $Id   (view: dashboard\items\$Id.md)"
    foreach ($k in $ph.Keys) { $o = $ph[$k]; $lb = $script:PhaseList[$k]; if ($k -like 'analyzed.*') { $lb = '  - ' + ($lb -replace '^Analyzed: ', '') }; Write-Output ("  {0,-44} {1,-12} {2,-16} {3,-12} {4}" -f $lb, $o.status, $o.updated, $o.agent, $o.note) }
    Show-Decisions $Id
    exit 0
}
function CfgInt([string]$n, [int]$d) { if ($cfg.Contains($n) -and $null -ne $cfg[$n] -and [string]$cfg[$n] -match '^\d+$') { return [int]$cfg[$n] }; return $d }
$maxRounds = CfgInt 'pipelineMaxReviewRounds' 3
$maxHops = CfgInt 'pipelineMaxHops' 100   # 1.1.16: backstop only; the real limit is lack of progress
$noProgHops = CfgInt 'pipelineNoProgressHops' 3
$maxRetries = CfgInt 'pipelineGateRetries' 3
$maxCycles = CfgInt 'pipelineMaxDefectCycles' 2
$staleMin = CfgInt 'staleStageMinutes' 30
$signoffOn = $true; if ($cfg.Contains('pipelineQaSignoff') -and [string]$cfg.pipelineQaSignoff -match '^(?i)(false|0)$') { $signoffOn = $false }
$testdataOn = $true; if ($cfg.Contains('pipelineTestDataStage') -and [string]$cfg.pipelineTestDataStage -match '^(?i)(false|0)$') { $testdataOn = $false }
# 1.1.18 lean: designGate / devReadyGate default false in Get-KitConfig. Boolean $false stringifies to '' in PS - never use [string]$bool -match 'false'.
function Test-CfgOn($cfg, [string]$key, [bool]$defaultOn) {
    if (-not $cfg.Contains($key)) { return $defaultOn }
    $v = $cfg[$key]
    if ($v -is [bool]) { return [bool]$v }
    $s = [string]$v
    if ($s -match '^(?i)(false|0|off)$') { return $false }
    if ($s -match '^(?i)(true|1|on)$') { return $true }
    return $defaultOn
}
$designOn = Test-CfgOn $cfg 'designGate' $false
$devReadyOn = Test-CfgOn $cfg 'devReadyGate' $false
$STAGES = [ordered]@{ intake = 'businesslead'; testcases = 'qa'; spec = 'architect'; plan = 'pegadevlead'; build = 'pegadevlead+pegadev'; review = 'codereview'; testdata = 'testdata'; signoff = 'user'; qaexec = 'qa' }
# 1.1.9: test data comes after the code is built, reviewed and deployed to dev/test (not after analysis).
$NEEDS = @{ intake = @(); testcases = @('intake'); spec = @('intake'); plan = @('testcases', 'spec'); build = @('plan'); review = @('build'); testdata = @('review'); signoff = @('review', 'testdata'); qaexec = @('review', 'testdata', 'signoff') }
$BROWSER_STAGES = @('spec', 'plan', 'build', 'qaexec')

function Read-Pipe {
    $st = [ordered]@{}; $round = 0; $hops = 0; $cycles = 0; $retries = @{}; $rhash = @{}; $bstart = ''; $paused = ''; $ovr = @(); $track = 'full'; $hopst = @{}; $appr = ''; $acc = @()
    foreach ($k in $STAGES.Keys) { $st[$k] = [pscustomobject]@{ stage = $k; agent = $STAGES[$k]; status = 'todo'; gate = '-'; updated = ''; note = '' } }
    $hist = ''
    if (Test-Path -LiteralPath $pf) {
        $txt = Read-TextFile $pf
        $m = [regex]::Match($txt, '(?m)^- Review round: (\d+)'); if ($m.Success) { $round = [int]$m.Groups[1].Value }
        $m = [regex]::Match($txt, '(?m)^- Hops: (\d+)'); if ($m.Success) { $hops = [int]$m.Groups[1].Value }
        $m = [regex]::Match($txt, '(?m)^- Defect cycles: (\d+)'); if ($m.Success) { $cycles = [int]$m.Groups[1].Value }
        $m = [regex]::Match($txt, '(?m)^- Build started: (.+)$'); if ($m.Success) { $bstart = $m.Groups[1].Value.Trim(); if ($bstart -eq '-') { $bstart = '' } }
        $m = [regex]::Match($txt, '(?m)^- Paused: (.+)$'); if ($m.Success) { $paused = $m.Groups[1].Value.Trim(); if ($paused -eq '-') { $paused = '' } }
        $m = [regex]::Match($txt, '(?m)^- Overrides: (.*)$'); if ($m.Success) { $ovr = @($m.Groups[1].Value.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne '-' }) }
        $m = [regex]::Match($txt, '(?m)^- Gate retries: (.*)$'); if ($m.Success) { foreach ($x in $m.Groups[1].Value.Split(',')) { $kv = $x.Trim().Split('='); if ($kv.Count -eq 2 -and $kv[1] -match '^(\d+)(?::([0-9a-f]+))?$') { $retries[$kv[0]] = [int]$Matches[1]; $rhash[$kv[0]] = [string]$Matches[2] } } }
        $m = [regex]::Match($txt, '(?m)^- Track: (small|full)'); if ($m.Success) { $track = $m.Groups[1].Value }
        $m = [regex]::Match($txt, '(?m)^- Hop state: (.*)$'); if ($m.Success) { foreach ($x in $m.Groups[1].Value.Split(',')) { $kv = $x.Trim().Split('='); if ($kv.Count -eq 2 -and $kv[1] -match '^[0-9a-f]+:\d+$') { $hopst[$kv[0]] = $kv[1] } } }
        $m = [regex]::Match($txt, '(?m)^- Approved export: (.+)$'); if ($m.Success) { $appr = $m.Groups[1].Value.Trim(); if ($appr -eq '-') { $appr = '' } }
        $m = [regex]::Match($txt, '(?m)^- Accepted exceptions: (.*)$'); if ($m.Success) { $acc = @($m.Groups[1].Value.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne '-' }) }
        foreach ($l in ($txt -split "`r?`n")) {
            $r = [regex]::Match($l, '^\| \d+ \| ([a-z]+) \| ([^|]*)\| ([^|]*)\| ([^|]*)\| ([^|]*)\| (.*)\|\s*$')
            if ($r.Success -and $st.Contains($r.Groups[1].Value)) {
                $o = $st[$r.Groups[1].Value]; $o.agent = $r.Groups[2].Value.Trim(); $o.status = $r.Groups[3].Value.Trim(); $o.gate = $r.Groups[4].Value.Trim(); $o.updated = $r.Groups[5].Value.Trim(); $o.note = $r.Groups[6].Value.Trim()
            }
        }
        $h = $txt.IndexOf('## History'); if ($h -ge 0) { $hist = $txt.Substring($h) }
        # pipeline.md from before 1.1.9 has no testdata row: an item already past review keeps going without it
        if ($txt -notmatch '(?m)^\| \d+ \| testdata \|' -and $st['testdata'].status -eq 'todo' -and ($st['review'].status -eq 'done' -or @('done', 'running', 'skipped') -contains $st['qaexec'].status)) { $st['testdata'].status = 'skipped'; $st['testdata'].note = 'item was past review before 1.1.9 (no test data stage)' }
    }
    if (-not $hist) { $hist = "## History (append-only)`n" }
    return @{ st = $st; round = $round; hops = $hops; cycles = $cycles; retries = $retries; rhash = $rhash; bstart = $bstart; hist = $hist; paused = $paused; overrides = $ovr; track = $track; hopst = $hopst; approved = $appr; accepted = $acc }
}
function Write-Pipe($p) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("# Pipeline - $Id`n<!-- Shared stage state, written only by tools\Pipeline.ps1 (locked, atomic). The coordinating conversation runs 'Pipeline.ps1 Next -Id $Id' and does the next stage. -->`n`n")
    $rt = (@($p.retries.Keys | Sort-Object | ForEach-Object { "$_=$($p.retries[$_])$(if ($p.rhash -and $p.rhash[$_]) { ':' + $p.rhash[$_] })" }) -join ', ')
    $hst = (@($p.hopst.Keys | Sort-Object | ForEach-Object { "$_=$($p.hopst[$_])" }) -join ', '); if (-not $hst) { $hst = '-' }
    [void]$sb.Append("- Review round: $($p.round) / $maxRounds`n- Hops: $($p.hops) / $maxHops`n- Defect cycles: $($p.cycles) / $maxCycles`n- Gate retries: $rt`n- Build started: $(if ($p.bstart) { $p.bstart } else { '-' })`n- QA sign-off gate (config.pipelineQaSignoff): $(if ($signoffOn) { 'on' } else { 'off' })`n- Overrides: $(if (@($p.overrides).Count) { @($p.overrides) -join ', ' } else { '-' })`n- Paused: $(if ($p.paused) { $p.paused } else { '-' })`n- Track: $($p.track)`n- Hop state: $hst`n- Approved export: $(if ($p.approved) { $p.approved } else { '-' })`n- Accepted exceptions: $(if (@($p.accepted).Count) { @($p.accepted) -join ', ' } else { '-' })`n- Updated: $(Get-NowStamp)`n`n")
    [void]$sb.Append("| # | Stage | Agent | Status | Gate | Updated | Note |`n|---|---|---|---|---|---|---|`n")
    $i = 0
    foreach ($k in $p.st.Keys) { $i++; $o = $p.st[$k]; $nt = ($o.note -replace '\|', '/' -replace '\s+', ' '); [void]$sb.Append("| $i | $k | $($o.agent) | $($o.status) | $($o.gate) | $($o.updated) | $nt |`n") }
    [void]$sb.Append("`n" + $p.hist.TrimEnd() + "`n")
    Write-TextFile $pf $sb.ToString()
}
function Set-St($p, [string]$k, [string]$s, [string]$g, [string]$n, [string]$who) {
    if (-not $p.st.Contains($k)) { throw "Unknown stage '$k'. Stages: $(@($STAGES.Keys) -join ', ')" }
    $o = $p.st[$k]; $o.status = $s; if ($g) { $o.gate = $g }; $o.updated = (Get-Date).ToString('yyyy-MM-dd HH:mm'); if ($n) { $o.note = $n }
    if ($who) { $o.agent = $who }
    $p.hist = $p.hist.TrimEnd() + "`n- $(Get-NowStamp) | $k | $s | gate $($o.gate) | $(($n -replace '\s+', ' '))"
    Add-ItemJournal $Id $(if ($who) { $who } else { 'pipeline' }) 'pipeline' "$k -> $s (gate $($o.gate))$(if ($n) { ': ' + $n })"
    $pa = $who; if (-not $pa) { $pa = ($o.agent -split '\+')[0] }
    try { Sync-PhaseFromStage $Id $k $s $pa $n } catch { Write-Warning "phase tracker not updated: $($_.Exception.Message)" }
}
function Get-ACIds {
    $f = Join-Path (Join-Path $dir 'ac') 'ac.md'
    $ids = @(); if (Test-Path -LiteralPath $f) { foreach ($m in [regex]::Matches((Read-TextFile $f), '(?m)^- \[[ xX~!]\] (AC\d+):')) { $ids += $m.Groups[1].Value } }
    return ,$ids
}
function Test-Gate([string]$k) {
    # returns @(pass:bool, reason)
    switch ($k) {
        'intake' {
            if (-not (Test-Path -LiteralPath (Join-Path $dir 'README.md'))) { return @($false, 'README.md missing (Memory.ps1 New-WorkItem -V1)') }
            $a = Get-ACIds; if ($a.Count -lt 1) { return @($false, 'ac\ac.md has no AC (V1 AC field empty? add with Update-Dashboard -Action AddAC)') }
            return @($true, "$($a.Count) AC") }
        'testcases' {
            $cs = @(Get-ChildItem -LiteralPath (Join-Path $dir 'test-cases') -Filter '*.csv' -File -ErrorAction SilentlyContinue)
            if (-not $cs.Count) { return @($false, 'no test-cases\*.csv') }
            $all = ''; $rows = 0; foreach ($c in $cs) { $t = Read-TextFile $c.FullName; $all += $t; $rows += [Math]::Max(0, @($t -split "`r?`n" | Where-Object { $_.Trim() }).Count - 1) }
            if ($rows -lt 1) { return @($false, 'CSV has no test case rows') }
            $acs = Get-ACIds; $miss = @($acs | Where-Object { $all -notmatch ('\b' + $_ + '\b') })
            if ($miss.Count) { return @($false, "AC without a test case: $($miss -join ', ')") }
            return @($true, "$rows case(s), all AC covered") }
        'spec' {
            $f = Join-Path (Join-Path $dir 'architecture') 'spec.md'
            if (-not (Test-Path -LiteralPath $f)) { return @($false, 'architecture\spec.md missing') }
            $t = Read-TextFile $f
            if ($t.Length -lt 300) { return @($false, 'spec.md too short (< 300 chars)') }
            if ($t -notmatch '(?i)toggle') { return @($false, 'spec.md names no toggle (new logic goes behind the parent feature''s existing toggle; create a toggle only when starting a new feature)') }
            if ($t -notmatch 'Rule-[A-Za-z]') { return @($false, 'spec.md lists no rules (Class|Name|Rule-Type)') }
            if ($designOn -and -not (Test-FlowOverride $Id 'research')) {
                $pn = Join-Path (Join-Path $dir 'architecture') 'pega-notes.md'
                if (-not (Test-Path -LiteralPath $pn) -or (Read-TextFile $pn).Trim().Length -lt 80) { return @($false, "architecture\pega-notes.md missing or empty: open the app (the Playwright browser, browser_navigate), export the relevant existing rules, trace them, record it (flow rule 'research'; the user can override it)") }
                $iv = Test-RulesInventory; if (-not $iv[0]) { return @($false, "$($iv[1]) (flow rule 'research')") }
                return @($true, "spec ok; $($iv[1])") }
            return @($true, 'spec ok') }
        'plan' {
            if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $dir 'dev') 'plan.md'))) { return @($false, 'dev\plan.md missing') }
            if ($designOn -and -not (Test-FlowOverride $Id 'design-gaps')) { $dp = Test-DesignPlan; if (-not $dp[0]) { return @($false, "$($dp[1]) (flow rule 'design-gaps'; the user can override it)") } }
            $ts = Read-Tasks $Id; if ($ts.Count -lt 1) { return @($false, 'dev\tasks.md has no tasks (Memory.ps1 Add-Task / Assign-Tasks)') }
            $seen = @{}
            foreach ($t in $ts) {
                if (@($t.rules).Count -eq 0) { return @($false, "$($t.id) has no rules") }
                foreach ($r in $t.rules) { $rk = Norm-RuleKey $r; if ($seen.ContainsKey($rk)) { return @($false, "rule '$r' is in $($seen[$rk]) and $($t.id)") }; $seen[$rk] = $t.id }
            }
            $un = @($ts | Where-Object { -not $_.owner }); if ($un.Count) { return @($false, "unassigned task(s): $(@($un | ForEach-Object { $_.id }) -join ', ') (Assign-Tasks)") }
            $rl = Join-Path (Join-Path $dir 'dev') 'rule-list.txt'
            if (-not (Test-Path -LiteralPath $rl)) { return @($false, 'dev\rule-list.txt missing') }
            $bad = @((Get-Content -LiteralPath $rl) | Where-Object { $_.Trim() -and -not $_.Trim().StartsWith('#') -and $_.Trim() -notmatch '^[^|\s]+\|[^|\s]+\|Rule-[A-Za-z\-]+(\|[^|\s]+(\|\d\d-\d\d-\d\d)?)?$' })
            if ($bad.Count) { return @($false, "bad rule-list line: $($bad[0])") }
            if ($devReadyOn -and -not (Test-FlowOverride $Id 'dev-ready')) { $dr = Test-DevReady; if (-not $dr[0]) { return @($false, "$($dr[1]) (flow rule 'dev-ready'; the user can override it)") } }
            return @($true, "$($ts.Count) task(s)") }
        'build' {
            $ts = Read-Tasks $Id; $open = @($ts | Where-Object { $_.status -ne 'done' })
            if ($open.Count) { return @($false, "open task(s): $(@($open | ForEach-Object { $_.id + '=' + $_.status }) -join ', ')") }
            $all = Read-Locks; $lk = @(foreach ($x in $all) { if ($x.PSObject.Properties['item'] -and $x.item -eq $Id) { $x } }); if ($lk.Count) { return @($false, "$($lk.Count) lock(s) still held for $Id") }
            $j = Read-TextFile (Join-Path $dir 'journal.md'); if ($j -notmatch '\| change:') { return @($false, 'journal has no change entry (Memory.ps1 Log-Change for every save / check-in)') }
            if (Test-DryRun) {
                $dr = @(Get-ChildItem -LiteralPath (Join-Path $dir 'dev') -Filter 'dryrun-*.md' -File -ErrorAction SilentlyContinue | Where-Object { $_.Length -gt 50 })
                if (-not $dr.Count) { return @($false, 'DRY RUN: dev\dryrun-<n>.md (planned changes per rule) missing') }
                return @($true, "DRY RUN: $($ts.Count) task(s) done, planned changes in $($dr[-1].Name) - nothing saved in Pega") }
            return (Test-BuildEvidence $ts) }
        'testdata' {
            $f = Join-Path (Join-Path $dir 'test-data') 'test-data-spec.md'
            if (-not (Test-Path -LiteralPath $f)) { return @($false, 'test-data\test-data-spec.md missing (template: templates\test-data-spec.template.md)') }
            $t = Read-TextFile $f
            if ($t -match 'TEMPLATE:') { return @($false, 'test-data-spec.md still has the TEMPLATE: line - fill it in and remove that line') }
            $tcs = @(); foreach ($cs in @(Get-ChildItem -LiteralPath (Join-Path $dir 'test-cases') -Filter '*.csv' -File -ErrorAction SilentlyContinue)) { foreach ($l in @(Get-Content -LiteralPath $cs.FullName | Select-Object -Skip 1)) { $tc = ($l.Split(',')[0]).Trim().Trim('"'); if ($tc) { $tcs += $tc } } }
            $hit = @($tcs | Where-Object { $t -match ('\b' + [regex]::Escape($_) + '\b') })
            if ($tcs.Count -and -not $hit.Count) { return @($false, 'test-data-spec.md names no test case (one row per test case that needs data)') }
            return @($true, "test data spec for $($hit.Count) test case(s) - the user sets it up by hand") }
        'qaexec' {
            $f = Join-Path (Join-Path $dir 'test-cases') 'results.md'
            if (-not (Test-Path -LiteralPath $f)) { return @($false, 'test-cases\results.md missing') }
            return (Test-QaEvidence $f) }
        default { return @($false, "stage '$k' is closed by its own command (Review / Signoff)") }
    }
}
function Read-RulesInventory {
    # architecture\rules-inventory.md rows: | Rule | Class | Type | Status (existing/new/modify) | Evidence |
    $f = Join-Path (Join-Path $dir 'architecture') 'rules-inventory.md'
    $rows = @(); if (-not (Test-Path -LiteralPath $f)) { return ,$rows }
    foreach ($l in ((Read-TextFile $f) -split "`r?`n")) {
        if ($l -notmatch '^\s*\|') { continue }
        $c = @($l.Trim().Trim('|').Split('|') | ForEach-Object { $_.Trim() })
        if ($c.Count -lt 5 -or $c[0] -match '^(?i)rule$' -or $c[0] -match '^:?-+:?$') { continue }
        $rows += ,([pscustomobject]@{ rule = $c[0]; class = $c[1]; type = $c[2]; status = $c[3].ToLowerInvariant(); evidence = $c[4] })
    }
    return ,$rows
}
function Test-RulesInventory {
    $f = Join-Path (Join-Path $dir 'architecture') 'rules-inventory.md'
    if (-not (Test-Path -LiteralPath $f)) { return @($false, 'architecture\rules-inventory.md missing (template: templates\rules-inventory.template.md)') }
    $rows = Read-RulesInventory
    if (-not $rows.Count) { return @($false, 'rules-inventory.md has no rows (| Rule | Class | Type | Status | Evidence |)') }
    foreach ($r in $rows) {
        if (@('existing', 'new', 'modify') -notcontains $r.status) { return @($false, "rules-inventory.md: $($r.rule) has status '$($r.status)' (existing / new / modify)") }
        if ($r.status -ne 'new' -and (-not $r.evidence -or $r.evidence -match '^(?i)(-|tbd|todo|\?)$')) { return @($false, "rules-inventory.md: $($r.rule) is $($r.status) but has no evidence (export folder, trace or screenshot)") }
    }
    $n = @($rows | Where-Object { $_.status -eq 'new' }).Count
    return @($true, "inventory $($rows.Count) rule(s) ($n new)")
}
function Test-DesignPlan {
    # dev\design-plan.md: a '## Gap checklist' section with >= 1 item and no open '- [ ]' item (closed = [x], or [~] with the accepted risk)
    $f = Join-Path (Join-Path $dir 'dev') 'design-plan.md'
    if (-not (Test-Path -LiteralPath $f)) { return @($false, 'dev\design-plan.md missing: research in Pega, then write the design plan with a gap checklist (template: templates\design-plan.template.md)') }
    $t = Read-TextFile $f
    $m = [regex]::Match($t, '(?ms)^##\s+Gap checklist[^\n]*\n(.*?)(?=^##\s|\z)')
    if (-not $m.Success) { return @($false, 'design-plan.md has no "## Gap checklist" section') }
    $items = @([regex]::Matches($m.Groups[1].Value, '(?m)^\s*- \[([ xX~])\]\s*(.*)$'))
    if (-not $items.Count) { return @($false, 'design-plan.md gap checklist has no items') }
    $open = @($items | Where-Object { $_.Groups[1].Value -eq ' ' } | ForEach-Object { $_.Groups[2].Value.Trim() })
    if ($open.Count) { return @($false, "design plan has $($open.Count) open gap(s): $($open[0])") }
    return @($true, "design plan: $($items.Count) gap(s) closed")
}
function Test-DevReady {
    # 1.1.14 Dev-stage entry gate: planning is complete before build starts, so the devs open Pega at once (no re-analysis).
    # dev\plan.md needs these sections, each with real content (no <placeholder>, TODO or TBD left):
    #   ## Scope | ## Rules | ## Changes per rule (every dev\rule-list.txt rule named) | ## Task split (every task ID named) | ## Acceptance checks
    $f = Join-Path (Join-Path $dir 'dev') 'plan.md'
    if (-not (Test-Path -LiteralPath $f)) { return @($false, 'dev\plan.md missing (template: templates\plan.template.md)') }
    $t = Read-TextFile $f; $miss = @(); $sec = @{}
    foreach ($h in @('Scope', 'Rules', 'Changes per rule', 'Task split', 'Acceptance checks')) {
        $m = [regex]::Match($t, '(?ms)^##\s+' + [regex]::Escape($h) + '\b[^\n]*\n(.*?)(?=^##\s|\z)')
        $body = $(if ($m.Success) { $m.Groups[1].Value } else { '' })
        $real = @($body -split "`n" | Where-Object { $_ -match '[A-Za-z0-9]{3}' -and $_ -notmatch '<[^>]+>' -and $_ -notmatch '(?i)\b(TODO|TBD)\b' })
        if (-not $m.Success) { $miss += "'## $h' missing" } elseif (-not $real.Count -or $body -match '(?i)\b(TODO|TBD)\b|<[a-z][^>]*>') { $miss += "'## $h' empty or still has a placeholder / TODO" }
        $sec[$h] = $body
    }
    if ($miss.Count) { return @($false, "plan.md not ready for Dev: $($miss -join '; ')") }
    foreach ($k in (Get-RuleListKeys)) { if ($sec['Changes per rule'] -notmatch [regex]::Escape($k[1])) { return @($false, "plan.md '## Changes per rule' has no exact change for $($k[1]) (every rule in dev\rule-list.txt)") } }
    foreach ($tk in (Read-Tasks $Id)) { if ($sec['Task split'] -notmatch ('\b' + [regex]::Escape([string]$tk.id) + '\b')) { return @($false, "plan.md '## Task split' does not name $($tk.id)") } }
    return @($true, 'plan complete for Dev (scope, rules, changes per rule, task split, acceptance checks)')
}
function Get-RuleListKeys {
    $rl = Join-Path (Join-Path $dir 'dev') 'rule-list.txt'
    $o = @(); if (-not (Test-Path -LiteralPath $rl)) { return ,$o }
    foreach ($l in (Get-Content -LiteralPath $rl)) { $l = $l.Trim(); if (-not $l -or $l.StartsWith('#')) { continue }; $x = $l.Split('|'); if ($x.Count -ge 3) { $o += ,@($x[0].Trim(), $x[1].Trim(), $x[2].Trim()) } }
    return ,$o
}
function Find-Fact($facts, [string]$cls, [string]$name, [string]$type) {
    foreach ($f in @($facts)) { if ([string]$f.name -eq $name -and [string]$f.type -eq $type -and ($cls -eq '*' -or [string]$f.class -eq $cls)) { return $f } }
    return $null
}
function Test-BuildEvidence($ts) {
    # Evidence, not just files: the newest export must have a Review-RuleExport facts file with no NOT FOUND, no checked-out
    # rule, every rule-list rule present, and every task rule saved after the build started.
    $ex = @(Get-ChildItem -LiteralPath (Join-Path $dir 'exports') -Directory -Filter 'RuleExports_*' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
    if (-not $ex.Count) { return @($false, 'no export in exports\ (Export-Rules.ps1 -Item <ID>)') }
    $e = $ex[-1]
    $fs = @(Get-ChildItem -LiteralPath (Join-Path $dir 'reviews') -Filter '*.facts.json' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
    $fact = $null
    foreach ($f in $fs) { try { $j = (Read-TextFile $f.FullName) | ConvertFrom-Json; if ([string]$j.export -eq $e.Name) { $fact = $j; break } } catch { } }
    if (-not $fact) { return @($false, "no review of $($e.Name): run tools\Review-RuleExport.ps1 -Path <export> -Story $Id") }
    if ([int]$fact.notFound -gt 0) { return @($false, "$($fact.notFound) rule(s) NOT FOUND in $($e.Name) - fix rule-list / export again") }
    $co = @($fact.rules | Where-Object { $_.checkedOut })
    if ($co.Count) { return @($false, "still checked out / private copy: $(@($co | ForEach-Object { $_.name }) -join ', ') - check in, then export again") }
    foreach ($r in (Get-RuleListKeys)) { if (-not (Find-Fact $fact.rules $r[0] $r[1] $r[2])) { return @($false, "rule-list rule not in the export: $($r -join '|')") } }
    $bs = [DateTimeOffset]::MinValue
    if ($p.bstart -and [DateTimeOffset]::TryParseExact($p.bstart, 'yyyy-MM-dd HH:mm zzz', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$bs)) {
        foreach ($t in $ts) { foreach ($r in @($t.rules)) {
            $x = $r.Split('|'); if ($x.Count -lt 3) { continue }
            $f = Find-Fact $fact.rules $x[0].Trim() $x[1].Trim() $x[2].Trim()
            if (-not $f) { return @($false, "task rule not in the export: $r") }
            $m = [regex]::Match([string]$f.saved, '^(\d{8}T\d{6})')
            if ($m.Success) {
                $sv = [DateTimeOffset]::ParseExact($m.Groups[1].Value, 'yyyyMMddTHHmmss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeUniversal)
                if ($sv.AddMinutes(1) -lt $bs) { return @($false, "$r was last saved before the build started (not changed?) - save it or remove it from the task") }
            }
        } }
    }
    return @($true, "$($ts.Count) task(s) done; $($e.Name): $(@($fact.rules).Count) rule(s), 0 NOT FOUND, none checked out")
}
function Test-QaEvidence([string]$f) {
    $rows = @(); $seen = @()
    foreach ($l in ((Read-TextFile $f) -split "`r?`n")) {
        if ($l -notmatch '^\|') { continue }
        $c = @($l.Trim().Trim('|').Split('|') | ForEach-Object { $_.Trim() })
        if ($c.Count -lt 3 -or $c[0] -match '^(?i)(TC|-+|:?-+:?)$' -or $c[0] -match '^-') { continue }
        $rows += ,$c; $seen += $c[0]
    }
    if (-not $rows.Count) { return @($false, 'results.md has no result rows (| TC | Result | Evidence | Defect |)') }
    foreach ($c in $rows) {
        $res = $c[1]
        if ($res -notmatch '^(?i)(pass|fail|blocked)$') { return @($false, "$($c[0]): result '$res' (needs Pass/Fail/Blocked)") }
        $ev = $c[2]; $mm = [regex]::Match($ev, '\]\(([^)]+)\)'); if ($mm.Success) { $ev = $mm.Groups[1].Value }
        $paths = @($ev.Split(';,'.ToCharArray()) | ForEach-Object { $_.Trim().Trim('`') } | Where-Object { $_ })
        if (-not $paths.Count) { return @($false, "$($c[0]): no evidence file") }
        foreach ($ep in $paths) {
            $ok = $false
            foreach ($base in @($dir, (Join-Path $dir 'test-cases'))) { $q = $ep; if (-not [System.IO.Path]::IsPathRooted($q)) { $q = Join-Path $base $q }; if (Test-Path -LiteralPath $q) { $ok = $true } }
            if (-not $ok) { return @($false, "$($c[0]): evidence file not found: $ep") }
        }
        if ($res -match '^(?i)fail$' -and ($c.Count -lt 4 -or $c[3] -notmatch '[A-Za-z]+-\d+')) { return @($false, "$($c[0]): Fail without a defect ID") }
    }
    foreach ($cs in @(Get-ChildItem -LiteralPath (Join-Path $dir 'test-cases') -Filter '*.csv' -File -ErrorAction SilentlyContinue)) {
        foreach ($l in @(Get-Content -LiteralPath $cs.FullName | Select-Object -Skip 1)) { $tc = ($l.Split(',')[0]).Trim().Trim('"'); if ($tc -and $seen -notcontains $tc) { return @($false, "$tc has no row in results.md") } }
    }
    return @($true, "$($rows.Count) result(s), evidence present")
}
function Get-AgentNames([string]$a) {
    return ((@($a.Split('+') | ForEach-Object { if ($_ -eq 'user') { 'USER' } elseif ($script:CebsAgents.Contains($_)) { "$_ = '$(Get-AgentRoleName $_)'" } else { $_ } })) -join ' + ')
}
function Get-Next($p) {
    if ($p.paused) { return ,@("PAUSED (breakpoint) $($p.paused) - stop orchestrating; the user says 'resume' (tools\Pipeline.ps1 Resume -Id $Id)") }
    $run = @()
    foreach ($k in $p.st.Keys) {
        $o = $p.st[$k]
        if (@('done', 'skipped') -contains $o.status) { continue }
        if ($o.status -eq 'blocked') { $run += "BLOCKED $k ($($o.note)) - needs the user"; continue }
        $ready = $true
        foreach ($n in $NEEDS[$k]) { if (-not (@('done', 'skipped') -contains $p.st[$n].status)) { $ready = $false } }
        if (-not $ready) { continue }
        $stale = ''
        if ($o.status -eq 'running' -and $o.updated) { $u = [DateTime]::MinValue; if ([DateTime]::TryParseExact($o.updated, 'yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$u) -and ((Get-Date) - $u).TotalMinutes -gt $staleMin) { $stale = " STALE (no heartbeat for $([int]((Get-Date) - $u).TotalMinutes) min - resume it)" } }
        $run += "$k -> $(Get-AgentNames $o.agent) [$($o.status)]$stale"
    }
    if (-not $run.Count) { $run = @('DONE - pipeline complete') }
    return ,$run
}

function Get-ShortHash([string]$s) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return (-join @($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($s)) | ForEach-Object { $_.ToString('x2') })) } finally { $sha.Dispose() }
}
function Get-ProgressHash($p) {
    # 1.1.16: progress fingerprint for loop limits = the item's files (path, size, write time) + every stage state.
    # Bookkeeping is left out (pipeline.md, status\, journal.md, status.json, *.lock), so only real work counts.
    $o = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        $rel = $f.FullName.Substring($dir.Length).TrimStart('\', '/')
        if ($rel -match '^(?i)(pipeline\.md|journal\.md|status\.json)$' -or $rel -match '^(?i)status[\\/]' -or $rel -match '(?i)\.lock$') { continue }
        $o.Add("$rel|$($f.Length)|$($f.LastWriteTimeUtc.Ticks)")
    }
    foreach ($k in $p.st.Keys) { $o.Add("$k=$($p.st[$k].status)/$($p.st[$k].gate)") }
    return (Get-ShortHash ((@($o | Sort-Object) -join "`n"))).Substring(0, 12)
}
function Get-ExportHash {
    # 1.1.16: content hash of the latest exports\RuleExports_* (sorted relative path + SHA256 of every file).
    $ex = @(Get-ChildItem -LiteralPath (Join-Path $dir 'exports') -Directory -Filter 'RuleExports_*' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
    if (-not $ex.Count) { return $null }
    $e = $ex[-1]; $o = New-Object System.Collections.Generic.List[string]
    foreach ($f in @(Get-ChildItem -LiteralPath $e.FullName -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        $rel = $f.FullName.Substring($e.FullName.Length).TrimStart('\', '/') -replace '/', '\'
        $o.Add("$rel|$((Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant())")
    }
    return "$($e.Name) sha256:$(Get-ShortHash ((@($o | Sort-Object) -join "`n")))"
}
function Test-ApprovalStale($p) {
    # approval stands only for the export it was given on; returns the reason when the latest export differs
    if ($p.st['review'].status -ne 'done' -or -not $p.approved) { return '' }
    $now = Get-ExportHash
    if ($now -eq $p.approved) { return '' }
    return "export changed (approved $($p.approved); latest $(if ($now) { $now } else { 'none' }))"
}
function Invoke-ApprovalCheck($p) {
    # Returns $true when review was invalidated. Emits nothing to the pipeline (caller uses `if (Invoke-ApprovalCheck)`).
    $why = Test-ApprovalStale $p; if (-not $why) { return $false }
    $cfg = Get-KitConfig
    $gate = $false
    try {
        if ($cfg.Contains('exportHashGate')) {
            $v = $cfg['exportHashGate']
            if ($v -is [bool]) { $gate = [bool]$v }
            else {
                $raw = [string]$v
                if ($raw -match '^(?i)(true|1|on)$') { $gate = $true }
                elseif ($raw -match '^(?i)(false|0|off)$') { $gate = $false }
            }
        }
    } catch { }
    if (-not $gate) { return $false }   # caller prints the lean NOTE
    Set-St $p 'review' 'todo' 'fail' "approval invalidated: $why - Code Review re-reviews the new export" ''
    if (@('done', 'running', 'failed') -contains $p.st['qaexec'].status) { Set-St $p 'qaexec' 'todo' '-' 'retest: the export changed after approval' '' }
    $p.approved = ''
    return $true
}
function Note-Retry($p, [string]$k, [bool]$pass, [string]$why) {
    # 1.1.16: count the SAME failure only - a different reason (state changed) starts again at 1
    if ($pass) { if ($p.retries.ContainsKey($k)) { $p.retries.Remove($k) }; if ($p.rhash.ContainsKey($k)) { $p.rhash.Remove($k) }; return $false }
    $h = (Get-ShortHash ([string]$why)).Substring(0, 8)
    $n = 1; if ($p.retries.ContainsKey($k) -and (-not $p.rhash[$k] -or $p.rhash[$k] -eq $h)) { $n = $p.retries[$k] + 1 }
    $p.retries[$k] = $n; $p.rhash[$k] = $h
    return ($n -ge $maxRetries)
}
$KL = $null
if ($READONLY -notcontains $Command) { $KL = Lock-KitFiles @($pf, (Get-TasksPath $Id)) $(if ($Agent) { $Agent } else { 'pipeline' }) }
try {
$p = Read-Pipe
if ($Force) { Add-ItemJournal $Id 'user' 'FORCED' "Pipeline $Command -Force (admin) stage '$Stage' $Note" }
if (-not $signoffOn -and $p.st['signoff'].status -eq 'todo') { $p.st['signoff'].status = 'skipped'; $p.st['signoff'].note = 'config.pipelineQaSignoff = false' }
if (-not $testdataOn -and $p.st['testdata'].status -eq 'todo') { $p.st['testdata'].status = 'skipped'; $p.st['testdata'].note = 'config.pipelineTestDataStage = false' }
$ordOk = (Test-FlowOverride $Id 'order'); $decOk = (Test-FlowOverride $Id 'decisions')
function Assert-Entry([string]$stg) {
    foreach ($n in $NEEDS[$stg]) { if (-not (@('done', 'skipped') -contains $p.st[$n].status) -and -not $Force) { if ($ordOk) { Write-Output "[Pipeline] OVERRIDE (user, flow rule 'order'): $stg entered while '$n' is $($p.st[$n].status)."; continue }; throw "Entry criteria not met for ${stg}: '$n' is $($p.st[$n].status). Run 'Next'. $(Get-FlowBlockText $Id 'order' "'$n' is not done")" } }
    if (@('plan', 'build') -contains $stg -and (Test-PhaseItem $Id) -and -not $decOk) { $md = @(Get-MissingDecisions $Id); if ($md.Count) { $df = Get-DecisionDefaults $Id; throw "BLOCKED: development cannot start until the user confirms: $($md -join ', ') (feature RSV = major-minor for all rulesets, e.g. 03-59; no exact patch needed yet). Ask the user only if no RSV is given and none can be derived from the feature (defaults to offer: RSV '$($df.rulesetVersion)' [$($df.rulesetVersionSource)], target release '$($df.targetReleaseDate)' [$($df.targetReleaseDateSource)]), then tools\Pipeline.ps1 Set -Id $Id -RulesetVersion 03-59 -TargetRelease <yyyy-MM-dd> [-ManualSteps yes|no] -Note `"user confirmed <time>`". $(Get-FlowBlockText $Id 'decisions' 'decisions missing')" } }
}
switch ($Command) {
    'Init' {
        if ((Test-Path -LiteralPath $pf) -and -not $Force) { Write-Output "[Pipeline] $Id already has pipeline.md - resuming (use -Force to reset)." }
        else { $p = @{ st = (Read-Pipe).st; round = 0; hops = 0; cycles = 0; retries = @{}; rhash = @{}; bstart = ''; hist = "## History (append-only)`n"; paused = ''; overrides = @(); track = 'full'; hopst = @{}; approved = ''; accepted = @() }; foreach ($k in @($p.st.Keys)) { $p.st[$k].status = 'todo'; $p.st[$k].gate = '-'; $p.st[$k].note = '' }; if (-not $signoffOn) { $p.st['signoff'].status = 'skipped' }; if (-not $testdataOn) { $p.st['testdata'].status = 'skipped' }; $p.hist += "- $(Get-NowStamp) | init | pipeline created"; Add-ItemJournal $Id 'businesslead' 'pipeline' 'Pipeline state created.' }
        Write-Pipe $p
    }
    'Start' {
        if (-not $Stage) { throw '-Stage required' }
        if (-not $p.st.Contains($Stage)) { throw "Unknown stage '$Stage'." }
        # 1.1.14 Dev-stage entry gate (before the order check, so the reason is the plan itself)
        if ($Stage -eq 'build' -and $devReadyOn -and $p.track -ne 'small' -and -not $Force -and -not (Test-FlowOverride $Id 'dev-ready')) { $dr = Test-DevReady; if (-not $dr[0]) { throw (Get-FlowBlockText $Id 'dev-ready' "$($dr[1]) - finish planning before the Dev stage") } }
        Assert-Entry $Stage
        $who = ''; if ($Agent) { $who = Resolve-AgentKey $Agent }
        if ($Stage -eq 'build') { $who = '' }   # build is shared by both devs
        if ($Stage -eq 'build' -and -not $p.bstart) { $p.bstart = Get-NowStamp }
        Set-St $p $Stage 'running' '-' $(if ($Note) { $Note } elseif ($Agent) { "owner $Agent" } else { '' }) $who; Write-Pipe $p
    }
    'Heartbeat' {
        if (-not $Stage -or -not $p.st.Contains($Stage)) { throw '-Stage required' }
        $p.st[$Stage].updated = (Get-Date).ToString('yyyy-MM-dd HH:mm'); Write-Pipe $p; Write-Output "[Pipeline] $Stage heartbeat"
    }
    'Hop' {
        $p.hops++
        # 1.1.16: the limit is lack of progress - the same agent handed the same state (item files + stage states) again
        $hk = $(if ($Agent) { ($Agent.Trim().ToLowerInvariant() -replace '[^a-z0-9+_-]', '') } else { '-' }); if (-not $hk) { $hk = '-' }
        $fp = Get-ProgressHash $p; $hn = 1
        if ($p.hopst.ContainsKey($hk)) { $pv = $p.hopst[$hk].Split(':'); if ($pv[0] -eq $fp) { $hn = [int]$pv[1] + 1 } }
        $p.hopst[$hk] = "${fp}:$hn"
        if ($hn -gt $noProgHops) {
            $first = @($p.st.Keys | Where-Object { @('done', 'skipped') -notcontains $p.st[$_].status }) | Select-Object -First 1
            $why = "no progress: $hn hops to $hk with no state change (same item files and stage states) - ask the user how to continue"
            if ($first) { Set-St $p $first 'blocked' '-' $why '' }
            $p.hist = $p.hist.TrimEnd() + "`n- $(Get-NowStamp) | hop $($p.hops) | -> $Agent | BLOCKED $why"
            Write-Pipe $p; Write-Output "[Pipeline] NO PROGRESS ($hn hops to $hk, nothing changed; limit pipelineNoProgressHops = $noProgHops) - BLOCKED. Tell the user what is stuck and stop."; exit 2
        }
        if ($p.hops -gt $maxHops) {
            $first = @($p.st.Keys | Where-Object { @('done', 'skipped') -notcontains $p.st[$_].status }) | Select-Object -First 1
            if ($first) { Set-St $p $first 'blocked' '-' "hop limit $maxHops reached - ask the user whether to continue" '' }
            Write-Pipe $p; Write-Output "[Pipeline] HOP LIMIT ($maxHops) reached - BLOCKED. Tell the user and stop."; exit 2
        }
        $p.hist = $p.hist.TrimEnd() + "`n- $(Get-NowStamp) | hop $($p.hops) | -> $Agent | $(($Note -replace '\s+', ' '))"
        Write-Pipe $p; Write-Output "[Pipeline] hop $($p.hops) -> $Agent (no-progress count $hn/$noProgHops; backstop $maxHops)"
    }
    'Reopen' {
        # QA failure with a defect -> back to build for the fix (max pipelineMaxDefectCycles), then review + qaexec again.
        if ($p.st['review'].status -ne 'done' -and -not $Force) { throw 'Reopen is for defects found after review (qaexec).' }
        $p.cycles++
        if ($p.cycles -gt $maxCycles) { Set-St $p 'qaexec' 'blocked' '-' "max $maxCycles defect cycles reached - the user decides: $Note" ''; Write-Pipe $p; Write-Output "[Pipeline] defect cycle limit reached - BLOCKED for the user."; exit 2 }
        $p.round = 0
        Set-St $p 'build' 'running' '-' "defect cycle $($p.cycles)/${maxCycles}: $Note" ''
        Set-St $p 'review' 'todo' '-' '' ''
        Set-St $p 'qaexec' 'todo' '-' "retest after defect cycle $($p.cycles)" ''
        Set-ItemPhase -Id $Id -Key 'devcomplete' -Status 'in-progress' -Agent 'qa' -Note "defect cycle $($p.cycles): $Note"
        Set-ItemPhase -Id $Id -Key 'testcomplete' -Status 'in-progress' -Agent 'qa' -Note "retest after defect cycle $($p.cycles)"
        Write-Pipe $p; Write-Output "[Pipeline] defect cycle $($p.cycles)/$maxCycles - build reopened. Dev: Add-Task for the fix, Claim-Task, fix, export, review."
    }
    'Check' {
        if (-not $Stage) { throw '-Stage required' }
        if (-not $p.st.Contains($Stage)) { throw "Unknown stage '$Stage'." }
        Assert-Entry $Stage
        $g = Test-Gate $Stage
        $limit = Note-Retry $p $Stage ([bool]$g[0]) $g[1]
        if ($g[0]) {
            $gn = $g[1]; if ($Stage -eq 'qaexec') { $gn = "execution complete: $($g[1]); acceptance $((Get-AcceptState).text)" }
            Set-St $p $Stage 'done' 'pass' $gn ''; Write-Pipe $p; Write-Output "[Pipeline] $Stage GATE PASS: $gn"
            if ($Stage -eq 'testcases') {
                # QA Lead's downloadable test case file for PPM (copied, so the working CSV can keep changing)
                $tcd = Join-Path $dir 'PPM\TestCases'; Initialize-PpmFolders $dir
                foreach ($c in @(Get-ChildItem -LiteralPath (Join-Path $dir 'test-cases') -Filter '*.csv' -File -ErrorAction SilentlyContinue)) { Copy-Item -LiteralPath $c.FullName -Destination (Join-Path $tcd $c.Name) -Force }
                Add-ItemJournal $Id 'qa' 'ppm' 'test case file copied to PPM/TestCases'; Write-Output "[Pipeline] test case file copied to PPM\TestCases"
            }
        }
        elseif ($limit) { Set-St $p $Stage 'blocked' 'fail' "same gate failure $maxRetries times (no progress): $($g[1]) - needs the user" ''; Write-Pipe $p; Write-Output "[Pipeline] $Stage BLOCKED after the same gate failure $maxRetries times (no progress): $($g[1]). Tell the user and stop."; exit 2 }
        else { Set-St $p $Stage 'running' 'fail' $g[1] ''; Write-Pipe $p; Write-Output "[Pipeline] $Stage GATE FAIL (same failure $($p.retries[$Stage])/$maxRetries): $($g[1]) - fix and re-run Check (not a user question)."; exit 1 }
    }
    'Set' { if (-not $Stage -or -not $Status) { throw '-Stage and -Status required' }; Set-St $p $Stage $Status $Gate "FORCED by admin: $Note" 'user'; Write-Pipe $p }
    'Block' { if (-not $Stage) { throw '-Stage required' }; Set-St $p $Stage 'blocked' '-' $Note ''; Write-Pipe $p; Write-Output "[Pipeline] $Stage BLOCKED: $Note - tell the user exactly what is needed, then wait." }
    'Review' {
        if (-not $Result) { throw '-Result approved|revise required' }
        if ($p.st['build'].status -ne 'done' -and -not $Force) { throw "Entry criteria not met: build is $($p.st['build'].status). Re-run 'Check -Stage build' after the devs finish." }
        if ($p.st['review'].status -eq 'blocked' -and -not $Force) { throw 'Review is BLOCKED (max rounds) - waiting for the user.' }
        if ($Result -eq 'approved') {
            if ((Test-PhaseItem $Id) -and -not $Force -and -not (Test-FlowOverride $Id 'exact-version')) {
                $rsv = [string](Read-ItemDecisions $Id).rulesetVersion.value
                if (-not (Get-RulesetParts $rsv) -or -not (Get-RulesetParts $rsv).patch) { throw "$(Get-FlowBlockText $Id 'exact-version' "approval needs the exact ruleset version the rules are checked in to (feature RSV '$rsv'): the Dev Lead resolves it - tools\Pipeline.ps1 Set -Id $Id -RulesetVersion <RuleSet:03-59-05> -Note `"resolved at code review`"")" }
            }
            $eh = Get-ExportHash
            if (-not $eh -and -not (Test-DryRun) -and -not $Force) { throw 'Approval is bound to the export content hash, and there is no export in exports\ (Export-Rules.ps1 -Item <ID>).' }
            $p.approved = $(if ($eh) { $eh } else { '' })
            Set-St $p 'review' 'done' 'pass' "approved round $($p.round + 1)$(if ($eh) { ' on ' + $eh })$(if ($Findings) { ': ' + $Findings })" 'codereview'
            Write-Pipe $p
            if ($eh) { $eg = $false; try { $eg = [bool](Get-KitConfig).exportHashGate } catch { }; Write-Output "[Pipeline] approval recorded for export: $eh (exportHashGate=$(if ($eg) { 'on' } else { 'off' }))" }
            & (Join-Path $PSScriptRoot 'Memory.ps1') Send-AgentNote -From codereview -To qa -Story $Id -Text "Review APPROVED for $Id$(if ($Findings) { " ($Findings)" }). Pipeline next: $((Get-Next $p) -join '; ')" | Out-Null
        } else {
            if (-not $Dev) { throw '-Dev pegadev|pegadevlead required for a revision (send it to the dev who owns the rules).' }
            $dk = Resolve-AgentKey $Dev; if (-not ($script:DevAgents -contains $dk)) { throw "-Dev must be one of $($script:DevAgents -join ', ')" }
            $p.round++
            if ($p.round -gt $maxRounds) {
                Set-St $p 'review' 'blocked' 'fail' "max $maxRounds review rounds reached - ESCALATE to the user$(if ($Findings) { ': ' + $Findings })" 'codereview'
                Write-Pipe $p; Write-Output "[Pipeline] review BLOCKED after $maxRounds rounds - escalate to the user with the open findings."; exit 2
            }
            $ts = Read-Tasks $Id; $want = @(); if ($Tasks) { $want = @($Tasks.Split(',;'.ToCharArray()) | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
            $re = @()
            foreach ($t in $ts) { if (($want.Count -and $want -contains $t.id) -or (-not $want.Count -and $t.owner -eq $dk)) { $t.status = 'todo'; $t.owner = $dk; $t.notes = "review round $($p.round): $Findings"; $t.updated = (Get-Date).ToString('yyyy-MM-dd HH:mm'); $re += $t.id } }
            if ($re.Count) { Write-Tasks $Id $ts }
            Set-St $p 'review' 'todo' 'fail' "revise round $($p.round)/$maxRounds -> $dk ($($re -join ', '))$(if ($Findings) { ': ' + $Findings })" 'codereview'
            Set-St $p 'build' 'running' '-' "revision round $($p.round) for $dk" ''
            Write-Pipe $p
            & (Join-Path $PSScriptRoot 'Memory.ps1') Send-AgentNote -From codereview -To $dk -Story $Id -Text "REVISION round $($p.round)/$maxRounds for $Id. Reopened: $($re -join ', '). Findings: $Findings. Claim-Task, fix, Log-Change, export, then hand back to Code Review." | Out-Null
            Write-Output "[Pipeline] revise round $($p.round)/$maxRounds -> $dk, reopened $($re -join ', ')"
        }
    }
    'Override' {
        # User-only flow override: the user said "override: skip <rule>" / "proceed anyway" in chat; the agent records it here.
        $rk = ([string]$Rule).Trim().ToLowerInvariant()
        if (-not $rk) { throw "-Rule required. Flow rules the user may override: $(@($script:FlowRules.Keys) -join ', ')." }
        if ($script:FlowRuleNever -contains ($rk -replace '[\s_]', '') -or -not $script:FlowRules.Contains($rk)) { throw "REFUSED: '$Rule' is not an overridable flow rule. Prod, tokens/secrets, deletes, merges, merged/deployed and sign-in/2FA are never overridable. Flow rules: $(@($script:FlowRules.Keys) -join ', ')." }
        if (-not $UserOk) { throw "REFUSED: a flow override needs the user's own words in chat ('override: skip $rk' or 'proceed anyway'). Re-run with -UserOk -Note `"user: <their words> <time>`"." }
        if (-not $Note) { throw "-Note is required: quote the user (e.g. `"user: override: skip $rk 14:05`")." }
        $ov = New-Object System.Collections.Generic.List[string]; foreach ($x in @($p.overrides)) { if ($x -ne $rk) { $ov.Add($x) } }
        if (-not $Clear) { $ov.Add($rk) }
        $p.overrides = @($ov)
        $who = 'user'; if ($Agent) { $who = Resolve-AgentKey $Agent }
        $p.hist = $p.hist.TrimEnd() + "`n- $(Get-NowStamp) | override | $(if ($Clear) { 'removed' } else { 'added' }) $rk | $(($Note -replace '\s+', ' '))"
        Add-ItemJournal $Id $who 'OVERRIDE' "Flow rule '$rk' ($($script:FlowRules[$rk])) $(if ($Clear) { 'back on' } else { 'overridden by the user' }): $Note"
        try { $lg = Join-Path (Ensure-Dir (Join-Kit 'local')) 'flow-overrides.log'; Add-TextFile $lg ("$(Get-NowStamp) | $Id | $(if ($Clear) { 'clear' } else { 'add' }) $rk | by $who | $(Hide-Secrets $Note)`n") } catch { }
        if (-not $Clear -and $rk -eq 'testdata' -and @('done', 'skipped') -notcontains $p.st['testdata'].status) { Set-St $p 'testdata' 'skipped' '-' "user override: $Note" '' }
        Write-Pipe $p
        Write-Output "[Pipeline] flow rule '$rk' $(if ($Clear) { 'is enforced again' } else { 'OVERRIDDEN by the user (journaled)' }) for $Id."
    }
    'Pause' {
        # Breakpoint: write a checkpoint (stage, next step, open questions, baton) and stop orchestrating until Resume.
        $who = 'businesslead'; if ($Agent) { $who = Resolve-AgentKey $Agent }
        $cur = @($p.st.Keys | Where-Object { $p.st[$_].status -eq 'running' }); if (-not $cur.Count) { $cur = @($p.st.Keys | Where-Object { @('done', 'skipped') -notcontains $p.st[$_].status } | Select-Object -First 1) }
        $stg = $(if ($Stage) { $Stage } elseif ($cur.Count) { $cur -join '+' } else { 'done' })
        $bt = ''; if ($Baton) { $bt = Resolve-AgentKey $Baton; if (-not $bt) { $bt = $Baton } } elseif ($cur.Count) { $bt = ([string]$STAGES[[string]$cur[0]] -split '\+')[0] }; if (-not $bt) { $bt = $who }
        $nx = $(if ($Note) { Hide-Secrets $Note } else { "continue stage $stg" })
        $p.paused = "$(Get-NowStamp) by $who | stage $stg | next: $($nx -replace '\|', '/') | baton: $bt$(if ($Questions) { ' | open: ' + ((Hide-Secrets $Questions) -replace '\|', '/') })"
        $cp = Join-Path (Ensure-Dir (Join-Path $dir 'status')) 'checkpoint.md'
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append("# Checkpoint - $Id`n<!-- Written by tools\Pipeline.ps1 Pause; read by Resume. -->`n`n- Paused: $(Get-NowStamp) by $who`n- Stage: $stg`n- Next step: $nx`n- Baton: $bt`n- Open questions: $(if ($Questions) { Hide-Secrets $Questions } else { '-' })`n`n## Stages`n")
        foreach ($k in $p.st.Keys) { [void]$sb.Append("- $k [$($p.st[$k].status)] $($p.st[$k].note)`n") }
        [void]$sb.Append("`n## Agent status`n"); foreach ($ak in $script:CebsAgents.Keys) { $sl = Get-AgentStatusLine $Id $ak; if ($sl) { [void]$sb.Append("- $sl`n") } }
        Write-TextFile $cp $sb.ToString()
        $p.hist = $p.hist.TrimEnd() + "`n- $(Get-NowStamp) | pause | $stg | next: $(($nx -replace '\s+', ' '))"
        Add-ItemJournal $Id $who 'checkpoint' "PAUSED (breakpoint) at stage $stg. Next: $nx. Baton: $bt.$(if ($Questions) { ' Open questions: ' + $Questions })"
        Write-Pipe $p
        Write-Output "[Pipeline] PAUSED (breakpoint) $Id at stage $stg - checkpoint: $cp. Stop orchestrating; the user says 'resume' to continue."
    }
    'Resume' {
        if (-not $p.paused) { Write-Output "[Pipeline] $Id is not paused - continue with Next." }
        else {
            $was = $p.paused; $since = ($was -split ' by ')[0].Trim()
            Write-Output "[Pipeline] RESUME $Id - checkpoint: $was"
            $cp = Join-Path (Join-Path $dir 'status') 'checkpoint.md'; if (Test-Path -LiteralPath $cp) { Write-Output (Read-TextFile $cp).TrimEnd() }
            $jt = Read-TextFile (Join-Path $dir 'journal.md'); $after = @()
            foreach ($e in @([regex]::Split($jt, '(?m)^(?=### )') | Where-Object { $_ -match '^### ' })) { $hd = (($e -split "`n")[0] -replace '^### ', '').Split('|')[0].Trim(); if ([string]::CompareOrdinal($hd, $since) -gt 0) { $after += $e.Trim() } }
            Write-Output "Written since the pause ($($after.Count) journal entr$(if ($after.Count -eq 1) { 'y' } else { 'ies' })):"; foreach ($e in @($after | Select-Object -Last 12)) { Write-Output "  $($e -replace "`n", ' / ')" }
            $who = 'businesslead'; if ($Agent) { $who = Resolve-AgentKey $Agent }
            $p.paused = ''
            $p.hist = $p.hist.TrimEnd() + "`n- $(Get-NowStamp) | resume | from: $(($was -replace '\s+', ' '))"
            Add-ItemJournal $Id $who 'checkpoint' "RESUMED from the breakpoint ($was)."
            Write-Pipe $p
            $nm = [regex]::Match($was, 'next: ([^|]+)'); $bm = [regex]::Match($was, 'baton: ([^|\s]+)')
            Write-Output "RESUME FROM: $(if ($nm.Success) { $nm.Groups[1].Value.Trim() } else { '-' }) (baton: $(if ($bm.Success) { $bm.Groups[1].Value } else { '-' })) - continue from there; do not redo finished work."
        }
    }
    'Track' {
        # 1.1.16 proportional workflow: small = dev + review + required tests (spec, plan, testdata skipped)
        if (-not $Track) { Write-Output "[Pipeline] $Id track: $($p.track)  (Track -Track small|full -Note ..)"; break }
        $who = 'businesslead'; if ($Agent) { $who = Resolve-AgentKey $Agent }
        if ($Track -eq 'small') {
            foreach ($k in @('spec', 'plan', 'testdata')) { if (@('done', 'skipped') -notcontains $p.st[$k].status) { Set-St $p $k 'skipped' '-' "track small$(if ($Note) { ': ' + $Note })" '' } }
        } else {
            foreach ($k in @('spec', 'plan', 'testdata')) { if ($p.st[$k].status -eq 'skipped' -and $p.st[$k].note -like 'track small*') { Set-St $p $k 'todo' '-' 'track full (restored)' '' } }
        }
        $p.track = $Track
        $p.hist = $p.hist.TrimEnd() + "`n- $(Get-NowStamp) | track | $Track | $(($Note -replace '\s+', ' '))"
        Add-ItemJournal $Id $who 'track' "Track $Track$(if ($Note) { ': ' + $Note }) (approvals, evidence and hard stops unchanged)"
        Write-Pipe $p
        Write-Output "[Pipeline] $Id track = $Track$(if ($Track -eq 'small') { ' - spec, plan and test data skipped; build -> review -> required test cases + QA run' } else { ' - full pipeline' })."
    }
    'AcceptException' {
        # 1.1.16: an accepted exception is the user's decision for one failed/blocked case - recorded, never assumed
        if (-not $Case) { throw '-Case <TC id> required.' }
        if (-not $UserOk) { throw "REFUSED: an accepted exception is the user's decision. Ask the user; when they accept it, re-run with -UserOk -Note `"user: <their words> <time>`"." }
        if (-not $Note) { throw '-Note is required (the user''s words, defect ID, time).' }
        $as = Get-AcceptState
        $cs = @($Case.Split(',;'.ToCharArray()) | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        foreach ($c in $cs) { if ($as.failing -notcontains $c) { throw "$c is not a Fail/Blocked case in test-cases\results.md (open: $(if ($as.open.Count) { $as.open -join ', ' } else { 'none' }))." } }
        $ac = New-Object System.Collections.Generic.List[string]; foreach ($x in @($p.accepted)) { $ac.Add($x) }; foreach ($c in $cs) { if (-not $ac.Contains($c)) { $ac.Add($c) } }
        $p.accepted = @($ac)
        $who = 'qa'; if ($Agent) { $who = Resolve-AgentKey $Agent }
        $p.hist = $p.hist.TrimEnd() + "`n- $(Get-NowStamp) | accepted exception | $($cs -join ', ') | $(($Note -replace '\s+', ' '))"
        Add-ItemJournal $Id $who 'ACCEPTED-EXCEPTION' "User accepted exception for $($cs -join ', '): $Note"
        Write-Pipe $p
        Write-Output "[Pipeline] accepted exception recorded for $($cs -join ', ') . ACCEPTANCE: $((Get-AcceptState).text)"
    }
    'Signoff' {
        if (-not $signoffOn) { Write-Output '[Pipeline] sign-off gate is off (config.pipelineQaSignoff = false).'; break }
        if ($p.st['review'].status -ne 'done') { throw 'Review is not approved yet.' }
        if (@('done', 'skipped') -notcontains $p.st['testdata'].status -and -not $ordOk) { throw "Test data spec is not done yet (stage testdata). $(Get-FlowBlockText $Id 'testdata' 'the test data spec comes before sign-off')" }
        Invoke-PipePpm
        if ($script:PpmState -and $script:PpmState.Block -and -not $isAdmin) { throw (Get-PpmBlockText $script:PpmState) }
        Set-St $p 'signoff' 'done' 'pass' "USER sign-off for QA execution on shared envs$(if ($Note) { ': ' + $Note })" 'user'; Write-Pipe $p
    }
}
} finally { Unlock-KitFiles $KL }
$p = Read-Pipe
# 1.1.16: review approval is bound to the export content hash - a changed or newer export invalidates it (persisted under the lock)
if (Test-ApprovalStale $p) {
    $KL2 = Lock-KitFiles @($pf) $(if ($Agent) { $Agent } else { 'pipeline' })
    try {
        $whyStale = Test-ApprovalStale $p
        $p = Read-Pipe
        if (Invoke-ApprovalCheck $p) {
            Write-Pipe $p
            Write-Output "[Pipeline] APPROVAL INVALIDATED: the export changed after approval - review is back to todo (Code Review re-reviews the new export; QA retests)."
        } else {
            # 1.1.18 lean: exportHashGate off -> note only (do not clear approval)
            Write-Output "[Pipeline] NOTE: export differs from the approved one ($whyStale). Re-review if needed (exportHashGate is off)."
        }
    } finally { Unlock-KitFiles $KL2 }
    $p = Read-Pipe
}
Write-Output "[Pipeline] $Id  track $($p.track)  hops $($p.hops) (backstop $maxHops)  review round $($p.round)/$maxRounds  defect cycles $($p.cycles)/$maxCycles$(if (Test-DryRun) { '  DRY RUN' })"
foreach ($k in $p.st.Keys) { $o = $p.st[$k]; Write-Output ("  {0,-10} {1,-20} {2,-8} gate {3,-4} {4}" -f $k, $o.agent, $o.status, $o.gate, $o.note) }
$nx = Get-Next $p
$me = ''; if ($Command -eq 'Next' -and $Agent) { try { $me = Resolve-AgentKey $Agent } catch { $me = '' } }
$nx | ForEach-Object {
    Write-Output "  NEXT: $_"
    if ($_ -match '^(\w+) -> ') {
        $sk = $Matches[1]
        if ($BROWSER_STAGES -contains $sk) { Write-Output "  BROWSER ($sk): Pega steps use the Playwright MCP browser tools (pega-portal-browser skill). If those tools are missing, ask the user to refresh the playwright server in Antigravity's MCP settings, then say continue.$(if ($sk -eq 'build') { ' Build: pick the fastest useful action (often browser_navigate); target under 1 minute to a useful step.' })" }
        foreach ($ak in @($STAGES[$sk].Split('+'))) { $sl = Get-AgentStatusLine $Id $ak; if ($sl) { Write-Output "  RESUME FROM ($ak): $sl" } }
        if ($me -and @($STAGES[$sk].Split('+')) -contains $me) { $oth = @($STAGES[$sk].Split('+') | Where-Object { $_ -ne $me -and $_ -ne 'user' }); Write-Output "  YOURS ($sk): you are '$(Get-AgentRoleName $me)' - do your part of this stage in this conversation.$(if ($oth.Count) { ' Also listed for this stage: ' + ((@($oth | ForEach-Object { "'" + (Get-AgentRoleName $_) + "'" })) -join ', ') + ' (do that work in this conversation using the matching skill).' })" }
    }
}
if (@($p.overrides).Count) { Write-Output "  OVERRIDES : $(@($p.overrides) -join ', ')" }
if ($p.approved -and $p.st['review'].status -eq 'done') { Write-Output "  APPROVED EXPORT: $($p.approved)" }
if (@('done', 'running') -contains $p.st['qaexec'].status -or (Test-Path -LiteralPath (Join-Path (Join-Path $dir 'test-cases') 'results.md'))) { $as = Get-AcceptState; if ($as.ran) { Write-Output "  ACCEPTANCE: $($as.text)$(if ($as.open.Count) { ' - execution complete is not acceptance: fix + retest, or the user accepts an exception (AcceptException -Case <TC> -UserOk -Note ..)' })" } }
if (Test-PhaseItem $Id) {
    $md = @(Get-MissingDecisions $Id)
    if ($md.Count -and @($nx | Where-Object { $_ -match '^(plan|build) -> ' }).Count) { $df = Get-DecisionDefaults $Id; Write-Output "  DECISIONS NEEDED before plan/build: $($md -join ', ') - ask the user for the feature RSV only if none is given and none can be derived from the feature (defaults: RSV '$($df.rulesetVersion)' [$($df.rulesetVersionSource)], target '$($df.targetReleaseDate)' [$($df.targetReleaseDateSource)]); a bare 03-59 covers every ruleset. Then tools\Pipeline.ps1 Set -Id $Id -RulesetVersion 03-59 -TargetRelease .. -Note `"user confirmed <time>`"" }
    $fl = Get-ItemFlagLine $Id; if ($fl) { Write-Output "  $fl" }
    try { Invoke-PipePpm; if ($script:PpmState) { foreach ($l in @(Get-PpmFilingLines $script:PpmState)) { Write-Output "  $l" }; if ($script:PpmState.Block -and @($nx | Where-Object { $_ -match '^DONE' }).Count) { Write-Output "  NOT DONE YET: PPM filing is part of done - $Id is complete only once its PPM docs are filed (see PPM FILING due above)." } } } catch { Write-Output "  PPM filing check failed: $($_.Exception.Message) (retried on the next run)" }
    try { if ((Test-ReleaseRowDue $Id) -and -not (Test-ReleaseRowPresent $Id)) { Write-Output "  RELEASE ROW due: tools\Pipeline.ps1 ReleaseRow -Id $Id (adds the item to its release table; the user sends the email)" } } catch { }
    if (@($nx | Where-Object { $_ -match '^DONE' }).Count) {
        $ph2 = Read-ItemPhases $Id
        foreach ($uk in $script:PhaseUserOnly) { if ($ph2[$uk].status -ne 'done') { $gp = @(Get-PpmGateProblems $Id $uk); Write-Output "  USER STEP: $($script:PhaseList[$uk]) - hard stop, only with the user's OK$(if ($gp.Count) { '; first: ' + ($gp -join '; ') }) (tools\Pipeline.ps1 Phase -Id $Id -Set $uk -UserOk -Note `"user OK <time>`")"; break } }
    }
}
if ($Command -eq 'Next' -and @($nx | Where-Object { $_ -match '^(BLOCKED|DONE|PAUSED)' }).Count -eq 0) {
    Write-Output "  LOOP: for each NEXT line, do that stage in this conversation (load the matching skill from docs\CONTEXT-MAP.md). Start from RESULT: ASK or BLOCKED if one is already open."
}
