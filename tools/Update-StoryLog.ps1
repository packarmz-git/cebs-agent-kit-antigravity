<#
.SYNOPSIS
  Add or update a story (or defect) in this clone's team story log, team\<CODE>\STORIES.md, then commit and push that file only.
.DESCRIPTION
  The agent keeps a list of the stories each team member worked, grouped by release (year and month only, for
  example "## 2025-10 (Oct 2025)"). One row per story: ID (B-123456), a short neutral title, dev initials,
  reviewer initials, PI (CY25 PI 05), status, and which PPM docs are filed (CR, TC, Manual, L6).
  Call it when a story is complete (status Complete) and again when the L6 results are filed (-L6 yes).
  /file-ppm-docs (tools\File-PpmDocs.ps1) calls it for you after filing the documents.
  Edits only team\<CODE>\STORIES.md for the team code in kit config (config.json team, default PP).
  The repository is PUBLIC: before anything is written, the same public-repo safety check as
  Update-TeamScope.ps1 runs on the new row and blocks passwords/tokens, host names/IPs, customer data
  (tracking numbers, emails, phones, names beyond initials) and long pasted text. Write the title in sentence
  case (only the first word capitalized); two capitalized words in a row look like a person's name and are blocked.
  Pushes to main with the dev's own git credentials. If another agent pushed first, the edit is redone on the new
  main. If the push to main is rejected (no write access), it pushes branch stories/<CODE>-<date> and prints a
  GitHub compare URL for a pull request. Never force-pushes; never commits anything but that one path.
  -DryRun shows the row and the safety result without writing. -Show prints the log (add -Member <initials> to filter).
.PARAMETER Story
  Story or defect ID: B-123456, B123456 or 123456 (a story). Defects: D-123456.
.PARAMETER Release
  Release month: YYYY-MM, or "Oct 2025". A day, if given, is dropped. Required for a new row.
.PARAMETER Pi
  PI, for example "CY25 PI 05" (a leading team code is accepted).
.PARAMETER Status
  In progress | Complete | L6 filed | Released. A lower status never replaces a higher one unless -ForceStatus.
.PARAMETER Cr
  yes | no | n/a | pending (same for -Tc, -Manual, -L6).
.EXAMPLE
  .\tools\Update-StoryLog.ps1 -Story B-123456 -Title 'Fix routing for reopened cases' -Release 2025-10 -Pi 'CY25 PI 05' -Dev MP -Reviewer JC -Status Complete -Cr yes -Tc yes
  .\tools\Update-StoryLog.ps1 -Story B-123456 -L6 yes
  .\tools\Update-StoryLog.ps1 -Show -Member MP
