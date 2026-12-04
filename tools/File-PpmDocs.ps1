<#
.SYNOPSIS
  File a story's PPM documents in the team SharePoint folder with the standard names, update the release's master workbook and the story log.
.DESCRIPTION
  Layout (the team's existing structure, synced to this PC by OneDrive; the team folder is recorded by Show-TeamPpmFolder.ps1):
    <team folder>\PPM - TC + CR\<CODE> CY<yy> PI <nn>\<Mon YYYY>\CR | Manual Steps | TC | Test Attestation     (stories)
    <team folder>\PPM - TC + CR\<CODE> CY<yy> PI <nn>\Defects\                                               (defects: no subfolders)
  The release folder is the release month only (for example "Oct 2025", never a day). A new one is created from
  "Template for release folder" when it exists, otherwise with the four subfolders. Existing folders are never renamed or moved.
  File names (the original extension is kept; there is no hyphen after the letter):
    B123456_CR_<reviewer initials>   human code review          -> CR
    B123456_TC_<dev initials>        test case file             -> TC
    B123456_Manual_Steps             manual steps, if present   -> Manual Steps
    B123456_L6_Results               L6 test attestation, ONLY after the story is deployed to L6 -> Test Attestation
  Defects use the same names with D (D123456_CR_JC ...), all directly in the PI folder's "Defects" folder.
  -Stage Complete (default) files CR, TC and Manual Steps; -Stage L6 files the L6 results. Without -CrPath / -TcPath /
  -ManualPath / -L6Path the tool picks the newest file from the story's own folder in this kit (work\...\PPM\CodeReview,
  PPM\TestCases, ManualSteps, PPM\L6-Attestation). It never overwrites a different file that is already filed (add -Replace
  to replace the same-named file after the dev agrees) and never deletes anything. It reports what is missing.
  Master workbook (stories only): one .xlsx in the release folder root (default "<CODE> <Mon YYYY> Release.xlsx"; set
  config "ppmReleaseWorkbookName", tokens {TEAM} and {RELEASE}). One row per story with the kit's release-row columns
  (Get-ReleaseRow in _Common.ps1), upserted by Backlog Number; other rows are never removed and blank cells never erase
  existing values. Written directly as Open XML (no Excel or module needed); if the file is open or locked it is NOT
  changed (AGENT: RELEASE-WORKBOOK-LOCKED); if the xlsx cannot be written at all a CSV is written instead and reported.
  Missing row fields are listed, never invented. The release-table.html email output is unchanged.
  Story log: unless -NoLog, calls Update-StoryLog.ps1 (team\<CODE>\STORIES.md, public repo) with the facts.
  -Check reports the plan and what is already filed without writing anything. -XlsxOnly refreshes only the workbook row.
  Automatic (1.1.45): the pipeline (tools\Pipeline.ps1), Invoke-PpmFiling.ps1, Kit-Health and the daily run call this with
  -Auto when an item is due - nobody has to ask for it. Values already given are remembered in <item>\ppm-filing.json
  (PI, release, initials, title) so the dev is asked at most once. -Auto also replaces a filed copy the kit itself filed
  earlier (same hash as recorded) with a newer revision; anything else already filed is still never overwritten.
  Defaults: dev initials from the story's Developer decision; PI from the story's kit folder when that PI folder exists.
.PARAMETER Story
  B-123456 / B123456 / 123456 (story) or D-123456 (defect).
.PARAMETER Release
  Release month YYYY-MM or "Oct 2025" (a day is ignored). Default: the story log row, then the story's target release date.
.PARAMETER Pi
  PI such as "CY25 PI 05" (the team code is added). Default: the story log row. Otherwise the tool asks (AGENT: CONFIRM-PI).
.PARAMETER ReleaseFolder
  Use this exact folder name inside the PI folder (an existing day-named folder, or a name to create).
