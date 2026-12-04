<#
  _Ppm.ps1 - helpers for filing PPM docs into the team SharePoint folder (synced by OneDrive).
  Dot-source after _Common.ps1 (needs Join-Kit, Get-KitConfig). Windows PowerShell 5.1 compatible, pure ASCII.
  Layout (the team's existing structure):
    <team synced folder>\PPM - TC + CR\<CODE> CY<yy> PI <nn>\<Mon YYYY>\{CR, Manual Steps, TC, Test Attestation}
    <team synced folder>\PPM - TC + CR\<CODE> CY<yy> PI <nn>\Defects\            (defect docs, no subfolders)
#>
. "$PSScriptRoot\_Xlsx.ps1"

$script:PpmRootName = 'PPM - TC + CR'
$script:PpmTemplateName = 'Template for release folder'
$script:PpmReleaseSubfolders = @('CR', 'Manual Steps', 'TC', 'Test Attestation')
$script:PpmMonthAbbr = @('Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec')
$script:PpmDefaultWorkbookName = '{TEAM} {RELEASE} Release.xlsx'

function Get-PpmTeamCode {
    $cfg = Get-KitConfig
    $t = ''
    if ($cfg.Contains('team')) { $t = [string]$cfg['team'] }
    $t = $t.Trim()
    if (-not $t -or (Test-CredPlaceholder $t) -or $t -notmatch '^[A-Za-z0-9]{1,16}$') { return 'PP' }
    return $t.ToUpperInvariant()
}

function Get-PpmRecordPath { return (Join-Kit 'local\team-ppm-folder.json') }

function Get-RecordedPpmFolder {
    $p = Get-PpmRecordPath
    if (-not (Test-Path -LiteralPath $p)) { return '' }
    try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { return '' }
    if ($j.PSObject.Properties['teamFolder'] -and $j.teamFolder) { return ([string]$j.teamFolder).Trim() }
    return ''
}

function Find-ChildDir([string]$parent, [string]$name) {
    # Case-insensitive exact folder name; '' when absent. Never creates.
    if (-not $parent -or -not (Test-Path -LiteralPath $parent -PathType Container)) { return '' }
    foreach ($d in @(Get-ChildItem -LiteralPath $parent -Directory -ErrorAction SilentlyContinue)) {
        if ($d.Name.Equals($name, [System.StringComparison]::OrdinalIgnoreCase)) { return $d.FullName }
    }
    return ''
}

function Get-PpmRoot([string]$teamFolder) {
    # '<team folder>\PPM - TC + CR' as it exists on disk ('' when missing).
    return (Find-ChildDir $teamFolder $script:PpmRootName)
}

function ConvertTo-StoryId([string]$s) {
    # 'B-123456' / 'B123456' / 'd 123456' / '123456' (stories assumed) -> Kind, Num, Key (B123456), Display (B-123456); $null when invalid.
    $m = [regex]::Match(([string]$s).Trim(), '^(?i)([BD])?[- ]?(\d{3,9})$')
    if (-not $m.Success) { return $null }
    $k = 'B'
    if ($m.Groups[1].Success) { $k = $m.Groups[1].Value.ToUpperInvariant() }
    $n = $m.Groups[2].Value
    return @{ Kind = $k; Num = $n; Key = ($k + $n); Display = ($k + '-' + $n); IsDefect = ($k -eq 'D') }
}

function ConvertTo-Initials([string]$s) {
    $t = ([string]$s).Trim().ToUpperInvariant()
    if ($t -notmatch '^[A-Z]{2,4}$') { return '' }
    return $t
}

function ConvertTo-ReleaseInfo([string]$s) {
    # 'YYYY-MM' / 'YYYY-MM-DD' (day dropped) / 'Oct 2025' / 'October 2025' / 'Oct 9, 2025' -> Year, Month, Folder ('Oct 2025'), Key ('2025-10'), Heading.
    $t = ([string]$s).Trim()
    $y = 0; $mo = 0
    $m = [regex]::Match($t, '^(\d{4})-(\d{1,2})(-\d{1,2})?$')
    if ($m.Success) { $y = [int]$m.Groups[1].Value; $mo = [int]$m.Groups[2].Value }
    else {
        $m = [regex]::Match($t, '^(?i)([A-Za-z]{3,9})\.?\s+(?:\d{1,2},?\s+)?(\d{4})$')
        if ($m.Success) {
            $pre = $m.Groups[1].Value.Substring(0, 3).ToLowerInvariant()
            for ($i = 0; $i -lt 12; $i++) { if ($script:PpmMonthAbbr[$i].ToLowerInvariant() -eq $pre) { $mo = $i + 1 } }
            $y = [int]$m.Groups[2].Value
        }
    }
    if ($mo -lt 1 -or $mo -gt 12 -or $y -lt 2000 -or $y -gt 2100) { return $null }
    $abbr = $script:PpmMonthAbbr[$mo - 1]
    $key = ('{0:D4}-{1:D2}' -f $y, $mo)
    return @{ Year = $y; Month = $mo; Folder = ($abbr + ' ' + $y); Key = $key; Heading = ($key + ' (' + $abbr + ' ' + $y + ')') }
}

function Get-DirReleaseKey([string]$dirName) {
    # Folder name -> @{ Key; HasDay } for 'Oct 2025', 'October 2025', 'Sept 20, 2025'; $null when it is not a release-style name.
    $m = [regex]::Match($dirName.Trim(), '^(?i)([A-Za-z]{3,9})\.?\s+(\d{1,2},?\s+)?(\d{4})$')
    if (-not $m.Success) { return $null }
    $ri = ConvertTo-ReleaseInfo ($m.Groups[1].Value + ' ' + $m.Groups[3].Value)
    if (-not $ri) { return $null }
    return @{ Key = $ri.Key; HasDay = $m.Groups[2].Success }
}

function ConvertTo-PiParts([string]$s) {
    # 'PP CY25 PI 05' / 'CY25 PI 5' / 'CY26-PI.05' / 'PI 5 CY25' -> Year (2 digits), Num -> $null when no CY + PI.
    $t = ([string]$s).Trim()
    $m = [regex]::Match($t, '(?i)CY\s*[-._]?\s*(\d{2,4}).*?PI\s*[-._ ]?\s*(\d{1,2})')
    if (-not $m.Success) { $m = [regex]::Match($t, '(?i)PI\s*[-._ ]?\s*(\d{1,2}).*?CY\s*[-._]?\s*(\d{2,4})'); if ($m.Success) { return (New-PiParts $m.Groups[2].Value $m.Groups[1].Value) } else { return $null } }
    return (New-PiParts $m.Groups[1].Value $m.Groups[2].Value)
}
function New-PiParts([string]$yr, [string]$num) {
    $y = $yr
    if ($y.Length -eq 4) { $y = $y.Substring(2) }
    if ($y.Length -ne 2) { return $null }
    return @{ Year = $y; Num = ('{0:D2}' -f [int]$num) }
}
function Get-PiFolderName([string]$team, $parts) { return ($team + ' CY' + $parts.Year + ' PI ' + $parts.Num) }
function Get-PiShort($parts) { return ('CY' + $parts.Year + ' PI ' + $parts.Num) }

function Get-PpmPiFolders([string]$ppmRoot, [string]$team) {
    # Existing PI folders, oldest first: @{ Name; Path; Parts }.
    $out = New-Object System.Collections.Generic.List[object]
    if (-not $ppmRoot) { return @() }
    foreach ($d in @(Get-ChildItem -LiteralPath $ppmRoot -Directory -ErrorAction SilentlyContinue)) {
        if ($d.Name -notmatch ('^(?i)' + [regex]::Escape($team) + '\s+CY\d{2}\s+PI\s+\d{1,2}$')) { continue }
        $pp = ConvertTo-PiParts $d.Name
        if ($pp) { $out.Add(@{ Name = $d.Name; Path = $d.FullName; Parts = $pp; Sort = ([int]$pp.Year * 100 + [int]$pp.Num) }) }
    }
    return @($out.ToArray() | Sort-Object { $_.Sort })
}

function Resolve-ReleaseDir([string]$piDir, $rel, [string]$explicit) {
    # Status: FOUND (use Path) | CREATE (Name to create) | CONFIRM (same month exists only as day-named folder(s): Others)
    if ($explicit) {
        $p = Find-ChildDir $piDir $explicit
        if ($p) { return @{ Status = 'FOUND'; Path = $p; Name = (Split-Path -Leaf $p); Others = @() } }
        return @{ Status = 'CREATE'; Path = ''; Name = $explicit; Others = @() }
    }
    $exact = Find-ChildDir $piDir $rel.Folder
    if ($exact) { return @{ Status = 'FOUND'; Path = $exact; Name = (Split-Path -Leaf $exact); Others = @() } }
    $dayNamed = New-Object System.Collections.Generic.List[string]
    foreach ($d in @(Get-ChildItem -LiteralPath $piDir -Directory -ErrorAction SilentlyContinue)) {
        $k = Get-DirReleaseKey $d.Name
        if (-not $k -or $k.Key -ne $rel.Key) { continue }
        if (-not $k.HasDay) { return @{ Status = 'FOUND'; Path = $d.FullName; Name = $d.Name; Others = @() } }
        $dayNamed.Add($d.Name)
    }
    if ($dayNamed.Count) { return @{ Status = 'CONFIRM'; Path = ''; Name = $rel.Folder; Others = $dayNamed.ToArray() } }
    return @{ Status = 'CREATE'; Path = ''; Name = $rel.Folder; Others = @() }
}

function New-ReleaseDir([string]$ppmRoot, [string]$piDir, [string]$name) {
    # Create from 'Template for release folder' when present, else the four subfolders. Returns @{ Path; FromTemplate }.
    $new = Join-Path $piDir $name
    $tpl = ''
    foreach ($d in @(Get-ChildItem -LiteralPath $ppmRoot -Directory -ErrorAction SilentlyContinue)) {
        if ($d.Name -like ($script:PpmTemplateName + '*')) { $tpl = $d.FullName; break }
    }
    $from = $false
    if ($tpl) {
        New-Item -ItemType Directory -Path $new -Force | Out-Null
        Copy-Item -Path (Join-Path $tpl '*') -Destination $new -Recurse -Force -ErrorAction SilentlyContinue
        $from = $true
    } else {
        New-Item -ItemType Directory -Path $new -Force | Out-Null
    }
    foreach ($s in $script:PpmReleaseSubfolders) {
        if (-not (Find-ChildDir $new $s)) { New-Item -ItemType Directory -Path (Join-Path $new $s) -Force | Out-Null }
    }
    return @{ Path = $new; FromTemplate = $from }
}

function Get-DocSpec([string]$type, $story, [string]$dev, [string]$reviewer) {
    # type: CR | TC | MS | L6. Returns @{ Sub; Stem; Pattern } or $null when initials are missing (Missing = which).
    $key = $story.Key
    switch ($type) {
        'CR' { if (-not $reviewer) { return @{ Missing = 'reviewer initials' } }; return @{ Sub = 'CR'; Stem = ($key + '_CR_' + $reviewer); Pattern = ('^' + [regex]::Escape($key) + '_CR_') } }
        'TC' { if (-not $dev) { return @{ Missing = 'dev initials' } }; return @{ Sub = 'TC'; Stem = ($key + '_TC_' + $dev); Pattern = ('^' + [regex]::Escape($key) + '_TC_') } }
        'MS' { return @{ Sub = 'Manual Steps'; Stem = ($key + '_Manual_Steps'); Pattern = ('^' + [regex]::Escape($key) + '_Manual_Steps') } }
        'L6' { return @{ Sub = 'Test Attestation'; Stem = ($key + '_L6_Results'); Pattern = ('^' + [regex]::Escape($key) + '_L6_Results') } }
    }
    return $null
}

function Get-FileHashText([string]$path) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs = [System.IO.File]::OpenRead($path)
    try { return [System.BitConverter]::ToString($sha.ComputeHash($fs)) } finally { $fs.Dispose(); $sha.Dispose() }
}

