<#
  _RepoPublish.ps1 - shared helpers for kit tools that edit one tracked file and publish it to the kit repo (private since 1.1.47; the public-repo safety rules still apply)
  (Update-TeamScope.ps1, Update-StoryLog.ps1). Dot-source after _Common.ps1. Windows PowerShell 5.1, pure ASCII.
  Holds the git runner, the public-repo safety check (Find-SafetyIssues) and the PR-branch URL helper.
  Publish-RepoFile (end of this file) commits ONE path, pushes to main, retries on a fresh main when another
  agent pushed first, and falls back to a pull-request branch when the push to main is rejected.
#>

function Write-Msg([string]$t) { Write-Output $t }

function Get-GitExe {
    $cmd = Get-Command git -ErrorAction SilentlyContinue
    if (-not $cmd) { return $null }
    return $cmd.Source
}

function Invoke-Git {
    param([Parameter(ValueFromRemainingArguments=$true)][string[]]$GitArgs)
    $git = Get-GitExe
    if (-not $git) { throw 'git was not found on PATH.' }
    $root = Get-KitRoot
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = & $git -C $root @GitArgs 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($row in @($out)) {
        if ($null -eq $row) { continue }
        $lines.Add(([string]$row).TrimEnd())
    }
    return @{ ExitCode = [int]$code; Text = [string]::Join("`n", $lines.ToArray()); Lines = $lines }
}

function Convert-ToAsciiName([string]$name) {
    $s = ([string]$name).Trim()
    if (-not $s) { return '' }
    $chars = New-Object System.Collections.Generic.List[char]
    foreach ($ch in $s.ToCharArray()) {
        $n = [int]$ch
        if ($n -ge 32 -and $n -le 126) { $chars.Add($ch) }
    }
    $out = -join $chars
    $out = $out.Trim()
    return $out
}

function Get-GitUserName {
    $r = Invoke-Git 'config' '--get' 'user.name'
    if ($r.ExitCode -ne 0) { return '' }
    return (Convert-ToAsciiName $r.Text)
}

function Get-Excerpt([string]$s, [int]$max) {
    $t = ($s -replace '\s+', ' ').Trim()
    if ($t.Length -le $max) { return $t }
    return ($t.Substring(0, $max) + '...')
}

function Test-HostAllowed([string]$hostName) {
    $h = $hostName.Trim().TrimEnd('.').ToLowerInvariant()
    if (-not $h) { return $false }
    if ($h -eq 'sharepoint.com' -or $h.EndsWith('.sharepoint.com')) { return $true }
    return $false
}

function Test-PhraseAllowed([string]$phrase) {
    $p = $phrase.Trim().ToLowerInvariant()
    $ok = @(
        'pega pioneers', 'enterprise case', 'share point', 'sharepoint documents',
        'version one', 'dev studio', 'case ebs', 'agent kit', 'git hub',
        'one drive', 'power shell', 'focus items', 'regression defects'
    )
    foreach ($x in $ok) { if ($p -eq $x) { return $true } }
    return $false
}

