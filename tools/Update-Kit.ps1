<#
.SYNOPSIS
  Update this kit from git (fast-forward only) and rebuild the local primers when those files changed (never modifies tracked files).
.DESCRIPTION
  For a clone of the kit repo. Never stashes, never touches gitignored files (config.json, local/, work/,
  per-user memory, GEMINI.md, dashboard, feedback outputs). If tracked files have local changes, the pull
  is refused and the script stops so you can deal with them.
  -Check   fetch and report: branch, last successful update, whether the clone is behind the remote. No pull.
  (default) fetch, git pull --ff-only, print the commits and files that changed, then rebuild
           local\instructions primers (gitignored) when the knowledge base, skills, tools or docs changed.
  After a successful run (including "already up to date") the stamp local\.last-kit-update is written.
  The script then runs Apply-KitActions.ps1 so the agent sees any pending Actions for agents from CHANGES.md,
  and reports whether the daily kit-update automation exists and is enabled (or still paused).
.EXAMPLE
  .\tools\Update-Kit.ps1
  .\tools\Update-Kit.ps1 -Check
#>
param([switch]$Check)
$ErrorActionPreference = 'Continue'
$kit = Split-Path -Parent $PSScriptRoot
$stamp = Join-Path $kit 'local\.last-kit-update'
. "$PSScriptRoot\_KitRepo.ps1"
$remoteUrl = $script:KitRepoUrl   # 1.1.47: private repo on the FedEx managed GitHub account
$staleHours = 24

function Write-Msg([string]$t) { Write-Output $t }
function Invoke-Git {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$GitArgs)
    $saved = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = & git -C $kit @GitArgs 2>&1
    $script:GitExit = $LASTEXITCODE
    $ErrorActionPreference = $saved
    if ($null -eq $out) { return @() }
    return @($out | ForEach-Object { "$_" })
}
function Get-GitExe {
    $cmd = Get-Command git -ErrorAction SilentlyContinue
    if ($cmd) { return $true }
    Write-Msg 'git was not found on PATH. Install Git for Windows, then re-run.'
    return $false
}
function Get-LastStamp {
    if (Test-Path -LiteralPath $stamp) {
        try {
            $raw = [System.IO.File]::ReadAllText($stamp)
            $when = $null
            if ($raw -match '(?m)^when=(.+)$') { $when = $Matches[1].Trim() }
            $sha = $null
            if ($raw -match '(?m)^commit=(.+)$') { $sha = $Matches[1].Trim() }
            return @{ When = $when; Commit = $sha }
        } catch { return $null }
    }
    return $null
}
function Show-KitActions {
    $apply = Join-Path $PSScriptRoot 'Apply-KitActions.ps1'
    if (Test-Path -LiteralPath $apply) {
        try {
            & $apply 2>&1 | ForEach-Object { Write-Msg ("$_") }
        } catch {
            Write-Msg ("WARNING: Apply-KitActions.ps1 skipped: " + $_.Exception.Message)
        }
    }
    $lib = Join-Path $PSScriptRoot '_DailyAutomation.ps1'
    if (Test-Path -LiteralPath $lib) {
        try {
            . $lib
            Show-DailyKitUpdateAutomationStatus | ForEach-Object { Write-Msg ("$_") }
        } catch {
            Write-Msg ("WARNING: daily automation status skipped: " + $_.Exception.Message)
        }
    }
    $scope = Join-Path $PSScriptRoot 'Show-TeamScope.ps1'
    if (Test-Path -LiteralPath $scope) {
        try {
            & $scope 2>&1 | ForEach-Object { Write-Msg ("$_") }
        } catch {
            Write-Msg ("WARNING: Show-TeamScope.ps1 skipped: " + $_.Exception.Message)
        }
    }
    $sync = Join-Path $PSScriptRoot 'Show-TeamSync.ps1'
    if (Test-Path -LiteralPath $sync) {
        try {
            & $sync 2>&1 | ForEach-Object { Write-Msg ("$_") }
        } catch {
            Write-Msg ("WARNING: Show-TeamSync.ps1 skipped: " + $_.Exception.Message)
        }
    }
    $ppmf = Join-Path $PSScriptRoot 'Show-TeamPpmFolder.ps1'
    if (Test-Path -LiteralPath $ppmf) {
        try {
            & $ppmf 2>&1 | ForEach-Object { Write-Msg ("$_") }
        } catch {
            Write-Msg ("WARNING: Show-TeamPpmFolder.ps1 skipped: " + $_.Exception.Message)
        }
    }
}