#>
[CmdletBinding()]
param(
    [string]$Story,
    [string]$Title,
    [string]$Release,
    [string]$Pi,
    [string]$Dev,
    [string]$Reviewer,
    [ValidateSet('', 'In progress', 'Complete', 'L6 filed', 'Released')][string]$Status = '',
    [ValidateSet('', 'yes', 'no', 'n/a', 'pending')][string]$Cr = '',
    [ValidateSet('', 'yes', 'no', 'n/a', 'pending')][string]$Tc = '',
    [ValidateSet('', 'yes', 'no', 'n/a', 'pending')][string]$Manual = '',
    [ValidateSet('', 'yes', 'no', 'n/a', 'pending')][string]$L6 = '',
    [string]$Message,
    [switch]$Remove,
    [switch]$ForceStatus,
    [switch]$DryRun,
    [switch]$Show,
    [string]$Member
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
. "$PSScriptRoot\_RepoPublish.ps1"
. "$PSScriptRoot\_Ppm.ps1"
. "$PSScriptRoot\_StoryLog.ps1"

$team = Get-PpmTeamCode
$rel = Get-StoryLogRel $team
$logPath = Join-Kit ('team\' + $team + '\STORIES.md')
$teamName = Get-StoryLogTeamName $team

if ($Show) {
    if (-not (Test-Path -LiteralPath $logPath)) { Write-Msg ("[Kit] No story log yet ($rel)."); exit 0 }
    $doc = ConvertFrom-StoryLog ([System.IO.File]::ReadAllText($logPath))
    $mem = ''
    if ($Member) { $mem = ConvertTo-Initials $Member }
    foreach ($k in @($doc.Sections.Keys | Sort-Object -Descending)) {
        foreach ($r in $doc.Sections[$k].Rows) {
            if ($mem -and $r['Dev'] -ne $mem -and $r['Reviewer'] -ne $mem) { continue }
            Write-Msg ($k + ' | ' + ((@($script:StoryLogCols | ForEach-Object { [string]$r[$_] })) -join ' | '))
        }
    }
    exit 0
}

$sid = ConvertTo-StoryId $Story
if (-not $sid) {
    Write-Msg 'AGENT: STORY-LOG-INPUT'
    Write-Msg "Story '$Story' is not a valid ID. Use B-123456 (story) or D-123456 (defect)."
    exit 1
}

$change = @{}
$ttl = Clean-StoryTitle $Title
if ($ttl) { $change['Title'] = $ttl }
$d = ''; if ($Dev) { $d = ConvertTo-Initials $Dev; if (-not $d) { Write-Msg 'AGENT: STORY-LOG-INPUT'; Write-Msg "Dev initials '$Dev' must be 2 to 4 letters."; exit 1 } }
$rv = ''; if ($Reviewer) { $rv = ConvertTo-Initials $Reviewer; if (-not $rv) { Write-Msg 'AGENT: STORY-LOG-INPUT'; Write-Msg "Reviewer initials '$Reviewer' must be 2 to 4 letters."; exit 1 } }
if ($d) { $change['Dev'] = $d }
if ($rv) { $change['Reviewer'] = $rv }
if ($Pi) {
    $pp = ConvertTo-PiParts $Pi
    if (-not $pp) { Write-Msg 'AGENT: STORY-LOG-INPUT'; Write-Msg "PI '$Pi' is not like 'CY25 PI 05'."; exit 1 }
    $change['Pi'] = (Get-PiShort $pp)
}
if ($Release) {
    $ri = ConvertTo-ReleaseInfo $Release
    if (-not $ri) { Write-Msg 'AGENT: STORY-LOG-INPUT'; Write-Msg "Release '$Release' is not a month. Use YYYY-MM or 'Oct 2025'."; exit 1 }
    $change['Release'] = $ri.Key
    $change['ReleaseHeading'] = ('## ' + $ri.Heading)
}
if ($Status) { $change['Status'] = $Status }
if ($Cr) { $change['Cr'] = $Cr }
if ($Tc) { $change['Tc'] = $Tc }
if ($Manual) { $change['Manual'] = $Manual }
if ($L6) { $change['L6'] = $L6 }

$sidDisplay = $sid.Display
$script:SlResult = $null
$script:SlError = ''
$editBlock = {
    param($old)
    if ($Remove) {
        $r = Remove-StoryEntry $old $sidDisplay
        $script:SlResult = @{ Action = 'removed'; Row = $null; Release = ''; Found = $r.Found }
        return $r.Text
    }
    $r = Set-StoryEntry -Text $old -Display $sidDisplay -Change $change -Team $team -TeamName $teamName -ForceStatus:$ForceStatus
    if ($r.Error) { $script:SlError = $r.Error; return $old }
    $script:SlResult = $r
    return $r.Text
}
$checkBlock = {
    param($old, $new)
    if ($Remove) { return @() }
    $row = $script:SlResult.Row
    $txt = Format-StoryRowText $row
    return @(Find-SafetyIssues ('+' + $txt))
}

if ($DryRun) {
    $oldText = ''
    if (Test-Path -LiteralPath $logPath) { $oldText = [System.IO.File]::ReadAllText($logPath) }
    [void](& $editBlock $oldText)
    if ($script:SlError) { Write-Msg 'AGENT: STORY-LOG-INPUT'; Write-Msg $script:SlError; exit 1 }
    if ($Remove) { Write-Msg "[Kit] Dry run: would remove $sidDisplay from $rel (found: $($script:SlResult.Found))."; exit 0 }
    $issues = @(& $checkBlock $oldText '')
    Write-Msg ("[Kit] Dry run: $($script:SlResult.Action) in release $($script:SlResult.Release) of ${rel}:")
    Write-Msg (Format-StoryRowText $script:SlResult.Row)
    if ($issues.Count) {
        Write-Msg 'AGENT: STORY-LOG-BLOCKED'
        foreach ($it in $issues) { Write-Msg ('- [' + $it.Reason + '] ' + $it.Excerpt) }
        exit 1
    }
    Write-Msg '[Kit] Safety check passed. Nothing was written.'
    exit 0
}

$msg = ([string]$Message).Trim()
if (-not $msg) {
    if ($Remove) { $msg = "Update team $team story log: remove $sidDisplay." }
    else { $msg = "Update team $team story log: $sidDisplay." }
}
$pub = Publish-RepoFile -RelPosix $rel -Edit $editBlock -Message $msg -BranchPrefix ("stories/$team") -Check $checkBlock
if ($script:SlError) {
    Write-Msg 'AGENT: STORY-LOG-INPUT'
    Write-Msg $script:SlError
    exit 1
}
switch ($pub.Status) {
    'PUSHED' {
        Write-Msg 'AGENT: STORY-LOG-PUSHED'
        if ($script:SlResult -and $script:SlResult.Row) { Write-Msg ("Story log row ($($script:SlResult.Action), release $($script:SlResult.Release)): " + (Format-StoryRowText $script:SlResult.Row)) }
        Write-Msg ("Pushed $rel to origin/main. Other agents get it on their next pull or daily kit update.")
        exit 0
    }
    'PR' {
        Write-Msg 'AGENT: STORY-LOG-PR'
        Write-Msg $pub.Message
        if ($pub.Compare) { Write-Msg ("Tell the dev to open a pull request: " + $pub.Compare) }
        else { Write-Msg ("Tell the dev to open a pull request from branch $($pub.Branch) into main.") }
        Write-Msg 'Developers need write access to the repo to push directly to main; otherwise this PR fallback is the path.'
        exit 0
    }
    'UNCHANGED' { Write-Msg 'AGENT: STORY-LOG-UNCHANGED'; Write-Msg $pub.Message; exit 0 }
    'BLOCKED' {
        Write-Msg 'AGENT: STORY-LOG-BLOCKED'
        Write-Msg 'The story log row was not written. Public-repo safety check failed:'
        $seen = New-Object System.Collections.Generic.HashSet[string]
        foreach ($it in $pub.Issues) { $line = ('- [' + $it.Reason + '] ' + $it.Excerpt); if ($seen.Add($line)) { Write-Msg $line } }
        Write-Msg 'Shorten or rewrite the title (short neutral title in sentence case, initials only for people) and run the command again.'
        exit 1
    }
    default {
        Write-Msg 'AGENT: STORY-LOG-GIT'
        Write-Msg $pub.Message
        exit 1
    }
}
