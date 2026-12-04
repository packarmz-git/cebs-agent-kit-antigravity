<#
.SYNOPSIS
  Add, remove, or replace an item in this clone's team SCOPE.md, then commit and push that file only.
.DESCRIPTION
  Edits only team\<CODE>\SCOPE.md for the team code in kit config (config.json team, default PP).
  Refuses another team's file unless -Team is passed and the dev has confirmed (-Confirm).
  New entries include the date and git user.name. Keeps the SCOPE.md template structure.
  Before committing, a public-repo safety check runs on the diff and aborts if it finds
  passwords/tokens/keys, connection strings, hostnames/IPs/ports, customer data (tracking
  numbers, emails, phones, or names beyond owner initials or a handle), or long pasted logs.
  Commits only that SCOPE.md path (never config.json or local\), runs git pull --rebase --autostash, and
  pushes to main with the dev's existing git credentials. If the push to main is rejected,
  pushes branch scope\<CODE>-<date> and prints a GitHub compare URL for a PR.
  -Add / -Remove / -FromFile are mutually exclusive. -DryRun prints the change and the
  safety result without writing or committing.
.PARAMETER Add
  The item text to add. For Regression defects, prefer "ID | Title | Priority | Owner | Link".
.PARAMETER Remove
  Text or ID to match; the matching entry in the section is removed.
.PARAMETER FromFile
  Read the item text from this file (same rules as -Add).
.PARAMETER Section
  Announcements, Regression defects, Focus (or Focus items), or Instructions (Notes is also accepted).
.PARAMETER Message
  Git commit message. A default is used when this is omitted.
.PARAMETER Team
  Another team folder code. Requires -Confirm after the dev has agreed.
.PARAMETER Confirm
  Required with -Team when it is not this clone's configured team.
.PARAMETER DryRun
  Show the would-be entry and run the safety check; do not write, commit, or push.
.EXAMPLE
  .\tools\Update-TeamScope.ps1 -Add 'Standup moved to 09:30 Eastern.' -Section Announcements -Message 'Add standup time.'
  .\tools\Update-TeamScope.ps1 -Add 'D-12345 | Login retry message | High | JP |' -Section 'Regression defects'
  .\tools\Update-TeamScope.ps1 -Remove 'D-12345' -Section 'Regression defects'
  .\tools\Update-TeamScope.ps1 -FromFile .\tmp\item.txt -Section Instructions -Message 'Add a team instruction.'