function Copy-PpmDoc {
    # Copy one doc into a target folder with the standard name. Never deletes or renames anything that exists.
    # Result.Status: FILED | UNCHANGED | REPLACED | EXISTS-DIFFERENT | EXISTS-OTHER-NAME | NO-SOURCE | ERROR
    param([string]$Source, [string]$TargetDir, $Spec, [switch]$Replace)
    $res = @{ Status = 'ERROR'; Target = ''; Note = ''; Others = @() }
    if (-not $Source -or -not (Test-Path -LiteralPath $Source -PathType Leaf)) { $res.Status = 'NO-SOURCE'; return $res }
    $ext = [System.IO.Path]::GetExtension($Source)
    $name = $Spec.Stem + $ext
    $dest = Join-Path $TargetDir $name
    $res.Target = $dest
    $others = @()
    if (Test-Path -LiteralPath $TargetDir -PathType Container) {
        $others = @(Get-ChildItem -LiteralPath $TargetDir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match ('(?i)' + $Spec.Pattern) -and $_.Name -ne $name })
    }
    $res.Others = @($others | ForEach-Object { $_.Name })
    try {
        if (Test-Path -LiteralPath $dest) {
            if ((Get-FileHashText $dest) -eq (Get-FileHashText $Source)) { $res.Status = 'UNCHANGED'; return $res }
            if (-not $Replace) { $res.Status = 'EXISTS-DIFFERENT'; return $res }
            Copy-Item -LiteralPath $Source -Destination $dest -Force
            $res.Status = 'REPLACED'
            return $res
        }
        if ($others.Count -and -not $Replace) { $res.Status = 'EXISTS-OTHER-NAME'; return $res }
        Copy-Item -LiteralPath $Source -Destination $dest
        $res.Status = 'FILED'
        if ($others.Count) { $res.Note = 'older file(s) with another name were left in place' }
        return $res
    } catch {
        $res.Status = 'ERROR'
        $res.Note = $_.Exception.Message
        return $res
    }
}