function Find-SafetyIssues([string]$diffText) {
    $issues = New-Object System.Collections.Generic.List[object]
    $added = New-Object System.Collections.Generic.List[string]
    foreach ($line in ($diffText -split "`n", 0)) {
        if ($line.StartsWith('+++')) { continue }
        if ($line.StartsWith('+')) { $added.Add($line.Substring(1)) }
    }
    $blob = [string]::Join("`n", $added.ToArray())
    if ($added.Count -gt 25) {
        $issues.Add(@{ Reason = 'long pasted log'; Excerpt = ("diff adds " + $added.Count + " lines") })
    }
    foreach ($line in $added) {
        if ($line.Length -gt 400) {
            $issues.Add(@{ Reason = 'long pasted log'; Excerpt = (Get-Excerpt $line 80) })
        }
    }
    if ($blob -match '(?i)(stack trace|at [A-Z][A-Za-z0-9_]+\.[A-Za-z0-9_\.]+|Caused by:|Exception in thread)') {
        $issues.Add(@{ Reason = 'long pasted log'; Excerpt = (Get-Excerpt $Matches[0] 80) })
    }
    if ($blob -match '(?i)(-----BEGIN [A-Z ]*PRIVATE KEY-----|-----BEGIN OPENSSH PRIVATE KEY-----)') {
        $issues.Add(@{ Reason = 'password/token/key'; Excerpt = 'PEM/private key block' })
    }
    $rxSecret = '(?i)\b(password|passwd|pwd|secret|token|api[_-]?key|access[_-]?key|private[_-]?key|authorization|bearer)\s*[:=]\s*\S+'
    $ms = [regex]::Matches($blob, $rxSecret)
    foreach ($m in $ms) { $issues.Add(@{ Reason = 'password/token/key'; Excerpt = (Get-Excerpt $m.Value 80) }) }
    $rxTok = '(?i)\b(ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|sk-[A-Za-z0-9]{16,}|xox[baprs]-[A-Za-z0-9-]{16,})\b'
    foreach ($m in [regex]::Matches($blob, $rxTok)) { $issues.Add(@{ Reason = 'password/token/key'; Excerpt = (Get-Excerpt $m.Value 20) }) }
    $rxConn = '(?i)\b((server|data source|initial catalog|user id|uid|pwd|password)=[^;\s]+|jdbc:\w+:|mongodb(\+srv)?://|postgres(ql)?://|mysql://|redis://)'
    foreach ($m in [regex]::Matches($blob, $rxConn)) { $issues.Add(@{ Reason = 'connection string'; Excerpt = (Get-Excerpt $m.Value 80) }) }
    foreach ($m in [regex]::Matches($blob, '\b(?:(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\b')) {
        $issues.Add(@{ Reason = 'hostname/IP/port'; Excerpt = $m.Value })
    }
    foreach ($m in [regex]::Matches($blob, '(?i)\b((?:https?|ftp)://)([^/\s:]+)(?::(\d{2,5}))?')) {
        $hostName = $m.Groups[2].Value
        $port = $m.Groups[3].Value
        if ($hostName -match '^\[' ) { $issues.Add(@{ Reason = 'hostname/IP/port'; Excerpt = (Get-Excerpt $m.Value 80) }); continue }
        if (-not (Test-HostAllowed $hostName)) {
            $issues.Add(@{ Reason = 'hostname/IP/port'; Excerpt = (Get-Excerpt $m.Value 80) })
        } elseif ($port) {
            $issues.Add(@{ Reason = 'hostname/IP/port'; Excerpt = (Get-Excerpt $m.Value 80) })
        }
    }
    # bare hostnames (not already part of a URL we scanned)
    foreach ($m in [regex]::Matches($blob, '(?i)(?<![:/\w])\b([a-z0-9][-a-z0-9]*\.)+[a-z]{2,}\b')) {
        $hostName = $m.Value
        if (Test-HostAllowed $hostName) { continue }
        if ($blob -match ('(?i)https?://' + [regex]::Escape($hostName))) { continue }
        $issues.Add(@{ Reason = 'hostname/IP/port'; Excerpt = $hostName })
    }
    foreach ($m in [regex]::Matches($blob, '(?i)(?<=\s|^)\\\\[A-Za-z0-9._-]+\\')) {
        $issues.Add(@{ Reason = 'hostname/IP/port'; Excerpt = (Get-Excerpt $m.Value 80) })
    }
    foreach ($m in [regex]::Matches($blob, '(?i)\bport\s*[:=]\s*\d{2,5}\b')) {
        $issues.Add(@{ Reason = 'hostname/IP/port'; Excerpt = $m.Value })
    }
    foreach ($m in [regex]::Matches($blob, '(?i)\b[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}\b')) {
        $issues.Add(@{ Reason = 'customer data (email)'; Excerpt = $m.Value })
    }
    foreach ($m in [regex]::Matches($blob, '(?:\+?1[\s.\-]?)?(?:\(|\b)\d{3}(?:\)|\b)[\s.\-]?\d{3}[\s.\-]?\d{4}\b')) {
        $issues.Add(@{ Reason = 'customer data (phone)'; Excerpt = $m.Value })
    }
    foreach ($m in [regex]::Matches($blob, '\b\d{12,22}\b')) {
        $issues.Add(@{ Reason = 'customer data (tracking number or long ID)'; Excerpt = $m.Value })
    }
    foreach ($m in [regex]::Matches($blob, '\b[A-Z][a-z]{2,}\s+[A-Z][a-z]{2,}\b')) {
        if (Test-PhraseAllowed $m.Value) { continue }
        $issues.Add(@{ Reason = 'customer data (name beyond initials or handle)'; Excerpt = $m.Value })
    }
    return @($issues.ToArray())
}

function Get-OriginUrl {
    $r = Invoke-Git 'remote' 'get-url' 'origin'
    if ($r.ExitCode -ne 0) { return '' }
    return $r.Text.Trim()
}

function Get-CompareUrl([string]$origin, [string]$branch) {
    $u = $origin.Trim()
    if ($u -match '^git@github\.com:([^/]+)/(.+?)(\.git)?$') {
        $owner = $Matches[1]; $repo = $Matches[2] -replace '\.git$', ''
        return ("https://github.com/" + $owner + "/" + $repo + "/compare/main..." + $branch)
    }
    if ($u -match '^https?://github\.com/([^/]+)/(.+?)(\.git)?/?$') {
        $owner = $Matches[1]; $repo = $Matches[2] -replace '\.git$', ''
        return ("https://github.com/" + $owner + "/" + $repo + "/compare/main..." + $branch)
    }
    return ''
}