#>
[CmdletBinding(DefaultParameterSetName='Add')]
param(
    [Parameter(ParameterSetName='Add', Mandatory=$true)][string]$Add,
    [Parameter(ParameterSetName='Remove', Mandatory=$true)][string]$Remove,
    [Parameter(ParameterSetName='FromFile', Mandatory=$true)][string]$FromFile,
    [string]$Section,
    [string]$Message,
    [string]$Team,
    [switch]$Confirm,
    [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"

function Write-Msg([string]$t) { Write-Output $t }

function Get-KitTeamCode {
    $cfg = Get-KitConfig
    $t = ''
    if ($cfg.Contains('team')) { $t = [string]$cfg['team'] }
    $t = $t.Trim()
    if (-not $t -or (Test-CredPlaceholder $t)) { return '' }
    return $t
}

function Test-TeamCodeSafe([string]$code) {
    return [bool]($code -match '^[A-Za-z0-9]{1,16}$')
}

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

function Get-GitText([string[]]$GitArgs) {
    $r = Invoke-Git @GitArgs
    return $r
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

function Get-TodayDate {
    return [DateTime]::Now.ToString('yyyy-MM-dd')
}

function Resolve-SectionName([string]$name) {
    $s = ([string]$name).Trim()
    if (-not $s) { return '' }
    $key = $s.ToLowerInvariant()
    if ($key -eq 'announcements' -or $key -eq 'announcement') { return 'Announcements' }
    if ($key -eq 'regression defects' -or $key -eq 'regression' -or $key -eq 'defects') { return 'Regression defects' }
    if ($key -eq 'focus' -or $key -eq 'focus items' -or $key -eq 'focus item') { return 'Focus items' }
    if ($key -eq 'instructions' -or $key -eq 'instruction') { return 'Instructions' }
    if ($key -eq 'notes' -or $key -eq 'note') { return 'Notes' }
    return ''
}

function Get-FileNewlines([string]$text) {
    if ($text -match "`r`n") { return "`r`n" }
    return "`n"
}

function Normalize-Newlines([string]$text) {
    return (($text -replace "`r`n", "`n") -replace "`r", "`n")
}

function Get-SectionSpan {
    param([string]$text, [string]$heading)
    $lines = $text -split "`n", 0
    $start = -1
    $i = 0
    foreach ($line in $lines) {
        if ($line -match ('^##\s+' + [regex]::Escape($heading) + '\s*$')) { $start = $i; break }
        $i++
    }
    if ($start -lt 0) { return $null }
    $end = $lines.Count
    for ($j = $start + 1; $j -lt $lines.Count; $j++) {
        if ($lines[$j] -match '^##\s+') { $end = $j; break }
    }
    return @{ Start = $start; End = $end; Lines = $lines }
}

function Set-SectionBody {
    param($span, [object[]]$newBodyLines)
    $head = @()
    if ($span.Start -gt 0) { $head = $span.Lines[0..($span.Start - 1)] }
    $title = @($span.Lines[$span.Start])
    $tail = @()
    if ($span.End -lt $span.Lines.Count) { $tail = $span.Lines[$span.End..($span.Lines.Count - 1)] }
    $all = New-Object System.Collections.Generic.List[string]
    foreach ($x in @($head)) { $all.Add([string]$x) }
    foreach ($x in @($title)) { $all.Add([string]$x) }
    foreach ($x in @($newBodyLines)) { $all.Add([string]$x) }
    foreach ($x in @($tail)) { $all.Add([string]$x) }
    return [string]::Join("`n", $all.ToArray())
}

function Get-BodyLines($span) {
    if ($span.End -le ($span.Start + 1)) { return @() }
    return @($span.Lines[($span.Start + 1)..($span.End - 1)])
}

function Trim-BodyEdges {
    param([object[]]$body)
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($x in @($body)) { $list.Add([string]$x) }
    while ($list.Count -gt 0 -and $list[0].Trim() -eq '') { $list.RemoveAt(0) }
    while ($list.Count -gt 0 -and $list[$list.Count - 1].Trim() -eq '') { $list.RemoveAt($list.Count - 1) }
    return $list
}

function Ensure-Section {
    param([string]$text, [string]$heading, [string]$placeholder)
    $span = Get-SectionSpan $text $heading
    if ($span) { return $text }
    $insert = @(
        '',
        ("## " + $heading),
        '',
        $placeholder,
        ''
    )
    $notes = Get-SectionSpan $text 'Notes'
    $opt = Get-SectionSpan $text 'Optional SharePoint references'
    $lines = $text -split "`n", 0
    $at = $lines.Count
    if ($notes) { $at = $notes.Start }
    elseif ($opt) { $at = $opt.Start }
    $head = @()
    if ($at -gt 0) { $head = $lines[0..($at - 1)] }
    $tail = @()
    if ($at -lt $lines.Count) { $tail = $lines[$at..($lines.Count - 1)] }
    $all = New-Object System.Collections.Generic.List[string]
    foreach ($x in @($head)) { $all.Add([string]$x) }
    while ($all.Count -gt 0 -and $all[$all.Count - 1].Trim() -eq '') { $all.RemoveAt($all.Count - 1) }
    foreach ($x in @($insert)) { $all.Add([string]$x) }
    foreach ($x in @($tail)) { $all.Add([string]$x) }
    return [string]::Join("`n", $all.ToArray())
}

function Set-DateUpdated([string]$text, [string]$date) {
    if ($text -match '(?m)^Date updated:\s*.+$') {
        return [regex]::Replace($text, '(?m)^Date updated:\s*.+$', ("Date updated: " + $date), 1)
    }
    return $text
}

function Format-ListEntry([string]$date, [string]$author, [string]$item) {
    $body = ($item -replace '\s+', ' ').Trim()
    return ("- " + $date + " (" + $author + "): " + $body)
}

function Parse-DefectAdd([string]$item) {
    $raw = $item.Trim()
    $id = ''
    $title = ''
    $pri = ''
    $owner = ''
    $link = ''
    if ($raw.Contains('|')) {
        $parts = @($raw.Split(@('|'), [System.StringSplitOptions]::None))
        $cells = New-Object System.Collections.Generic.List[string]
        foreach ($p in $parts) { $cells.Add($p.Trim()) }
        # drop empty first/last from markdown row copy
        if ($cells.Count -gt 0 -and $cells[0] -eq '') { $cells.RemoveAt(0) }
        if ($cells.Count -gt 0 -and $cells[$cells.Count - 1] -eq '') { $cells.RemoveAt($cells.Count - 1) }
        if ($cells.Count -ge 1) { $id = $cells[0] }
        if ($cells.Count -ge 2) { $title = $cells[1] }
        if ($cells.Count -ge 3) { $pri = $cells[2] }
        if ($cells.Count -ge 4) { $owner = $cells[3] }
        if ($cells.Count -ge 5) { $link = $cells[4] }
    } else {
        if ($raw -match '^([A-Za-z]{1,4}-\d+)\s+(.+)$') {
            $id = $Matches[1]
            $title = $Matches[2].Trim()
        } else {
            $id = '-'
            $title = $raw
        }
    }
    return @{ Id = $id; Title = $title; Priority = $pri; Owner = $owner; Link = $link }
}

function Format-DefectRow($row, [string]$date, [string]$author) {
    $title = ([string]$row.Title).Trim()
    $tag = "(" + $date + ", " + $author + ")"
    if ($title -notmatch [regex]::Escape($tag)) {
        if ($title) { $title = $title + " " + $tag }
        else { $title = $tag }
    }
    $id = ([string]$row.Id).Trim()
    if (-not $id) { $id = '-' }
    $pri = ([string]$row.Priority).Trim()
    $owner = ([string]$row.Owner).Trim()
    $link = ([string]$row.Link).Trim()
    return ("| " + $id + " | " + $title + " | " + $pri + " | " + $owner + " | " + $link + " |")
}

function Test-TableSep([string]$line) {
    return [bool]($line -match '^\s*\|?\s*:?-{3,}')
}

function Test-TableHeader([string]$line) {
    return [bool]($line -match '(?i)^\s*\|?\s*ID\s*\|')
}

function Add-ListItem {
    param([object[]]$body, [string]$entry, [bool]$isRemove, [string]$matchText)
    $trimmed = Trim-BodyEdges $body
    $out = New-Object System.Collections.Generic.List[string]
    $found = 0
    $noneIdx = -1
    $k = 0
    foreach ($line in $trimmed) {
        if ($line.Trim() -eq 'None.') { $noneIdx = $k }
        $k++
    }
    if ($isRemove) {
        $needle = $matchText.Trim()
        foreach ($line in $trimmed) {
            if ($line.Trim() -eq 'None.') { continue }
            if ($needle -and ($line.IndexOf($needle, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)) {
                $found++
                continue
            }
            $out.Add($line)
        }
        if ($found -eq 0) { return @{ Ok = $false; Reason = 'NOMATCH'; Lines = $trimmed } }
        if ($found -gt 1) { return @{ Ok = $false; Reason = 'MULTI'; Lines = $trimmed } }
        $left = 0
        foreach ($line in $out) {
            if ($line.Trim() -eq '' ) { continue }
            if ($line.Trim() -eq 'None.') { continue }
            $left++
        }
        if ($left -eq 0) {
            $out = New-Object System.Collections.Generic.List[string]
            $out.Add('')
            $out.Add('None.')
            $out.Add('')
            return @{ Ok = $true; Reason = 'REMOVED'; Lines = $out; Entry = $matchText }
        }
        if ($out.Count -eq 0 -or $out[0].Trim() -ne '') { $out.Insert(0, '') }
        if ($out[$out.Count - 1].Trim() -ne '') { $out.Add('') }
        return @{ Ok = $true; Reason = 'REMOVED'; Lines = $out; Entry = $matchText }
    }
    # add: skip a lone None. ; reject duplicate core text
    $core = $entry
    if ($core -match '^-\s+\d{4}-\d{2}-\d{2}\s+\([^)]+\):\s*(.+)$') { $core = $Matches[1].Trim() }
    foreach ($line in $trimmed) {
        $cmp = $line
        if ($cmp -match '^-\s+\d{4}-\d{2}-\d{2}\s+\([^)]+\):\s*(.+)$') { $cmp = $Matches[1].Trim() }
        if ($core -and $cmp.Equals($core, [System.StringComparison]::OrdinalIgnoreCase)) {
            return @{ Ok = $false; Reason = 'DUP'; Lines = $trimmed }
        }
    }
    $added = $false
    $k = 0
    foreach ($line in $trimmed) {
        if ($line.Trim() -eq 'None.' -and -not $added) {
            $out.Add($entry)
            $added = $true
            $k++
            continue
        }
        $out.Add($line)
        $k++
    }
    if (-not $added) { $out.Add($entry) }
    if ($out.Count -eq 0 -or $out[0].Trim() -ne '') { $out.Insert(0, '') }
    if ($out[$out.Count - 1].Trim() -ne '') { $out.Add('') }
    return @{ Ok = $true; Reason = 'ADDED'; Lines = $out; Entry = $entry }
}

function Add-DefectItem {
    param([object[]]$body, $row, [string]$date, [string]$author, [bool]$isRemove, [string]$matchText)
    $trimmed = Trim-BodyEdges $body
    $header = '| ID | Title | Priority | Owner | Link |'
    $sep = '| --- | --- | --- | --- | --- |'
    $intro = New-Object System.Collections.Generic.List[string]
    $rows = New-Object System.Collections.Generic.List[string]
    $seenHeader = $false
    $seenSep = $false
    foreach ($line in $trimmed) {
        if (-not $seenHeader -and (Test-TableHeader $line)) { $seenHeader = $true; continue }
        if ($seenHeader -and -not $seenSep -and (Test-TableSep $line)) { $seenSep = $true; continue }
        if ($seenHeader) {
            if ($line.Trim() -eq '') { continue }
            if ($line.Trim() -eq 'None.') { continue }
            if ($line -match '\S') { $rows.Add($line) }
            continue
        }
        if ($line.Trim() -eq 'None.') { continue }
        $intro.Add($line)
    }
    if ($isRemove) {
        $needle = $matchText.Trim()
        $kept = New-Object System.Collections.Generic.List[string]
        $found = 0
        $removed = ''
        foreach ($line in $rows) {
            if ($needle -and ($line.IndexOf($needle, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)) {
                $found++
                $removed = $line
                continue
            }
            $kept.Add($line)
        }
        if ($found -eq 0) { return @{ Ok = $false; Reason = 'NOMATCH'; Lines = $trimmed } }
        if ($found -gt 1) { return @{ Ok = $false; Reason = 'MULTI'; Lines = $trimmed } }
        $rows = $kept
        $reason = 'REMOVED'
        $entryOut = $removed
    } else {
        $newRow = Format-DefectRow $row $date $author
        $id = ([string]$row.Id).Trim()
        foreach ($line in $rows) {
            if ($id -and $id -ne '-' -and ($line -match ('^\s*\|\s*' + [regex]::Escape($id) + '\s*\|'))) {
                return @{ Ok = $false; Reason = 'DUP'; Lines = $trimmed }
            }
        }
        $rows.Add($newRow)
        $reason = 'ADDED'
        $entryOut = $newRow
    }
    $out = New-Object System.Collections.Generic.List[string]
    $out.Add('')
    foreach ($line in $intro) { $out.Add($line) }
    $out.Add('')
    if ($rows.Count -eq 0) {
        $out.Add('None.')
        $out.Add('')
        $out.Add($header)
        $out.Add($sep)
        $out.Add('')
    } else {
        $out.Add($header)
        $out.Add($sep)
        foreach ($line in $rows) { $out.Add($line) }
        $out.Add('')
    }
    return @{ Ok = $true; Reason = $reason; Lines = $out; Entry = $entryOut }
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

function Write-SafetyBlock($issues) {
    Write-Msg 'AGENT: TEAM-SCOPE-BLOCKED'
    Write-Msg 'The SCOPE.md change was not committed. Public-repo safety check failed:'
    $seen = New-Object System.Collections.Generic.HashSet[string]
    foreach ($it in $issues) {
        $line = ("- [" + $it.Reason + "] " + $it.Excerpt)
        if ($seen.Add($line)) { Write-Msg $line }
    }
    Write-Msg 'Shorten or rewrite the entry (IDs, short neutral titles, priority, owner as initials or a handle, short neutral instructions only) and run the command again after the dev agrees.'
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

function Test-ScopeAlreadyDirty([string]$relPosix) {
    $r = Invoke-Git 'status' '--porcelain' '--' $relPosix
    if ($r.ExitCode -ne 0) { return $true }
    foreach ($line in $r.Lines) {
        if ($line.Trim()) { return $true }
    }
    return $false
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

# --- main ---
$set = $PSCmdlet.ParameterSetName
$codeConfigured = Get-KitTeamCode
if (-not $codeConfigured) {
    Write-Msg '[Kit] Team code: missing'
    Write-Msg 'AGENT: ASK-TEAM-CODE'
    Write-Msg 'Ask the dev to set config.json team to their team code (PP for Pega Pioneers). This is not a secret. Do not guess. Then re-run the command. Nothing was changed.'
    exit 1
}
if (-not (Test-TeamCodeSafe $codeConfigured)) {
    Write-Msg ("[Kit] Team code is not a valid folder code: $codeConfigured")
    Write-Msg 'AGENT: ASK-TEAM-CODE'
    Write-Msg 'Ask the dev to set config.json team to a letters-and-digits code (for example PP). Nothing was changed.'
    exit 1
}

$targetCode = $codeConfigured
$teamArg = ([string]$Team).Trim()
if ($teamArg) {
    if (-not (Test-TeamCodeSafe $teamArg)) {
        Write-Msg ("[Kit] -Team is not a valid folder code: $teamArg")
        exit 1
    }
    if (-not $teamArg.Equals($codeConfigured, [System.StringComparison]::OrdinalIgnoreCase)) {
        if (-not $Confirm) {
            Write-Msg 'AGENT: TEAM-SCOPE-CONFIRM'
            Write-Msg ("This clone's team is $codeConfigured. Refusing to edit team\$teamArg\SCOPE.md. After the dev explicitly agrees, re-run with -Team $teamArg -Confirm. Nothing was changed.")
            exit 1
        }
        Write-Msg ("[Kit] Dev confirmed edit of team $teamArg (clone team is $codeConfigured).")
    }
    $targetCode = $teamArg
}

$relWin = "team\$targetCode\SCOPE.md"
$relPosix = "team/$targetCode/SCOPE.md"
$scopePath = Join-Kit $relWin
Write-Msg ("[Kit] Team code: $targetCode")
Write-Msg ("[Kit] Scope file: $relWin")

if ($set -ne 'Remove') {
    $secName = Resolve-SectionName $Section
    if (-not $secName) {
        Write-Msg 'AGENT: TEAM-SCOPE-USAGE'
        Write-Msg 'Pass -Section as one of: Announcements, Regression defects, Focus (or Focus items), Instructions. Notes is also accepted. Nothing was changed.'
        exit 1
    }
} else {
    $secName = Resolve-SectionName $Section
}

$itemText = ''
if ($set -eq 'Add') { $itemText = ([string]$Add).Trim() }
elseif ($set -eq 'FromFile') {
    $fp = $FromFile
    if (-not [System.IO.Path]::IsPathRooted($fp)) { $fp = Join-Path (Get-Location) $fp }
    if (-not (Test-Path -LiteralPath $fp)) {
        Write-Msg ("[Kit] -FromFile not found: $FromFile")
        exit 1
    }
    $itemText = [System.IO.File]::ReadAllText($fp).Trim()
} else {
    $itemText = ([string]$Remove).Trim()
}
if (-not $itemText) {
    Write-Msg '[Kit] The item text is empty. Nothing was changed.'
    exit 1
}

if (-not (Test-Path -LiteralPath $scopePath)) {
    Write-Msg 'AGENT: TEAM-SCOPE-MISSING'
    Write-Msg ("$relWin is missing. Ask the dev or kit owner to add it from templates\team-scope.template.md. Nothing was changed.")
    exit 1
}

$author = Get-GitUserName
if (-not $author) {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg 'git user.name is not set (or is not ASCII). Ask the dev to set it (git config user.name), then re-run. Nothing was changed.'
    exit 1
}
$date = Get-TodayDate

$origBytes = [System.IO.File]::ReadAllText($scopePath)
$nl = Get-FileNewlines $origBytes
$text = Normalize-Newlines $origBytes
$text = $text.TrimEnd("`n")

if ($secName -eq 'Instructions' -or $secName -eq 'Notes' -or $secName -eq 'Focus items' -or $secName -eq 'Announcements' -or $secName -eq 'Regression defects') {
    if ($set -ne 'Remove' -or $secName) {
        $ph = 'None.'
        $text = Ensure-Section $text $secName $ph
    }
}

$sectionsToTry = New-Object System.Collections.Generic.List[string]
if ($secName) { $sectionsToTry.Add($secName) }
else {
    foreach ($n in @('Announcements', 'Regression defects', 'Focus items', 'Instructions', 'Notes')) { $sectionsToTry.Add($n) }
}

$result = $null
$usedSection = ''
$multiHits = 0
foreach ($trySec in $sectionsToTry) {
    $span = Get-SectionSpan $text $trySec
    if (-not $span) { continue }
    $body = Get-BodyLines $span
    if ($trySec -eq 'Regression defects') {
        if ($set -eq 'Remove') { $one = Add-DefectItem $body $null $date $author $true $itemText }
        else { $one = Add-DefectItem $body (Parse-DefectAdd $itemText) $date $author $false $itemText }
    } else {
        if ($set -eq 'Remove') { $one = Add-ListItem $body '' $true $itemText }
        else {
            $entry = Format-ListEntry $date $author $itemText
            $one = Add-ListItem $body $entry $false $itemText
        }
    }
    if ($set -eq 'Remove') {
        if ($one.Ok) { $result = $one; $usedSection = $trySec; $multiHits++; $textTry = $one }
        elseif ($one.Reason -eq 'MULTI') { $multiHits = 99 }
    } else {
        $result = $one
        $usedSection = $trySec
        break
    }
}

if ($set -eq 'Remove' -and $multiHits -gt 1) {
    Write-Msg 'AGENT: TEAM-SCOPE-USAGE'
    Write-Msg 'That -Remove text matched more than one entry. Pass -Section and a more specific match. Nothing was changed.'
    exit 1
}

if (-not $result) {
    Write-Msg 'AGENT: TEAM-SCOPE-USAGE'
    Write-Msg 'The section was not found in SCOPE.md and could not be added. Nothing was changed.'
    exit 1
}
if (-not $result.Ok) {
    if ($result.Reason -eq 'NOMATCH') {
        Write-Msg 'AGENT: TEAM-SCOPE-USAGE'
        Write-Msg ("No entry in $usedSection matched that -Remove text. Nothing was changed.")
        exit 1
    }
    if ($result.Reason -eq 'MULTI') {
        Write-Msg 'AGENT: TEAM-SCOPE-USAGE'
        Write-Msg 'That -Remove text matched more than one entry in the section. Use a more specific match. Nothing was changed.'
        exit 1
    }
    if ($result.Reason -eq 'DUP') {
        Write-Msg 'AGENT: TEAM-SCOPE-UNCHANGED'
        Write-Msg 'That item is already present in the section. Nothing was changed.'
        exit 0
    }
    Write-Msg 'AGENT: TEAM-SCOPE-USAGE'
    Write-Msg 'The edit could not be applied. Nothing was changed.'
    exit 1
}

$span2 = Get-SectionSpan $text $usedSection
$newText = Set-SectionBody $span2 $result.Lines
$newText = Set-DateUpdated $newText $date
$newText = $newText.TrimEnd("`n") + "`n"

Write-Msg ("[Kit] Section: $usedSection")
Write-Msg '[Kit] Entry:'
Write-Msg ([string]$result.Entry)

if ($DryRun) {
    $tmp = Join-Kit 'tmp\team-scope-dryrun.md'
    $tmpDir = Split-Path -Parent $tmp
    if (-not (Test-Path -LiteralPath $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null }
    Write-FileUtf8 $tmp $newText $nl
    $diffR = Invoke-Git 'diff' '--no-index' '--' $relPosix 'tmp/team-scope-dryrun.md'
    # git diff --no-index may be exit 1 when different
    $issues = Find-SafetyIssues $diffR.Text
    try { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } catch { }
    if (@($issues).Count -gt 0) { Write-SafetyBlock $issues; exit 1 }
    Write-Msg 'AGENT: TEAM-SCOPE-DRY-RUN'
    Write-Msg 'Safety check passed. Re-run without -DryRun (after the dev agrees) to commit and push. Nothing was written to SCOPE.md.'
    exit 0
}

if (-not (Get-GitExe)) {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg 'git was not found on PATH. Nothing was changed.'
    exit 1
}
if (-not (Test-Path -LiteralPath (Join-Kit '.git'))) {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg 'This folder is not a git clone, so the scope file cannot be pushed. Nothing was changed.'
    exit 1
}

$branch = Get-HeadBranch
if ($branch -ne 'main') {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg ("This clone is on branch '$branch', not main. Switch to main and re-run so the change can be pushed to main (or so a scope/* PR branch can be created from a failed main push). Nothing was changed.")
    exit 1
}

if (Test-ScopeAlreadyDirty $relPosix) {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg ("$relWin already has uncommitted changes. Commit, revert, or stash them first. Nothing was changed by this command.")
    exit 1
}

$stagedBefore = @(Get-StagedFiles)
if (@($stagedBefore).Count -gt 0) {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg 'Other files are already staged. Unstage them first. This tool commits only the team SCOPE.md path. Nothing was changed.'
    exit 1
}

Write-FileUtf8 $scopePath $newText $nl

$diffText = Get-UnifiedDiff $relPosix
if (-not $diffText.Trim()) {
    Write-Msg 'AGENT: TEAM-SCOPE-UNCHANGED'
    Write-Msg 'No file change resulted. Nothing was committed.'
    exit 0
}

$issues = Find-SafetyIssues $diffText
if (@($issues).Count -gt 0) {
    Write-SafetyBlock $issues
    # restore file
    Write-FileUtf8 $scopePath (Normalize-Newlines $origBytes) $nl
    Write-Msg "[Kit] Restored $relWin (no commit)."
    exit 1
}

$addR = Invoke-Git 'add' '--' $relPosix
if ($addR.ExitCode -ne 0) {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg 'git add of the SCOPE.md path failed. The working tree may still have the edit; it was not committed.'
    if ($addR.Text) { Write-Msg $addR.Text }
    exit 1
}

$staged = @(Get-StagedFiles)
$badStage = $false
if (@($staged).Count -ne 1) { $badStage = $true }
elseif ($staged[0] -ne $relPosix) { $badStage = $true }
foreach ($s in $staged) {
    $low = $s.ToLowerInvariant()
    if ($low -eq 'config.json' -or $low.StartsWith('local/')) { $badStage = $true }
}
if ($badStage) {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg 'Refusing to commit because the index is not exactly the one SCOPE.md path (config.json and local\ are never committed by this tool). Run git status, unstage extra files, and ask the dev for help if needed.'
    Invoke-Git 'reset' '-q' '--' $relPosix | Out-Null
    Write-FileUtf8 $scopePath (Normalize-Newlines $origBytes) $nl
    exit 1
}

$msg = ([string]$Message).Trim()
if (-not $msg) {
    if ($set -eq 'Remove') { $msg = "Update team $targetCode SCOPE.md: remove item in $usedSection." }
    else { $msg = "Update team $targetCode SCOPE.md: add item in $usedSection." }
}
$msg = Convert-ToAsciiName $msg
if (-not $msg) { $msg = "Update team $targetCode SCOPE.md." }

$cm = Invoke-Git 'commit' '-m' $msg '--' $relPosix
if ($cm.ExitCode -ne 0) {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg 'git commit failed. Nothing was pushed.'
    if ($cm.Text) { Write-Msg $cm.Text }
    exit 1
}
Write-Msg ("[Kit] Committed $relPosix only: $msg")

$pull = Invoke-Git 'pull' '--rebase' '--autostash' '--' 'origin' 'main'
if ($pull.ExitCode -ne 0) {
    Write-Msg 'AGENT: TEAM-SCOPE-REBASE-FAILED'
    Write-Msg 'git pull --rebase --autostash origin main failed. The local commit was not pushed. A rebase may be in progress; this tool will abort the rebase to leave the repo usable.'
    if ($pull.Text) { Write-Msg $pull.Text }
    Invoke-Git 'rebase' '--abort' | Out-Null
    Write-Msg 'Ask the dev to resolve the rebase with you, or inspect git status. The SCOPE.md commit is still local until a successful rebase and push.'
    exit 1
}

$push = Invoke-Git 'push' '--' 'origin' 'main'
if ($push.ExitCode -eq 0) {
    Write-Msg 'AGENT: TEAM-SCOPE-PUSHED'
    Write-Msg "Pushed $relWin to origin/main. Other agents will get this change on their next pull or daily kit update."
    exit 0
}

Write-Msg '[Kit] Push to origin/main was rejected.'
if ($push.Text) { Write-Msg $push.Text }

$br = "scope/$targetCode-$date"
# if the branch already exists remotely, append a time suffix
$check = Invoke-Git 'ls-remote' '--heads' 'origin' $br
if ($check.Text -and ($check.Text.Trim() -ne '')) {
    $br = "scope/$targetCode-$date-" + [DateTime]::Now.ToString('HHmm')
}

$mk = Invoke-Git 'branch' $br
if ($mk.ExitCode -ne 0) {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg ("Could not create fallback branch $br. The SCOPE.md commit is still on local main and was not pushed. Tell the dev.")
    if ($mk.Text) { Write-Msg $mk.Text }
    exit 1
}

$p2 = Invoke-Git 'push' '-u' '--' 'origin' $br
if ($p2.ExitCode -ne 0) {
    Write-Msg 'AGENT: TEAM-SCOPE-GIT'
    Write-Msg ("Push to main failed, and push of fallback branch $br also failed. The SCOPE.md commit is still on local main. Tell the dev. Do not force-push.")
    if ($p2.Text) { Write-Msg $p2.Text }
    exit 1
}

# Move local main back so a later /update-kit fast-forward still works.
$rs = Invoke-Git 'reset' '--keep' 'origin/main'
if ($rs.ExitCode -ne 0) {
    Write-Msg 'AGENT: TEAM-SCOPE-PR'
    Write-Msg ("Pushed branch $br because the push to main was rejected (no write access or branch protection). Could not reset local main to origin/main; ask the dev to inspect git status.")
    $cmp = Get-CompareUrl (Get-OriginUrl) $br
    if ($cmp) { Write-Msg ("Open a pull request: $cmp") }
    else { Write-Msg "Create a pull request from branch $br into main (origin is not a GitHub URL this tool can turn into a compare link)." }
    exit 0
}

$cmp = Get-CompareUrl (Get-OriginUrl) $br
Write-Msg 'AGENT: TEAM-SCOPE-PR'
Write-Msg "The push to main was rejected (no write access or branch protection). The change was pushed on branch $br and local main was reset to origin/main."
if ($cmp) {
    Write-Msg "Tell the dev to open a pull request: $cmp"
} else {
    Write-Msg "Tell the dev to open a pull request from branch $br into main. (origin is not a GitHub URL this tool can turn into a compare link.)"
}
Write-Msg 'Developers need write access to the repo to push SCOPE.md directly to main; otherwise this PR fallback is the path.'
exit 0