.EXAMPLE
  .\tools\File-PpmDocs.ps1 -Story B-123456 -Release 2025-10 -Pi 'CY25 PI 05' -Dev MP -Reviewer JC -Title 'Fix routing for reopened cases' -CrPath 'C:\tmp\review.docx' -TcPath 'C:\tmp\cases.xlsx'
  .\tools\File-PpmDocs.ps1 -Story B-123456 -Stage L6 -L6Path 'C:\tmp\l6.pdf'
  .\tools\File-PpmDocs.ps1 -Story B-123456 -Check
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Story,
    [string]$Release,
    [string]$Pi,
    [string]$ReleaseFolder,
    [ValidateSet('Complete', 'L6')][string]$Stage = 'Complete',
    [string]$CrPath,
    [string]$TcPath,
    [string]$ManualPath,
    [string]$L6Path,
    [string]$Dev,
    [string]$Reviewer,
    [string]$Title,
    [string]$Workbook,
    [switch]$Replace,
    [switch]$CreatePi,
    [switch]$CreateRelease,
    [switch]$NoLog,
    [switch]$NoXlsx,
    [switch]$XlsxOnly,
    [switch]$Check,
    [switch]$Auto
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
. "$PSScriptRoot\_Ppm.ps1"
. "$PSScriptRoot\_StoryLog.ps1"
. "$PSScriptRoot\_PpmAuto.ps1"

function Write-Msg([string]$t) { Write-Output $t }
function Stop-Ask([string]$tag, [string[]]$lines) {
    # keep the values already given (ppm-filing.json), so the next question is only about what is still missing
    if ($script:recReady -and -not $Check) {
        try {
            if ($script:devI) { $script:rec['dev'] = $script:devI }
            if ($script:revI) { $script:rec['reviewer'] = $script:revI }
            if ($Pi -and (ConvertTo-PiParts $Pi)) { $script:rec['pi'] = Get-PiShort (ConvertTo-PiParts $Pi) }
            if ($Release -and (ConvertTo-ReleaseInfo $Release)) { $script:rec['release'] = (ConvertTo-ReleaseInfo $Release).Key }
            if ($Title) { $script:rec['title'] = $Title }
            $script:rec['lastRun'] = (Get-Date).ToString('yyyy-MM-dd HH:mm'); $script:rec['lastResult'] = 'asked: ' + $tag
            Write-PpmFiling $script:sidDisp $script:rec
        } catch { }
    }
    Write-Msg ('AGENT: ' + $tag)
    foreach ($l in $lines) { Write-Msg $l }
    exit 1
}

$script:recReady = $false
$sid = ConvertTo-StoryId $Story
if (-not $sid) { Stop-Ask 'PPM-INPUT' @("Story '$Story' is not a valid ID. Use B-123456 (story) or D-123456 (defect).") }
$team = Get-PpmTeamCode
$isDefect = [bool]$sid.IsDefect

# --- the team folder
$teamFolder = Get-RecordedPpmFolder
$ppmRoot = ''
if ($teamFolder -and (Test-Path -LiteralPath $teamFolder -PathType Container)) { $ppmRoot = Get-PpmRoot $teamFolder }
if (-not $ppmRoot) {
    Write-Msg 'AGENT: SETUP-TEAM-PPM-FOLDER'
    Write-Msg 'The team SharePoint folder is not set up on this PC (or it no longer contains "PPM - TC + CR"). Nothing was filed. Run .\tools\Show-TeamPpmFolder.ps1 and walk the dev through its steps, then run this again.'
    exit 1
}