function Save-Stamp([string]$sha) {
    $dir = Split-Path -Parent $stamp
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $when = [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz')
    $txt = "when=$when`r`ncommit=$sha`r`n"
    [System.IO.File]::WriteAllText($stamp, $txt)
}
function Get-AgeHours([string]$when) {
    try {
        $t = [DateTimeOffset]::Parse($when)
        return [int]([DateTimeOffset]::Now - $t).TotalHours
    } catch { return $null }
}

if (-not (Get-GitExe)) { exit 2 }
if (-not (Test-Path -LiteralPath (Join-Path $kit '.git'))) {
    Write-Msg "This folder is not a git clone, so it cannot pull updates."
    Write-Msg "Clone the kit and open that folder instead:"
    Write-Msg "  git clone $remoteUrl"
    Write-Msg '  (then in Antigravity: File > Open Folder on the clone)'
    exit 2
}

$branchLines = Invoke-Git 'rev-parse' '--abbrev-ref' 'HEAD'
if ($script:GitExit -ne 0) {
    Write-Msg 'Could not read the current git branch.'
    Write-Msg (($branchLines -join [Environment]::NewLine))
    exit 2
}
$branch = ($branchLines | Select-Object -First 1).Trim()
if ($branch -eq 'HEAD') {
    Write-Msg 'The kit is in a detached HEAD state. Check out main (or your working branch) and re-run.'
    exit 2
}

$headLines = Invoke-Git 'rev-parse' 'HEAD'
$head = ($headLines | Select-Object -First 1).Trim()

$upLines = Invoke-Git 'rev-parse' '--abbrev-ref' '--symbolic-full-name' '@{u}'
$hasUpstream = ($script:GitExit -eq 0)
$upstream = $null
if ($hasUpstream) { $upstream = ($upLines | Select-Object -First 1).Trim() }

Write-Msg ("Kit folder: " + $kit)
Write-Msg ("Branch: " + $branch + $(if ($hasUpstream) { " (tracks $upstream)" } else { ' (no upstream branch set)' }))

# Local changes to TRACKED files only (gitignored user files are invisible here)
$stLines = Invoke-Git 'status' '--porcelain' '--untracked-files=no'
$dirty = @($stLines | Where-Object { $_.Trim() -ne '' })
if ($dirty.Count -gt 0) {
    Write-Msg 'Tracked files have local changes. The pull is refused so nothing of yours is overwritten or stashed:'
    $dirty | ForEach-Object { Write-Msg ("  " + $_) }
    Write-Msg 'Commit, revert, or move those changes, then re-run.'
    exit 3
}

# 1.1.47: a clone still pointing at the old public repo is re-pointed (that exact URL only)
foreach ($l in @(Repair-KitOrigin -KitDir $kit -NoFetch)) { Write-Msg $l }

$fetchArgs = @('fetch')
if ($hasUpstream) { $fetchArgs += $upstream.Split('/')[0] }
$fetchOut = Invoke-Git @fetchArgs
if ($script:GitExit -ne 0) {
    Write-Msg 'git fetch failed (network or credentials). Nothing else was changed.'
    if ($fetchOut) { Write-Msg (($fetchOut -join [Environment]::NewLine)) }
    if (Test-KitRepoAccessError ($fetchOut -join ' ')) { foreach ($l in (Get-KitRepoAccessLines)) { Write-Msg $l } }
    exit 2
}

if (-not $hasUpstream) {
    $set = Invoke-Git 'rev-parse' '--verify' '--quiet' ('origin/' + $branch)
    if ($script:GitExit -eq 0) {
        Invoke-Git 'branch' '--set-upstream-to' ('origin/' + $branch) $branch | Out-Null
        $hasUpstream = $true
        $upstream = 'origin/' + $branch
        Write-Msg ("Set upstream to $upstream.")
    } else {
        Write-Msg "No remote branch origin/$branch was found. Nothing to pull."
        Write-Msg "Remote is $remoteUrl (check git remote -v)."
        exit 2
    }
}

$cntLines = Invoke-Git 'rev-list' '--left-right' '--count' ('HEAD...{0}' -f $upstream)
$cnt = ($cntLines | Select-Object -First 1).Trim()
$behind = 0; $ahead = 0
if ($cnt -match '^(\d+)\s+(\d+)$') { $ahead = [int]$Matches[1]; $behind = [int]$Matches[2] }

$last = Get-LastStamp
$ageText = 'no local update stamp yet (this is the first check, or the stamp was removed)'
$stale = $true
if ($last -and $last.When) {
    $hrs = Get-AgeHours $last.When
    if ($null -ne $hrs) {
        $ageText = "last successful update: $($last.When) ($hrs hour(s) ago), commit $($last.Commit)"
        if ($hrs -lt $staleHours) { $stale = $false }
    } else {
        $ageText = "last successful update: $($last.When), commit $($last.Commit)"
    }
}

Write-Msg $ageText
if ($behind -eq 0 -and $ahead -eq 0) {
    Write-Msg 'The clone matches the remote (already up to date).'
} elseif ($behind -gt 0 -and $ahead -eq 0) {
    Write-Msg "The clone is $behind commit(s) behind $upstream."
} elseif ($behind -eq 0 -and $ahead -gt 0) {
    Write-Msg "The clone is $ahead commit(s) ahead of $upstream (nothing to pull; a fast-forward would not apply)."
} else {
    Write-Msg "The clone and $upstream have diverged (ahead $ahead, behind $behind). A fast-forward pull is not possible."
}

if ($Check) {
    if ($behind -gt 0 -and $ahead -eq 0) {
        Write-Msg 'An update is available. Run tools\Update-Kit.ps1 (or /update-kit) to pull it.'
    } elseif ($behind -eq 0 -and -not $last) {
        Write-Msg 'No new commits. Run the update script once to record a local update stamp, or whenever you want to confirm you are current.'
    } elseif ($stale -and $behind -eq 0) {
        Write-Msg "No new commits, but the last update was more than $staleHours hours ago. Running the update script is still fine (it will fetch and confirm)."
    }
    if ($behind -eq 0 -and $ahead -eq 0) { Save-Stamp $head }
    Show-KitActions
    exit 0
}

if ($ahead -gt 0) {
    Write-Msg 'Stopped: this clone has local commits the remote does not. No files were changed.'
    exit 3
}
if ($behind -eq 0) {
    Save-Stamp $head
    Write-Msg 'Done. Nothing new to apply.'
    Show-KitActions
    exit 0
}

$before = $head
$pullOut = Invoke-Git 'pull' '--ff-only'
if ($script:GitExit -ne 0) {
    Write-Msg 'git pull --ff-only failed. Nothing was committed or discarded.'
    if ($pullOut) { Write-Msg (($pullOut -join [Environment]::NewLine)) }
    exit 2
}

$afterLines = Invoke-Git 'rev-parse' 'HEAD'
$after = ($afterLines | Select-Object -First 1).Trim()
Write-Msg "Updated $before -> $after"
$log = Invoke-Git 'log' '--oneline' ('{0}..{1}' -f $before, $after)
Write-Msg 'Commits:'
$log | ForEach-Object { Write-Msg ("  " + $_) }
$files = Invoke-Git 'diff' '--name-status' $before $after
Write-Msg 'Files:'
$files | ForEach-Object { Write-Msg ("  " + $_) }

$needLight = $false
foreach ($line in $files) {
    $path = $line
    if ($line -match '^[A-Z]\s+(.+)$') { $path = $Matches[1] }
    $path = $path -replace '\\', '/'
    if ($path -like '.agent/*' -or $path -like 'kb/*' -or $path -like 'tools/*' -or $path -like 'templates/*' -or $path -like 'docs/*' -or $path -like 'config/*' -or $path -eq 'config.example.json' -or $path -eq 'Setup-Workspace.ps1') {
        $needLight = $true
        break
    }
}

if ($needLight) {
    Write-Msg 'Rebuilding the application primer (local, gitignored)...'
    foreach ($rel in @('tools\Build-AppPrimer.ps1')) {
        $p = Join-Path $kit $rel
        if (-not (Test-Path -LiteralPath $p)) { continue }
        try {
            $extra = @()
            & $p @extra 2>&1 | ForEach-Object { Write-Msg ("  " + $_) }
        } catch {
            Write-Msg ("WARNING: $rel skipped: " + $_.Exception.Message)
        }
    }
} else {
    Write-Msg 'No knowledge base, skill, tool or docs changes; primers left as they are.'
}

Save-Stamp $after
Write-Msg 'Update complete.'
# Tell the agent in the current chat to reload what it loaded at the start of the conversation.
$skillsChanged = @()
foreach ($line in $files) {
    $p = $line; if ($line -match '^[A-Z]\d*\s+(.+)$') { $p = $Matches[1] }
    $p = ($p -split '\s+')[-1] -replace '\\', '/'
    if ($p -match '^\.agent/skills/([^/]+)/') { if ($skillsChanged -notcontains $Matches[1]) { $skillsChanged += $Matches[1] } }
}
Write-Output 'AGENT: RECONTEXTUALIZE'
Write-Output 'Re-read now, in this order, and replace what you loaded earlier in this chat: .agent/rules/00-cebs-orientation.md, memory/TEAM-MEMORY.md, docs/CONTEXT-MAP.md, docs/SKILLS-INDEX.md, GEMINI.md.'
if ($skillsChanged.Count) { Write-Output ('Changed skills (re-read any you already loaded in this chat): ' + ($skillsChanged -join ', ')) }
Write-Output 'Then tell the user in one or two lines what changed that affects their work.'
Show-KitActions
exit 0