function Get-FiledDocNames([string]$dir, [string]$pattern) {
    if (-not $dir -or -not (Test-Path -LiteralPath $dir -PathType Container)) { return @() }
    return @(Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -match ('(?i)' + $pattern) -and $_.Name -notlike '~$*' } | Sort-Object Name | ForEach-Object { $_.Name })
}

function Get-WorkbookName([string]$team, [string]$releaseFolder) {
    $pat = $script:PpmDefaultWorkbookName
    $cfg = Get-KitConfig
    if ($cfg.Contains('ppmReleaseWorkbookName') -and [string]$cfg['ppmReleaseWorkbookName']) { $pat = [string]$cfg['ppmReleaseWorkbookName'] }
    $n = $pat.Replace('{TEAM}', $team).Replace('{RELEASE}', $releaseFolder)
    $n = ($n -replace '[\\/:*?"<>|]', '_').Trim()
    if ($n -notmatch '(?i)\.xlsx$') { $n = $n + '.xlsx' }
    return $n
}

function Update-ReleaseWorkbook {
    # Upsert one row (by Backlog Number) into the release folder's master workbook. Never deletes other rows; blank new cells never
    # blank existing ones. Status: OK | LOCKED | CONFIRM | CSV | ERROR.
    param([string]$ReleaseDir, [string]$Team, [string]$ReleaseFolder, $Row, [string]$WorkbookName = '')
    $out = @{ Status = 'ERROR'; Path = ''; Message = ''; Action = ''; Rows = 0 }
    $cols = @($script:ReleaseColumns)
    $idKey = 'Backlog Number'
    $id = [string]$Row[$idKey]
    if (-not $id) { $out.Message = 'row has no Backlog Number'; return $out }
    $path = ''
    if ($WorkbookName) { $path = Join-Path $ReleaseDir $WorkbookName }
    else {
        $want = Join-Path $ReleaseDir (Get-WorkbookName $Team $ReleaseFolder)
        if (Test-Path -LiteralPath $want) { $path = $want }
        else {
            $existing = @(Get-ChildItem -LiteralPath $ReleaseDir -File -Filter '*.xlsx' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '~$*' })
            if ($existing.Count -eq 1) { $path = $existing[0].FullName }
            elseif ($existing.Count -gt 1) {
                $out.Status = 'CONFIRM'
                $out.Message = ('the release folder has several workbooks (' + ((@($existing | ForEach-Object { $_.Name })) -join ', ') + '); ask the dev which is the master and re-run with -Workbook <name>')
                return $out
            } else { $path = $want }
        }
    }
    $out.Path = $path
    $headers = New-Object System.Collections.Generic.List[string]
    foreach ($c in $cols) { $headers.Add($c) }
    $rows = New-Object System.Collections.Generic.List[object]
    if (Test-Path -LiteralPath $path) {
        $t = Read-XlsxTable $path $idKey
        for ($try = 1; $try -lt 3 -and -not $t.ok -and $t.locked; $try++) { Start-Sleep -Seconds 3; $t = Read-XlsxTable $path $idKey }
        if (-not $t.ok -and $t.locked) { $out.Status = 'LOCKED'; $out.Message = 'the workbook is open in Excel or being synced; it was not changed'; return $out }
        if (-not $t.ok) { $out.Status = 'CONFIRM'; $out.Message = ('the existing workbook could not be read safely (' + $t.error + '); it was not changed'); return $out }
        if ($t.sheetCount -gt 1) { $out.Status = 'CONFIRM'; $out.Message = 'the existing workbook has more than one sheet; the kit only maintains a one-sheet table, so it was not changed'; return $out }
        if ($t.headers.Count) {
            $headers = New-Object System.Collections.Generic.List[string]
            foreach ($h in $t.headers) { $headers.Add($h) }
            foreach ($c in $cols) { if (-not $headers.Contains($c)) { $headers.Add($c) } }
        }
        foreach ($r in $t.rows) { $rows.Add($r) }
    }
    $hit = -1
    for ($i = 0; $i -lt $rows.Count; $i++) { if ([string]$rows[$i][$idKey] -eq $id) { $hit = $i } }
    if ($hit -ge 0) {
        foreach ($c in $cols) {
            $nv = [string]$Row[$c]
            if ($nv -ne '') { $rows[$hit][$c] = $nv }
        }
        $out.Action = 'updated'
    } else {
        $nr = [ordered]@{}
        foreach ($h in $headers) { $nr[$h] = ''; if ($Row.Contains($h)) { $nr[$h] = [string]$Row[$h] } }
        $rows.Add($nr)
        $out.Action = 'added'
    }
    $out.Rows = $rows.Count
    $w = Write-XlsxTable $path $headers.ToArray() $rows.ToArray() 'Release'
    if ($w.status -eq 'OK') {
        $chk = Read-XlsxTable $path $idKey
        if (-not $chk.ok -or $chk.rows.Count -ne $rows.Count) { $out.Message = 'written, but the read-back check did not match; open the workbook and look'; $out.Status = 'ERROR'; return $out }
        $out.Status = 'OK'; $out.Message = 'written'
        return $out
    }
    if ($w.status -eq 'LOCKED') { $out.Status = 'LOCKED'; $out.Message = $w.message; return $out }
    # Writing the xlsx failed for another reason: CSV fallback beside it (same upsert), and say so.
    $csvPath = [System.IO.Path]::ChangeExtension($path, '.csv')
    try {
        if ((Test-Path -LiteralPath $csvPath) -and -not (Test-Path -LiteralPath $path)) {
            # an earlier fallback CSV: keep its rows (upsert this story into them)
            $csvRows = New-Object System.Collections.Generic.List[object]
            foreach ($cr in @(Import-Csv -LiteralPath $csvPath)) {
                $h = [ordered]@{}
                foreach ($p in $cr.PSObject.Properties) { $h[$p.Name] = [string]$p.Value; if (-not $headers.Contains($p.Name)) { $headers.Add($p.Name) } }
                if ([string]$h[$idKey] -ne $id) { $csvRows.Add($h) }
            }
            $mine = $rows | Where-Object { [string]$_[$idKey] -eq $id } | Select-Object -First 1
            $rows = $csvRows
            if ($mine) { $rows.Add($mine) }
        }
        $q = { param($v) '"' + ([string]$v).Replace('"', '""') + '"' }
        $lines = New-Object System.Collections.Generic.List[string]
        $lines.Add((@($headers | ForEach-Object { & $q $_ }) -join ','))
        foreach ($r in $rows) { $lines.Add((@($headers | ForEach-Object { & $q $r[$_] }) -join ',')) }
        [System.IO.File]::WriteAllText($csvPath, (($lines -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding $true))
        $out.Status = 'CSV'; $out.Path = $csvPath; $out.Message = ('the xlsx could not be written (' + $w.message + '); wrote a CSV instead')
        return $out
    } catch {
        $out.Status = 'ERROR'; $out.Message = ('xlsx failed (' + $w.message + ') and the CSV fallback failed (' + $_.Exception.Message + ')')
        return $out
    }
}