# --- what the kit and the story log already know
$logRel = Get-StoryLogRel $team
$logPath = Join-Kit ('team\' + $team + '\STORIES.md')
$logged = $null
if (Test-Path -LiteralPath $logPath) {
    try { $logged = Find-StoryEntry (ConvertFrom-StoryLog ([System.IO.File]::ReadAllText($logPath))) $sid.Display } catch { $logged = $null }
}
$itemDir = ''
try { $itemDir = Find-ItemDir $sid.Display } catch { $itemDir = '' }
$dec = $null
if ($itemDir) { try { $dec = Read-ItemDecisions $sid.Display } catch { $dec = $null } }
$rec = New-PpmFilingRecord
if ($itemDir) { $rec = Read-PpmFiling $sid.Display }
if (-not $Dev -and $rec['dev']) { $Dev = $rec['dev'] }
if (-not $Reviewer -and $rec['reviewer']) { $Reviewer = $rec['reviewer'] }
$piFromRec = $false
if (-not $Pi -and $rec['pi']) { $Pi = $rec['pi']; $piFromRec = $true }
if (-not $Release -and $rec['release']) { $Release = $rec['release'] }
if (-not $Title -and $rec['title']) { $Title = $rec['title'] }

$devI = ConvertTo-Initials $Dev
$revI = ConvertTo-Initials $Reviewer
if ($Dev -and -not $devI) { Stop-Ask 'PPM-INPUT' @("Dev initials '$Dev' must be 2 to 4 letters.") }
if ($Reviewer -and -not $revI) { Stop-Ask 'PPM-INPUT' @("Reviewer initials '$Reviewer' must be 2 to 4 letters.") }
if (-not $devI -and $logged -and $logged.Row['Dev'] -match '^[A-Z]{2,4}$') { $devI = $logged.Row['Dev'] }
if (-not $revI -and $logged -and $logged.Row['Reviewer'] -match '^[A-Z]{2,4}$') { $revI = $logged.Row['Reviewer'] }
if (-not $devI -and $dec -and $dec.developerName.value) {
    # the story's Developer decision ("First Last" -> FL, or initials as given)
    $dn = ([string]$dec.developerName.value).Trim()
    $devI = ConvertTo-Initials $dn
    if (-not $devI) { $w = @($dn -split '[\s.,_-]+' | Where-Object { $_ -match '^[A-Za-z]' }); if ($w.Count -ge 2 -and $w.Count -le 4) { $devI = ConvertTo-Initials ((@($w | ForEach-Object { $_.Substring(0, 1) })) -join '') } }
}
$script:sidDisp = $sid.Display
$script:recReady = [bool]$itemDir

# --- release month (stories need the folder; defects only need it for the log)
$relInfo = $null
if ($Release) {
    $relInfo = ConvertTo-ReleaseInfo $Release
    if (-not $relInfo) { Stop-Ask 'PPM-INPUT' @("Release '$Release' is not a month. Use YYYY-MM or 'Oct 2025'.") }
} elseif ($logged) {
    $relInfo = ConvertTo-ReleaseInfo $logged.Release
} elseif ($dec -and $dec.targetReleaseDate.value) {
    $relInfo = ConvertTo-ReleaseInfo $dec.targetReleaseDate.value
}
if (-not $relInfo -and -not $isDefect) {
    Stop-Ask 'ASK-RELEASE' @('Which release month is this story in (year and month only, for example 2025-10)? The story has no target release date and is not in the story log yet. Ask the dev, then re-run with -Release YYYY-MM.')
}

# --- PI folder
$piParts = $null
$piSource = ''
if ($Pi) {
    $piParts = ConvertTo-PiParts $Pi
    if (-not $piParts) { Stop-Ask 'PPM-INPUT' @("PI '$Pi' is not like 'CY25 PI 05'.") }
    $piSource = $(if ($piFromRec) { 'the earlier answer (ppm-filing.json)' } else { 'given' })
} elseif ($logged -and $logged.Row['PI'] -and $logged.Row['PI'] -ne '-') {
    $piParts = ConvertTo-PiParts $logged.Row['PI']
    $piSource = 'story log'
}
$existingPis = @(Get-PpmPiFolders $ppmRoot $team)
if (-not $piParts -and $itemDir) {
    # the story's own kit folder (work\<Team>\CY25-PI.05\...) - used when that PI folder already exists on SharePoint
    $m = [regex]::Match($itemDir, '(?i)CY\d{2,4}[-._ ]*PI[ ._-]*\d{1,2}')
    if ($m.Success) { $kp = ConvertTo-PiParts $m.Value; if ($kp -and (Find-ChildDir $ppmRoot (Get-PiFolderName $team $kp))) { $piParts = $kp; $piSource = 'the story''s kit folder' } }
}
$piDir = ''
if ($piParts) {
    $piName = Get-PiFolderName $team $piParts
    $piDir = Find-ChildDir $ppmRoot $piName
    if (-not $piDir -and $CreatePi -and -not $Check) {
        $piDir = Join-Path $ppmRoot $piName
        New-Item -ItemType Directory -Path $piDir -Force | Out-Null
        Write-Msg ('[PPM] Created PI folder: ' + $piDir)
    }
}
if (-not $piDir) {
    $lines = @()
    if ($piParts) { $lines += ('The PI folder "' + (Get-PiFolderName $team $piParts) + '" does not exist under PPM - TC + CR. Never create a PI folder unless the dev says so (-CreatePi).') }
    else { $lines += 'Which PI is this story in? It cannot be derived. Ask the dev (for example "CY25 PI 05"), then re-run with -Pi.' }
    if ($existingPis.Count) { $lines += ('Existing PI folders: ' + ((@($existingPis | ForEach-Object { $_.Name })) -join ', ') + '. Most recent: ' + $existingPis[$existingPis.Count - 1].Name + '.') }
    if ($itemDir) {
        $hint = ''
        $m = [regex]::Match($itemDir, '(?i)CY\d{2,4}[-._ ]*PI[ ._-]*\d{1,2}')
        if ($m.Success) { $hint = $m.Value }
        if ($hint) { $lines += ('This story''s kit folder is under PI "' + $hint + '" (a hint only; confirm it with the dev).') }
    }
    Stop-Ask 'CONFIRM-PI' $lines
}
$piShort = Get-PiShort (ConvertTo-PiParts (Split-Path -Leaf $piDir))

# --- target folders
$relDir = ''
$relName = ''
$defectsDir = ''
if ($isDefect) {
    $defectsDir = Find-ChildDir $piDir 'Defects'
    if (-not $defectsDir) { Stop-Ask 'CONFIRM-DEFECTS-FOLDER' @('The PI folder has no "Defects" folder: ' + $piDir + '. Defect docs go straight into it (no subfolders). Ask the dev; this tool does not create it.') }
} else {
    $rd = Resolve-ReleaseDir $piDir $relInfo $ReleaseFolder
    if ($rd.Status -eq 'CONFIRM' -and -not $CreateRelease) {
        Stop-Ask 'CONFIRM-RELEASE-FOLDER' @(('The PI folder has no "' + $relInfo.Folder + '" folder, but it has day-named folder(s) for that month: ' + ($rd.Others -join ', ') + '.'),
            ('Releases are grouped by month. Ask the dev: file into one of those (re-run with -ReleaseFolder ''<name>'') or create "' + $relInfo.Folder + '" (re-run with -CreateRelease).'))
    }
    if ($rd.Status -eq 'FOUND') { $relDir = $rd.Path; $relName = $rd.Name }
    else {
        $relName = $rd.Name
        if ($Check) { $relDir = '' }
        else {
            $nr = New-ReleaseDir $ppmRoot $piDir $relName
            $relDir = $nr.Path
            $how = 'with the four subfolders'
            if ($nr.FromTemplate) { $how = 'from "' + $script:PpmTemplateName + '"' }
            Write-Msg ('[PPM] Created release folder ' + $how + ': ' + $relDir)
        }
    }
    # make sure the four subfolders exist (an older release folder may lack one)
    if ($relDir -and -not $Check) {
        foreach ($s in $script:PpmReleaseSubfolders) { if (-not (Find-ChildDir $relDir $s)) { New-Item -ItemType Directory -Path (Join-Path $relDir $s) -Force | Out-Null } }
    }
}

function Get-TargetDir([string]$type) {
    if ($isDefect) { return $defectsDir }
    $sub = (Get-DocSpec $type $sid 'XX' 'XX').Sub
    if (-not $relDir) { return '' }
    $d = Find-ChildDir $relDir $sub
    if ($d) { return $d }
    return (Join-Path $relDir $sub)
}

# --- sources
function Get-LatestPpmFile([string]$sub) {
    if (-not $itemDir) { return '' }
    $f = @(Get-PpmFiles $itemDir $sub | Sort-Object LastWriteTime -Descending)
    if ($f.Count) { return $f[0].FullName }
    return ''
}
$types = @()
if ($Stage -eq 'Complete') { $types = @('CR', 'TC', 'MS') } else { $types = @('L6') }
$explicit = @{ CR = $CrPath; TC = $TcPath; MS = $ManualPath; L6 = $L6Path }
$autoSub = @{ CR = 'PPM\CodeReview'; TC = 'PPM\TestCases'; MS = 'ManualSteps'; L6 = 'PPM\L6-Attestation' }
$todo = New-Object System.Collections.Generic.List[object]
foreach ($t in @('CR', 'TC', 'MS', 'L6')) {
    $src = ''
    if ($explicit[$t]) {
        $src = $explicit[$t].Trim().Trim('"').Trim("'")
        if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { Stop-Ask 'PPM-INPUT' @("The $t source file does not exist: $src") }
    } elseif ($types -contains $t) {
        $src = Get-LatestPpmFile $autoSub[$t]
    }
    $todo.Add(@{ Type = $t; Source = $src })
}
$missingInit = @()
foreach ($x in $todo) {
    if (-not $x.Source) { continue }
    if ($x.Type -eq 'CR' -and -not $revI) { $missingInit += 'reviewer initials (for B..._CR_<initials>)' }
    if ($x.Type -eq 'TC' -and -not $devI) { $missingInit += 'dev initials (for B..._TC_<initials>)' }
}
if ($missingInit.Count -and -not $XlsxOnly) {
    Stop-Ask 'ASK-INITIALS' @(('Ask the dev for: ' + ($missingInit -join ' and ') + ' (2 to 4 letters). Nothing was filed. Then re-run with -Dev and/or -Reviewer.'))
}

Write-Msg ('[PPM] Story ' + $sid.Display + ' (' + $(if ($isDefect) { 'defect' } else { 'story' }) + '), PI folder: ' + $piDir + $(if ($piSource) { ' (PI from ' + $piSource + ')' } else { '' }))
if ($isDefect) { Write-Msg ('[PPM] Defect docs go straight into: ' + $defectsDir) }
else { Write-Msg ('[PPM] Release folder: ' + $(if ($relDir) { $relDir } else { (Join-Path $piDir $relName) + ' (would be created)' })) }

# --- file the documents
$statusByType = @{}
if (-not $XlsxOnly) {
    foreach ($x in $todo) {
        $t = $x.Type
        $spec = Get-DocSpec $t $sid $devI $revI
        $dir = Get-TargetDir $t
        if (-not $x.Source) { $statusByType[$t] = 'NO-SOURCE'; continue }
        if ($spec.ContainsKey('Missing')) { $statusByType[$t] = 'NO-INITIALS'; continue }
        if ($Check) {
            $ext = [System.IO.Path]::GetExtension($x.Source)
            $dest = Join-Path $dir ($spec.Stem + $ext)
            $state = 'would file'
            if (Test-Path -LiteralPath $dest) { $state = 'already filed' }
            Write-Msg ('[PPM] ' + $t + ': ' + $state + ' -> ' + $dest + '   (source: ' + $x.Source + ')')
            continue
        }
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $own = $false
        if ($Auto -and -not $Replace) {
            # replace only a copy the kit filed itself (its hash is recorded) - a newer revision of the same doc
            $sk = 'complete'; if ($t -eq 'L6') { $sk = 'l6' }
            $dest0 = Join-Path $dir ($spec.Stem + [System.IO.Path]::GetExtension($x.Source))
            $rs = $rec[$sk]
            if ($rs -and $rs.Count -and $rs['targets'].ContainsKey($t) -and (Test-Path -LiteralPath $dest0)) {
                try { if ((Get-FileHashText $dest0) -eq [string]$rs['targets'][$t]) { $own = $true } } catch { $own = $false }
            }
        }
        $r = Copy-PpmDoc -Source $x.Source -TargetDir $dir -Spec $spec -Replace:($Replace -or $own)
        $x['Target'] = $r.Target
        $statusByType[$t] = $r.Status
        $line = '[PPM] ' + $t + ': ' + $r.Status + ' -> ' + $r.Target + '   (source: ' + $x.Source + ')'
        if ($r.Note) { $line += ' ' + $r.Note }
        Write-Msg $line
        if ($r.Status -eq 'EXISTS-DIFFERENT') { Write-Msg ('       A different file with that name is already filed. It was NOT overwritten. Ask the dev; replace it with -Replace only if they agree (SharePoint normally keeps the earlier version in its version history).') }
        if ($r.Status -eq 'EXISTS-OTHER-NAME') { Write-Msg ('       Same kind of document already filed under another name: ' + ($r.Others -join ', ') + '. Nothing was copied. Ask the dev (-Replace adds the new file and leaves the old one).') }
        if ($r.Status -eq 'ERROR') { Write-Msg ('       Could not copy: ' + $r.Note) }
    }
}

# --- what is filed now, and what is missing
$present = @{}
foreach ($t in @('CR', 'TC', 'MS', 'L6')) {
    $spec = Get-DocSpec $t $sid 'XX' 'XX'
    $dir = ''
    if ($isDefect) { $dir = $defectsDir } elseif ($relDir) { $dir = Find-ChildDir $relDir $spec.Sub }
    $present[$t] = @(Get-FiledDocNames $dir $spec.Pattern)
}
$expect = @('CR', 'TC')
if ($Stage -eq 'L6') { $expect += 'L6' }
$manualExpected = $false
if ($dec -and $dec.manualSteps.value -eq 'yes') { $manualExpected = $true }
if ($manualExpected) { $expect += 'MS' }
$labels = @{ CR = 'human code review (CR)'; TC = 'test case file (TC)'; MS = 'manual steps (flagged as needed on the story)'; L6 = 'L6 test attestation' }
$missing = @($expect | Where-Object { $present[$_].Count -eq 0 })
foreach ($m in $missing) {
    $why = 'no source file found'
    if ($m -eq 'CR') { $why = 'no source file found; the human code review is written by a person, ask the dev for the file' }
    Write-Msg ('[PPM] MISSING: ' + $labels[$m] + ' - ' + $why)
}
if ($Stage -eq 'Complete' -and $present['L6'].Count -eq 0) { Write-Msg '[PPM] Note: the L6 test attestation (B..._L6_Results) is filed only after the item is deployed to L6: save it in the story''s PPM\L6-Attestation folder and the kit files it on its own (-Stage L6).' }
if ($Check) {
    foreach ($t in @('CR', 'TC', 'MS', 'L6')) { Write-Msg ('[PPM] Filed now ' + $t + ': ' + $(if ($present[$t].Count) { $present[$t] -join ', ' } else { '(none)' })) }
    Write-Msg '[PPM] Check only: nothing was written.'
    exit 0
}

# --- master workbook (stories only)
$xlsxLine = ''
$pendingNow = New-Object System.Collections.Generic.List[string]
if (-not $isDefect -and -not $NoXlsx -and $relDir) {
    $row = $null
    $rowMissing = @()
    if ($itemDir -and (Test-PhaseItem $sid.Display)) {
        try {
            $rr = Update-ReleaseRow -Id $sid.Display -Agent 'ppm'
            if (-not $rr.ok -and $rr.warn) { Write-Msg ('[PPM] ' + $rr.warn) }
            $g = Get-ReleaseRow $sid.Display
            $row = $g.row
            $rowMissing = @($g.missing)
        } catch { Write-Msg ('[PPM] Could not build the row from the kit item (' + $_.Exception.Message + '); using what is known.'); $row = $null }
    }
    if (-not $row) {
        $row = [ordered]@{}
        foreach ($c in $script:ReleaseColumns) { $row[$c] = '' }
        $row['Backlog Number'] = $sid.Display
        $row['Team'] = $team
        $row['Env'] = 'L6'
        $rowMissing = @($script:ReleaseColumns | Where-Object { -not $row[$_] -and $script:ReleaseOptional -notcontains $_ -and $_ -ne 'Product Name' -and $_ -ne 'Team' })
        $rowMissing += 'item folder in this kit (row built from filed documents only)'
    }
    # the kit's team code (config team) fills the product name and Team when no V1 team code is saved
    if (-not $row['Team']) { $row['Team'] = $team }
    if (-not $row['Product Name'] -and $row['Product version']) {
        $row['Product Name'] = 'EBS_' + $team + '_' + $sid.Num + ' ' + [string][char]0x2022 + ' ' + $row['Product version']
    }
    $rowMissing = @($rowMissing | Where-Object { $_ -ne 'team code' -or -not $row['Product Name'] })
    # the filed names on SharePoint are what the release table should list
    $ppm = @($present['CR'] + $present['TC'])
    if ($ppm.Count) { $row['PPM Docs'] = ($ppm -join '; ') }
    if ($present['L6'].Count) { $row['L6 Test Results Docs'] = ($present['L6'] -join '; ') }
    if ($present['MS'].Count) { $row['Manual Steps (Yes or No)'] = 'Yes' }
    $rowMissing = @($rowMissing | Where-Object { $_ })
    $stillMissing = New-Object System.Collections.Generic.List[string]
    foreach ($m in $rowMissing) {
        if ($m -eq 'PPM Docs' -and $row['PPM Docs']) { continue }
        if ($m -eq 'L6 Test Results Docs' -and $row['L6 Test Results Docs']) { continue }
        $stillMissing.Add($m)
    }
    $wbName = $Workbook
    $u = Update-ReleaseWorkbook -ReleaseDir $relDir -Team $team -ReleaseFolder $relInfo.Folder -Row $row -WorkbookName $wbName
    switch ($u.Status) {
        'OK' { Write-Msg ('[PPM] Release workbook ' + $u.Action + ' row ' + $sid.Display + ' (' + $u.Rows + ' row(s)): ' + $u.Path) }
        'LOCKED' {
            $pendingNow.Add('xlsx:' + $Stage)
            Write-Msg 'AGENT: RELEASE-WORKBOOK-LOCKED'
            Write-Msg ('The release workbook is open in Excel or being synced, so it was NOT changed: ' + $u.Path + '. Do not hand this to the dev: the kit retries on its own on the next Pipeline run, Kit-Health or the daily run (recorded as pending in ppm-filing.json).')
        }
        'CONFIRM' { Write-Msg 'AGENT: CONFIRM-RELEASE-WORKBOOK'; Write-Msg $u.Message }
        'CSV' { Write-Msg 'AGENT: RELEASE-WORKBOOK-CSV'; Write-Msg ('Tell the dev: ' + $u.Message + ': ' + $u.Path + '. The .xlsx was not created.') }
        default { $pendingNow.Add('xlsx:' + $Stage); Write-Msg 'AGENT: RELEASE-WORKBOOK-ERROR'; Write-Msg ('The release workbook was not updated: ' + $u.Message + ' (retried automatically on the next run).') }
    }
    if ($stillMissing.Count) {
        Write-Msg ('[PPM] RELEASE ROW ' + $sid.Display + ': missing ' + ($stillMissing -join ', ') + '. Left blank (never invented). Ask the dev, record them with tools\Pipeline.ps1 Set -Id ' + $sid.Display + ' ..., then run this again with -XlsxOnly.')
    }
} elseif ($isDefect) {
    Write-Msg '[PPM] Defects have no release folder, so no row is added to a release workbook.'
}

# --- story log
if (-not $NoLog -and -not $XlsxOnly) {
    if (-not $relInfo) {
        Write-Msg '[PPM] Story log not updated: no release month is known for this defect. Re-run with -Release YYYY-MM.'
    } else {
        $sl = @{ Story = $sid.Display; Release = $relInfo.Key; Pi = $piShort }
        if ($Title) { $sl['Title'] = $Title }
        if ($devI) { $sl['Dev'] = $devI }
        if ($revI) { $sl['Reviewer'] = $revI }
        if ($present['CR'].Count) { $sl['Cr'] = 'yes' }
        if ($present['TC'].Count) { $sl['Tc'] = 'yes' }
        if ($present['MS'].Count) { $sl['Manual'] = 'yes' } elseif ($manualExpected) { $sl['Manual'] = 'pending' }
        if ($present['L6'].Count) { $sl['L6'] = 'yes' }
        if ($Stage -eq 'L6' -and $present['L6'].Count) { $sl['Status'] = 'L6 filed' }
        elseif ($Stage -eq 'Complete' -and $present['CR'].Count -and $present['TC'].Count) { $sl['Status'] = 'Complete' }
        elseif (-not $logged) { $sl['Status'] = 'In progress' }
        if (-not $Title -and -not $logged) {
            Write-Msg 'AGENT: STORY-LOG-TITLE'
            Write-Msg ('[PPM] No title yet for the story log. Write a short neutral title yourself (sentence case, no names, customers, hosts or numbers; do not ask the dev) and run: .\tools\Update-StoryLog.ps1 -Story ' + $sid.Display + ' -Title ''...''')
        }
        $global:LASTEXITCODE = 0
        $slOut = @(& (Join-Path $PSScriptRoot 'Update-StoryLog.ps1') @sl 2>&1 | ForEach-Object { [string]$_ })
        $slCode = $LASTEXITCODE
        foreach ($l in $slOut) { Write-Msg $l }
        if ($slCode -ne 0) {
            if (@($slOut | Where-Object { $_ -match '^AGENT: STORY-LOG-BLOCKED' }).Count) { Write-Msg '[PPM] The story log entry was blocked by the public-repo check: rewrite the title (or the flagged value) yourself and re-run Update-StoryLog.ps1; the docs and workbook are already filed.' }
            else { $pendingNow.Add('log:' + $Stage); Write-Msg '[PPM] Story log not pushed; the kit retries on its own on the next run.' }
        }
    }
}

# --- remember what was filed (local <item>\ppm-filing.json) so the pipeline knows it is done and never asks twice
if ($itemDir -and -not $Check) {
    if ($Pi -or $piShort) { $rec['pi'] = $piShort }
    if ($relInfo) { $rec['release'] = $relInfo.Key }
    if ($devI) { $rec['dev'] = $devI }
    if ($revI) { $rec['reviewer'] = $revI }
    if ($Title) { $rec['title'] = $Title }
    $okSt = @('FILED', 'UNCHANGED', 'REPLACED')
    function Get-DoneSlot([string[]]$tps) {
        $slot = @{ at = (Get-Date).ToString('yyyy-MM-dd HH:mm'); files = @{}; targets = @{} }
        foreach ($x in $todo) {
            if ($tps -notcontains $x.Type -or -not $x.Source) { continue }
            if ($okSt -notcontains [string]$statusByType[$x.Type]) { return $null }
            $slot.files[$x.Type] = Get-FileHashText $x.Source
            if ($x.ContainsKey('Target') -and $x['Target'] -and (Test-Path -LiteralPath $x['Target'])) { $slot.targets[$x.Type] = Get-FileHashText $x['Target'] }
        }
        return $slot
    }
    $summary = ''
    if (-not $XlsxOnly) {
        if ($Stage -eq 'Complete') {
            $need = @('CR', 'TC'); if ($manualExpected) { $need += 'MS' }
            $srcAll = (@($need | Where-Object { $t0 = $_; -not (@($todo | Where-Object { $_.Type -eq $t0 -and $_.Source }).Count) }).Count -eq 0)
            $slot = $null
            if ($srcAll) { $slot = Get-DoneSlot @('CR', 'TC', 'MS') }
            if ($slot) { $rec['complete'] = $slot; $summary = 'complete filed' } else { $summary = 'complete NOT filed' }
        } else {
            $slot = $null
            if (@($todo | Where-Object { $_.Type -eq 'L6' -and $_.Source }).Count) { $slot = Get-DoneSlot @('L6') }
            if ($slot) { $rec['l6'] = $slot; $summary = 'L6 filed' } else { $summary = 'L6 NOT filed' }
        }
    }
    $keep = @(@($rec['pending']) | Where-Object { $_ -and $_ -notlike ('*:' + $Stage) })
    $rec['pending'] = @($keep + @($pendingNow.ToArray()) | Select-Object -Unique)
    $rec['lastRun'] = (Get-Date).ToString('yyyy-MM-dd HH:mm')
    $rec['lastResult'] = ($summary + $(if ($pendingNow.Count) { '; pending ' + ($pendingNow -join ', ') } else { '' })).Trim('; ')
    try { Write-PpmFiling $sid.Display $rec } catch { Write-Msg ('[PPM] Could not write ppm-filing.json: ' + $_.Exception.Message) }
    if ($summary -like '*NOT filed') { exit 1 }
}
exit 0