function Get-HeadBranch {
    $r = Invoke-Git 'rev-parse' '--abbrev-ref' 'HEAD'
    if ($r.ExitCode -ne 0) { return '' }
    return $r.Text.Trim()
}

function Get-StagedFiles {
    $r = Invoke-Git 'diff' '--cached' '--name-only' '--'
    $names = New-Object System.Collections.Generic.List[string]
    if ($r.ExitCode -ne 0) { return $names }
    foreach ($line in $r.Lines) {
        $s = $line.Trim()
        if ($s) { $names.Add(($s -replace '\\', '/')) }
    }
    return @($names.ToArray())
}

function Write-FileUtf8([string]$path, [string]$text, [string]$nl) {
    $payload = $text
    if ($nl -eq "`r`n") { $payload = ($text -replace "`n", "`r`n") }
    if (-not $payload.EndsWith($nl)) { $payload = $payload + $nl }
    $enc = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($path, $payload, $enc)
}

function Get-UnifiedDiff([string]$relPosix) {
    $r = Invoke-Git 'diff' '--' $relPosix
    return $r.Text
}


function Get-AddedLinesDiff([string]$oldText, [string]$newText) {
    # Synthetic unified-diff text holding only the lines that are new in $newText (for Find-SafetyIssues).
    $seen = @{}
    foreach ($l in ($oldText -split "`n")) { $k = $l.TrimEnd("`r"); if ($seen.ContainsKey($k)) { $seen[$k] = $seen[$k] + 1 } else { $seen[$k] = 1 } }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in ($newText -split "`n")) {
        $k = $l.TrimEnd("`r")
        if ($seen.ContainsKey($k) -and $seen[$k] -gt 0) { $seen[$k] = $seen[$k] - 1; continue }
        $out.Add('+' + $k)
    }
    return [string]::Join("`n", $out.ToArray())
}

