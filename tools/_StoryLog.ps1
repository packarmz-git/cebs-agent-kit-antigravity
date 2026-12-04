<#
  _StoryLog.ps1 - read / edit the team story log (team\<CODE>\STORIES.md). Pure text functions, no git.
  Dot-source after _Common.ps1. Windows PowerShell 5.1, pure ASCII.
  Format: one "## YYYY-MM (Mon YYYY)" section per release (year and month only), newest first, one table per
  section with one row per story or defect:
    | Story | Title | Dev | Reviewer | PI | Status | CR | TC | Manual | L6 |
  CR / TC / Manual / L6 hold: yes | no | n/a | pending. Status: In progress | Complete | L6 filed | Released.
  The repo is PUBLIC: only IDs, short neutral titles, initials, PI and release month go in this file.
#>
$script:StoryLogCols = @('Story', 'Title', 'Dev', 'Reviewer', 'PI', 'Status', 'CR', 'TC', 'Manual', 'L6')
$script:StoryStatuses = @('In progress', 'Complete', 'L6 filed', 'Released')
$script:StoryDocValues = @('yes', 'no', 'n/a', 'pending')

function Get-StoryLogRel([string]$team) { return ('team/' + $team + '/STORIES.md') }

function Get-StoryLogTeamName([string]$team) {
    $p = Join-Kit ('team\' + $team + '\SCOPE.md')
    if (Test-Path -LiteralPath $p) {
        $first = @(Get-Content -LiteralPath $p -TotalCount 3 | Where-Object { $_ -match '^#\s+' } | Select-Object -First 1)
        if ($first.Count) {
            $m = [regex]::Match($first[0], '^#\s+Team scope of work:\s*(.+?)\s*\(' + [regex]::Escape($team) + '\)\s*$')
            if ($m.Success) { return $m.Groups[1].Value }
        }
    }
    return $team
}

function New-StoryLogPreamble([string]$team, [string]$teamName) {
    $l = New-Object System.Collections.Generic.List[string]
    $l.Add('# Stories worked: ' + $teamName + ' (' + $team + ')')
    $l.Add('')
    $l.Add('Kept by the agents with `tools/Update-StoryLog.ps1` (do not edit the tables by hand). One row per story or defect, grouped by release month (year and month only, no day). The agent adds a row when a story is complete and updates it when the L6 results are filed. Newest release first.')
    $l.Add('')
    $l.Add('This repository is public: only the story ID, a short neutral title, initials, the PI and the release month. Never customer data, account numbers, names, user paths or host names. The PPM documents themselves live in the team SharePoint folder under "PPM - TC + CR".')
    $l.Add('')
    $l.Add('Columns: CR = human code review filed, TC = test case file filed, Manual = manual steps file (n/a when the story has none), L6 = L6 test results filed. Values: yes, no, n/a, pending.')
    return @($l.ToArray())
}

function Split-StoryRow([string]$line) {
    $t = $line.Trim()
    if ($t.StartsWith('|')) { $t = $t.Substring(1) }
    if ($t.EndsWith('|')) { $t = $t.Substring(0, $t.Length - 1) }
    $cells = @($t -split '\|' | ForEach-Object { $_.Trim() })
    $e = [ordered]@{}
    for ($i = 0; $i -lt $script:StoryLogCols.Count; $i++) {
        $v = ''
        if ($i -lt $cells.Count) { $v = $cells[$i] }
        $e[$script:StoryLogCols[$i]] = $v
    }
    return $e
}

function ConvertFrom-StoryLog([string]$text) {
    # -> @{ Preamble = string[]; Sections = ordered hashtable key -> @{ Heading; Rows = list; Extra = list } }
    $lines = @(($text -replace "`r`n", "`n" -replace "`r", "`n") -split "`n")
    $pre = New-Object System.Collections.Generic.List[string]
    $secs = [ordered]@{}
    $cur = $null
    foreach ($ln in $lines) {
        $h = [regex]::Match($ln, '^##\s+(\d{4}-\d{2})\b.*$')
        if ($h.Success) {
            $key = $h.Groups[1].Value
            if (-not $secs.Contains($key)) { $secs[$key] = @{ Heading = $ln.Trim(); Rows = (New-Object System.Collections.Generic.List[object]); Extra = (New-Object System.Collections.Generic.List[string]) } }
            $cur = $secs[$key]
            continue
        }
        if ($null -eq $cur) { $pre.Add($ln); continue }
        if ($ln -match '^\|\s*[BD]-\d+\s*\|') { $cur.Rows.Add((Split-StoryRow $ln)); continue }
        if ($ln -match '^\|\s*Story\s*\|' -or $ln -match '^\|\s*-{2,}') { continue }
        if ($ln.Trim() -eq '') { continue }
        $cur.Extra.Add($ln)
    }
    while ($pre.Count -gt 0 -and $pre[$pre.Count - 1].Trim() -eq '') { $pre.RemoveAt($pre.Count - 1) }
    return @{ Preamble = @($pre.ToArray()); Sections = $secs }
}

function Get-StorySortKey($row) {
    $m = [regex]::Match([string]$row['Story'], '^([BD])-(\d+)$')
    if (-not $m.Success) { return ('9' + [string]$row['Story']) }
    return ($m.Groups[1].Value + $m.Groups[2].Value.PadLeft(10, '0'))
}

function ConvertTo-StoryLog($doc) {
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($l in $doc.Preamble) { $out.Add($l) }
    $keys = @($doc.Sections.Keys | Sort-Object -Descending)
    foreach ($k in $keys) {
        $s = $doc.Sections[$k]
        if ($s.Rows.Count -eq 0 -and $s.Extra.Count -eq 0) { continue }
        $out.Add('')
        $out.Add($s.Heading)
        $out.Add('')
        $out.Add('| ' + ($script:StoryLogCols -join ' | ') + ' |')
        $out.Add('| ' + ((@($script:StoryLogCols | ForEach-Object { '---' })) -join ' | ') + ' |')
        foreach ($r in @($s.Rows.ToArray() | Sort-Object { Get-StorySortKey $_ })) {
            $out.Add('| ' + ((@($script:StoryLogCols | ForEach-Object { [string]$r[$_] })) -join ' | ') + ' |')
        }
        if ($s.Extra.Count) { $out.Add(''); foreach ($x in $s.Extra) { $out.Add($x) } }
    }
    return (([string]::Join("`n", $out.ToArray())) + "`n")
}

function Find-StoryEntry($doc, [string]$display) {
    foreach ($k in $doc.Sections.Keys) {
        foreach ($r in $doc.Sections[$k].Rows) { if ([string]$r['Story'] -eq $display) { return @{ Release = $k; Row = $r } } }
    }
    return $null
}

function Get-StatusRank([string]$s) {
    for ($i = 0; $i -lt $script:StoryStatuses.Count; $i++) { if ($script:StoryStatuses[$i] -eq $s) { return $i } }
    return -1
}

function Clean-StoryTitle([string]$t) {
    $s = ([string]$t -replace '[\r\n\t|]+', ' ').Trim()
    $s = ($s -replace '\s+', ' ')
    if ($s.Length -gt 80) { $s = $s.Substring(0, 80).TrimEnd() }
    return $s
}

function Set-StoryEntry {
    # Upsert a row by story ID; supplied fields win, others keep the old value. Moves the row when the release changes.
    # $change keys: Title Dev Reviewer Pi Status Cr Tc Manual L6 Release ReleaseHeading (strings; absent/empty = keep).
    # Returns @{ Text; Row; Release; Action ('added'|'updated'|'moved'); Error }.
    param([string]$Text, [string]$Display, $Change, [string]$Team, [string]$TeamName, [switch]$ForceStatus)
    $res = @{ Text = ''; Row = $null; Release = ''; Action = ''; Error = '' }
    if ($Text.Trim()) { $doc = ConvertFrom-StoryLog $Text } else { $doc = @{ Preamble = (New-StoryLogPreamble $Team $TeamName); Sections = ([ordered]@{}) } }
    if ($doc.Preamble.Count -eq 0) { $doc.Preamble = (New-StoryLogPreamble $Team $TeamName) }
    $old = Find-StoryEntry $doc $Display
    $row = [ordered]@{}
    foreach ($c in $script:StoryLogCols) { $row[$c] = '' }
    $row['Story'] = $Display
    $row['Title'] = '-'; $row['Dev'] = '-'; $row['Reviewer'] = '-'; $row['PI'] = '-'; $row['Status'] = 'In progress'
    $row['CR'] = 'no'; $row['TC'] = 'no'; $row['Manual'] = 'n/a'; $row['L6'] = 'pending'
    $relKey = ''
    $heading = ''
    if ($old) {
        foreach ($c in $script:StoryLogCols) { if ([string]$old.Row[$c] -ne '') { $row[$c] = [string]$old.Row[$c] } }
        $relKey = $old.Release
    }
    $map = @{ Title = 'Title'; Dev = 'Dev'; Reviewer = 'Reviewer'; Pi = 'PI'; Cr = 'CR'; Tc = 'TC'; Manual = 'Manual'; L6 = 'L6' }
    foreach ($k in $map.Keys) {
        if ($Change.Contains($k) -and [string]$Change[$k] -ne '') { $row[$map[$k]] = [string]$Change[$k] }
    }
    if ($Change.Contains('Status') -and [string]$Change['Status'] -ne '') {
        $ns = [string]$Change['Status']
        if ($ForceStatus -or (Get-StatusRank $ns) -ge (Get-StatusRank ([string]$row['Status']))) { $row['Status'] = $ns }
    }
    if ($row['L6'] -eq 'yes' -and (Get-StatusRank $row['Status']) -lt 2) { $row['Status'] = 'L6 filed' }
    $newKey = $relKey
    if ($Change.Contains('Release') -and [string]$Change['Release']) { $newKey = [string]$Change['Release']; $heading = [string]$Change['ReleaseHeading'] }
    if (-not $newKey) { $res.Error = 'no release for this story yet (give -Release YYYY-MM)'; return $res }
    if ($old -and $old.Release -ne $newKey) {
        [void]$doc.Sections[$old.Release].Rows.Remove($old.Row)
        $res.Action = 'moved'
    } elseif ($old) {
        [void]$doc.Sections[$newKey].Rows.Remove($old.Row)
        $res.Action = 'updated'
    } else { $res.Action = 'added' }
    if (-not $doc.Sections.Contains($newKey)) {
        if (-not $heading) { $heading = '## ' + $newKey }
        $doc.Sections[$newKey] = @{ Heading = $heading; Rows = (New-Object System.Collections.Generic.List[object]); Extra = (New-Object System.Collections.Generic.List[string]) }
    }
    $doc.Sections[$newKey].Rows.Add($row)
    $res.Row = $row; $res.Release = $newKey
    $res.Text = ConvertTo-StoryLog $doc
    return $res
}

function Remove-StoryEntry([string]$Text, [string]$Display) {
    $doc = ConvertFrom-StoryLog $Text
    $old = Find-StoryEntry $doc $Display
    if (-not $old) { return @{ Text = $Text; Found = $false } }
    [void]$doc.Sections[$old.Release].Rows.Remove($old.Row)
    return @{ Text = (ConvertTo-StoryLog $doc); Found = $true }
}

function Format-StoryRowText($row) {
    return ('| ' + ((@($script:StoryLogCols | ForEach-Object { [string]$row[$_] })) -join ' | ') + ' |')
}