function Publish-RepoFile {
    <#
      Edit ONE tracked file and publish it.
        -Edit       scriptblock: param($oldText) -> newText (oldText is '' when the file does not exist yet)
        -Check      scriptblock: param($oldText, $newText) -> issues (default: Find-SafetyIssues on the added lines)
      Returns @{ Status; Branch; Compare; Message } with Status:
        PUSHED | PR | UNCHANGED | BLOCKED (safety check) | GIT (problem; nothing pushed)
      Never commits anything but the one path, never force-pushes, never touches config.json or local\.
    #>
    param([string]$RelPosix, [scriptblock]$Edit, [string]$Message, [string]$BranchPrefix, [scriptblock]$Check = $null, [string]$BranchTag = '')
    $res = @{ Status = 'GIT'; Branch = ''; Compare = ''; Message = ''; Issues = @() }
    $path = Join-Kit $RelPosix
    if (-not (Test-Path -LiteralPath (Join-Kit '.git'))) { $res.Message = 'This folder is not a git clone, so the file cannot be pushed. Nothing was changed.'; return $res }
    $branch = Get-HeadBranch
    if ($branch -ne 'main') { $res.Message = "This clone is on branch '$branch', not main. Switch to main and re-run. Nothing was changed."; return $res }
    $dirty = Invoke-Git 'status' '--porcelain' '--' $RelPosix
    if ($dirty.ExitCode -ne 0 -or $dirty.Text.Trim()) {
        if ($dirty.Text.Trim() -notmatch '^\?\?') { $res.Message = "$RelPosix already has uncommitted changes. Commit, revert, or stash them first. Nothing was changed."; return $res }
    }
    if (@(Get-StagedFiles).Count -gt 0) { $res.Message = 'Other files are already staged. Unstage them first; this tool commits only one path. Nothing was changed.'; return $res }
    $msg = Convert-ToAsciiName $Message
    if (-not $msg) { $msg = "Update $RelPosix." }
    $enc = New-Object System.Text.UTF8Encoding $false
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $f = Invoke-Git 'fetch' 'origin' 'main'
        if ($f.ExitCode -ne 0) { $res.Message = "git fetch origin main failed (offline or no access). Nothing was pushed. $($f.Text)"; return $res }
        $ff = Invoke-Git 'merge' '--ff-only' 'origin/main'
        if ($ff.ExitCode -ne 0) { $res.Message = "Local main cannot fast-forward to origin/main (it has local commits or diverged). Ask the dev to run /update-kit or inspect git status. $($ff.Text)"; return $res }
        $old = ''
        if (Test-Path -LiteralPath $path) { $old = [System.IO.File]::ReadAllText($path) }
        $oldN = $old -replace "`r`n", "`n" -replace "`r", "`n"
        $newText = (& $Edit $oldN)
        $newText = ([string]$newText -replace "`r`n", "`n" -replace "`r", "`n")
        if (-not $newText.EndsWith("`n")) { $newText = $newText + "`n" }
        if ($newText -eq $oldN -or ($oldN -and $newText -eq ($oldN.TrimEnd("`n") + "`n"))) { $res.Status = 'UNCHANGED'; $res.Message = 'No file change resulted. Nothing was committed.'; return $res }
        $issues = @()
        if ($Check) { $issues = @(& $Check $oldN $newText) } else { $issues = @(Find-SafetyIssues (Get-AddedLinesDiff $oldN $newText)) }
        if ($issues.Count -gt 0) { $res.Status = 'BLOCKED'; $res.Issues = $issues; $res.Message = 'Public-repo safety check failed. Nothing was written or committed.'; return $res }
        $dir = Split-Path -Parent $path
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $payload = ($newText -replace "`n", "`r`n")
        [System.IO.File]::WriteAllText($path, $payload, $enc)
        $a = Invoke-Git 'add' '--' $RelPosix
        if ($a.ExitCode -ne 0) { $res.Message = "git add failed. $($a.Text)"; return $res }
        $staged = @(Get-StagedFiles)
        if ($staged.Count -ne 1 -or $staged[0] -ne $RelPosix) {
            Invoke-Git 'reset' '-q' '--' $RelPosix | Out-Null
            $res.Message = 'Refusing to commit because the index is not exactly the one path. Ask the dev to run git status.'
            return $res
        }
        $c = Invoke-Git 'commit' '-m' $msg '--' $RelPosix
        if ($c.ExitCode -ne 0) { Invoke-Git 'reset' '-q' '--' $RelPosix | Out-Null; $res.Message = "git commit failed. Nothing was pushed. $($c.Text)"; return $res }
        $p = Invoke-Git 'push' '--' 'origin' 'main'
        if ($p.ExitCode -eq 0) { $res.Status = 'PUSHED'; $res.Message = "Pushed $RelPosix to origin/main."; return $res }
        # Rejected. If origin/main moved (another agent pushed first), undo our commit and redo the edit on the new main.
        Invoke-Git 'fetch' 'origin' 'main' | Out-Null
        $behind = Invoke-Git 'rev-list' '--count' 'HEAD..origin/main'
        $n = 0
        if ($behind.ExitCode -eq 0) { [void][int]::TryParse($behind.Text.Trim(), [ref]$n) }
        if ($n -gt 0 -and $attempt -lt 3) {
            $u = Invoke-Git 'reset' '--keep' 'HEAD~1'
            if ($u.ExitCode -ne 0) { $res.Message = "Another agent pushed first and the local commit could not be undone for a retry. $($u.Text)"; return $res }
            continue
        }
        break
    }
    # Push to main is not possible (no write access, branch protection, or repeated races): push a PR branch.
    $date = [DateTime]::Now.ToString('yyyy-MM-dd')
    $br = "$BranchPrefix-$date"
    $chk = Invoke-Git 'ls-remote' '--heads' 'origin' $br
    if ($chk.Text -and $chk.Text.Trim()) { $br = "$BranchPrefix-$date-" + [DateTime]::Now.ToString('HHmm') }
    $mk = Invoke-Git 'branch' $br
    if ($mk.ExitCode -ne 0) { $res.Message = "Could not create fallback branch $br. The commit is still on local main and was not pushed. $($mk.Text)"; return $res }
    $p2 = Invoke-Git 'push' '-u' '--' 'origin' $br
    if ($p2.ExitCode -ne 0) { $res.Message = "Push to main was rejected and pushing fallback branch $br also failed. The commit is still on local main. Do not force-push. $($p2.Text)"; return $res }
    $rs = Invoke-Git 'reset' '--keep' 'origin/main'
    $res.Status = 'PR'
    $res.Branch = $br
    $res.Compare = (Get-CompareUrl (Get-OriginUrl) $br)
    if ($rs.ExitCode -eq 0) { $res.Message = "The push to main was rejected (no write access or branch protection). The change was pushed on branch $br and local main was reset to origin/main." }
    else { $res.Message = "The push to main was rejected. The change was pushed on branch $br, but local main could not be reset to origin/main; ask the dev to inspect git status." }
    return $res
}

function ConvertTo-AuthorStamp([string]$name) {
    # 'Pat Lee' -> 'PL' (initials of each word); a single token (a handle such as 'plee') is kept as is.
    $parts = @(([string]$name).Trim() -split '[\s._-]+' | Where-Object { $_ })
    if ($parts.Count -le 1) { return ([string]$name).Trim() }
    $ini = ''
    foreach ($w in $parts) { if ($w -match '^[A-Za-z]') { $ini += $w.Substring(0, 1).ToUpperInvariant() } }
    if ($ini.Length -lt 2) { return ([string]$name).Trim() }
    return $ini
}
