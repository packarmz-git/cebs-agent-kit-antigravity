<#
  _KitFeedback.ps1 - shared helpers for kit feedback (1.1.46): KB gaps (Log-KbGap.ps1), kit bug reports
  (Report-KitBug.ps1) and the summary (Show-KitFeedback.ps1). Dot-source after _Common.ps1.
  Windows PowerShell 5.1, pure ASCII.
  Destination: the locally synced TOP-LEVEL Enterprise Case Documents library (path recorded by
  tools\Show-TeamSync.ps1 in local\enterprise-case-documents-sync.json; older local\team-sync.json is read too),
  folder <config kitFeedbackFolder, default 'CaseCrusadersSystems\CEBS Agent Kit' = SharePoint Documents/CaseCrusadersSystems/
  CEBS Agent Kit> with subfolders 'KB Gaps' and 'Bug Reports' (Resolve-KfBase: root synced as Documents / Shared
  Documents, or a sync that starts at a subfolder).
  ONE small markdown file per entry (<yyyy-MM-dd-HHmm>_<TEAM>_<initials>_<slug>.md), so OneDrive edits from
  different devs never conflict. Not synced -> the file waits in local\kit-feedback-queue\<subfolder>\ and is
  moved over by the next Kit-Health / daily run (Show-KitFeedback.ps1 -Health) or -Flush.
  Secrets are stripped (Hide-Secrets plus password / token / key = value shapes). Never git: FedEx enterprise
  GitHub accounts cannot push to the public repo.
#>

$script:KfKinds = @{
    gap = @{ Sub = 'KB Gaps'; Label = 'KB gap'; Type = 'kb-gap' }
    bug = @{ Sub = 'Bug Reports'; Label = 'Kit bug'; Type = 'bug' }
}

function Get-KfSyncRoot {
    # The recorded local path of the Enterprise Case Documents library root, or '' when not recorded / missing.
    foreach ($rel in @('local\enterprise-case-documents-sync.json', 'local\team-sync.json')) {
        $p = Join-Kit $rel
        if (-not (Test-Path -LiteralPath $p)) { continue }
        try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { continue }
        foreach ($k in @('enterpriseCaseDocumentsPath', 'sharePointSyncPath')) {
            if ($j.PSObject.Properties[$k] -and $j.$k) {
                $f = ([string]$j.$k).Trim()
                if ($f -and (Test-Path -LiteralPath $f -PathType Container)) { return $f }
                return ''
            }
        }
    }
    return ''
}

function Get-KfFolderName {
    # Relative path of the feedback folder inside the synced library root (config kitFeedbackFolder;
    # default 'CaseCrusadersSystems\CEBS Agent Kit' = Documents/CaseCrusadersSystems/CEBS Agent Kit on SharePoint).
    $cfg = Get-KitConfig
    $n = ''
    if ($cfg.Contains('kitFeedbackFolder')) { $n = ([string]$cfg['kitFeedbackFolder']).Trim() }
    $segs = @(Get-KfSegments $n)
    if (-not $n -or (Test-CredPlaceholder $n) -or -not $segs.Count) { return 'CaseCrusadersSystems\CEBS Agent Kit' }
    return ($segs -join '\')
}

function Get-KfSegments([string]$rel) {
    # 'Documents/CaseCrusadersSystems/CEBS Agent Kit' -> CaseCrusadersSystems, CEBS Agent Kit (a leading library
    # name Documents / Shared Documents is dropped: the recorded sync path already is the library root).
    $s = @(([string]$rel) -split '[\\/]+' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    foreach ($x in $s) { if ($x -match '[:*?"<>|]' -or $x -match '^\.+$') { return @() } }
    if ($s.Count -gt 1 -and $s[0] -match '^(?i)(shared )?documents$') { $s = @($s | Select-Object -Skip 1) }
    return $s
}

function Test-KfLeafMatch([string]$leaf, [string]$seg) {
    # OneDrive names a synced library or subfolder '<seg>' or '<site> - <library> - <seg>'.
    return ($leaf -ieq $seg -or $leaf.EndsWith(' - ' + $seg, [StringComparison]::OrdinalIgnoreCase))
}

function Resolve-KfBase {
    # Finds <library root>\<kitFeedbackFolder>. Returns @{ Path; State }: State ok | not-synced | folder-missing.
    # Handles the root synced as 'Documents' or 'Shared Documents' (or a parent that holds one), and a sync that
    # starts at a subfolder (CaseCrusadersSystems or CEBS Agent Kit itself, also as '<site> - <lib> - <name>').
    # Only the LAST segment (CEBS Agent Kit) is created when its parent is found.
    $root = Get-KfSyncRoot
    if (-not $root) { return @{ Path = ''; State = 'not-synced' } }
    $segs = @(Get-KfSegments (Get-KfFolderName))
    $bases = New-Object System.Collections.Generic.List[string]
    $bases.Add($root)
    foreach ($lib in @('Documents', 'Shared Documents')) { $p = Join-Path $root $lib; if (Test-Path -LiteralPath $p -PathType Container) { $bases.Add($p) } }
    $par = Split-Path -Parent $root
    $cands = New-Object System.Collections.Generic.List[object]   # @(folder that should hold segs[i..], i)
    foreach ($b in $bases) { $cands.Add(@($b, 0)) }
    $leaf = Split-Path -Leaf $root
    for ($i = 0; $i -lt $segs.Count; $i++) { if (Test-KfLeafMatch $leaf $segs[$i]) { $cands.Add(@($root, ($i + 1))) } }
    if ($par -and (Test-Path -LiteralPath $par -PathType Container)) {
        foreach ($d in @(Get-ChildItem -LiteralPath $par -Directory -ErrorAction SilentlyContinue)) {
            for ($i = 0; $i -lt $segs.Count; $i++) { if (Test-KfLeafMatch $d.Name $segs[$i]) { $cands.Add(@($d.FullName, ($i + 1))) } }
        }
    }
    # 1) the full folder already exists
    foreach ($c in $cands) { $p = $c[0]; for ($j = $c[1]; $j -lt $segs.Count; $j++) { $p = Join-Path $p $segs[$j] }; if (Test-Path -LiteralPath $p -PathType Container) { return @{ Path = $p; State = 'ok' } } }
    # 2) its parent exists: create the last segment
    foreach ($c in $cands) {
        if ($c[1] -ge $segs.Count) { continue }
        $p = $c[0]; for ($j = $c[1]; $j -lt ($segs.Count - 1); $j++) { $p = Join-Path $p $segs[$j] }
        if (Test-Path -LiteralPath $p -PathType Container) { $full = Join-Path $p $segs[$segs.Count - 1]; try { New-Item -ItemType Directory -Path $full -Force | Out-Null; return @{ Path = $full; State = 'ok' } } catch { } }
    }
    return @{ Path = ''; State = 'folder-missing' }
}

function Get-KfDir([string]$kind, [switch]$Create) {
    # Destination subfolder ('KB Gaps' / 'Bug Reports') in the synced library, or '' when it cannot be resolved.
    $b = Resolve-KfBase
    if ($b.State -ne 'ok') { return '' }
    $d = Join-Path $b.Path $script:KfKinds[$kind].Sub
    if ($Create -and -not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    return $d
}

function Get-KfQueueDir([string]$kind, [switch]$Create) {
    $d = Join-Kit ('local\kit-feedback-queue\' + $script:KfKinds[$kind].Sub)
    if ($Create -and -not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    return $d
}

function Get-KfTeam {
    $cfg = Get-KitConfig
    $t = ''
    if ($cfg.Contains('team')) { $t = ([string]$cfg['team']).Trim() }
    if (-not $t -or (Test-CredPlaceholder $t) -or $t -notmatch '^[A-Za-z0-9]{1,16}$') { return 'PP' }
    return $t.ToUpperInvariant()
}

function Get-KfInitials([string]$given) {
    # -Initials, else config devInitials, else the initials of git user.name, else XX.
    $cands = @($given)
    $cfg = Get-KitConfig
    if ($cfg.Contains('devInitials')) { $cands += [string]$cfg['devInitials'] }
    foreach ($c in $cands) { $t = ([string]$c).Trim().ToUpperInvariant(); if ($t -match '^[A-Z]{2,4}$') { return $t } }
    try {
        $g = Get-Command git -ErrorAction SilentlyContinue
        if ($g) {
            $n = [string](& $g.Source -C $script:KitRoot config user.name 2>$null)
            $parts = @($n.Trim() -split '[\s._-]+' | Where-Object { $_ -match '^[A-Za-z]' })
            if ($parts.Count -ge 2) { $ini = (@($parts | ForEach-Object { $_.Substring(0, 1).ToUpperInvariant() }) -join ''); if ($ini.Length -gt 4) { $ini = $ini.Substring(0, 4) }; return $ini }
        }
    } catch { }
    return 'XX'
}

function Get-KfKitVersion {
    $p = Join-Kit 'config.example.json'
    try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json; if ($j.kitVersion) { return [string]$j.kitVersion } } catch { }
    return 'unknown'
}

function Protect-KfText([string]$text) {
    # Strip secrets: real configured values (Hide-Secrets) plus generic password / token / key shapes.
    if (-not $text) { return '' }
    $t = Hide-Secrets $text
    $t = [regex]::Replace($t, '(?i)\b(password|passwd|pwd|secret|client[_-]?secret|token|api[_-]?key|access[_-]?key|private[_-]?key|authorization)(\s*["'']?\s*[:=]\s*)("[^"]*"|''[^'']*''|[^\s;,]+)', '$1$2[REDACTED]')
    $t = [regex]::Replace($t, '(?i)\b(Basic)\s+[A-Za-z0-9+/=]{12,}', '$1 [REDACTED]')
    $t = [regex]::Replace($t, '(?i)(://[^/\s:@]+:)[^@\s/]+@', '$1[REDACTED]@')
    $t = [regex]::Replace($t, '(?s)-----BEGIN [A-Z ]*PRIVATE KEY-----.*?-----END [A-Z ]*PRIVATE KEY-----', '[REDACTED PRIVATE KEY]')
    return $t
}

function ConvertTo-KfOneLine([string]$s, [int]$max = 200) {
    $t = (Protect-KfText ([string]$s)) -replace '[\r\n\t]+', ' ' -replace '\s{2,}', ' '
    $t = $t.Trim()
    if ($t.Length -gt $max) { $t = $t.Substring(0, $max).TrimEnd() + '...' }
    return $t
}

function ConvertTo-KfAscii([string]$s) {
    # Non-ASCII -> '?' so every file the kit writes stays plain ASCII.
    if (-not $s) { return '' }
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $s.ToCharArray()) { if ([int]$ch -lt 128) { [void]$sb.Append($ch) } else { [void]$sb.Append('?') } }
    return $sb.ToString()
}

function ConvertTo-KfSlug([string]$s) {
    $t = ([string]$s).ToLowerInvariant() -replace '[^a-z0-9]+', '-'
    $t = $t.Trim('-')
    if ($t.Length -gt 40) { $t = $t.Substring(0, 40).Trim('-') }
    if (-not $t) { $t = 'entry' }
    return $t
}

function Get-KfKey([string]$s) {
    # Dedupe key: lower-case letters and digits only.
    return (([string]$s).ToLowerInvariant() -replace '[^a-z0-9]+', '')
}

function Read-KfEntry([string]$path) {
    # Front matter (key: value lines between --- markers) -> ordered hashtable; File / Name / Body added.
    $raw = [System.IO.File]::ReadAllText($path) -replace "`r`n", "`n"
    $fm = [ordered]@{}
    $body = $raw
    $m = [regex]::Match($raw, '(?s)^---\n(.*?)\n---\n?')
    if ($m.Success) {
        foreach ($l in ($m.Groups[1].Value -split "`n")) { $mm = [regex]::Match($l, '^([A-Za-z][A-Za-z0-9]*):\s?(.*)$'); if ($mm.Success) { $fm[$mm.Groups[1].Value] = $mm.Groups[2].Value.Trim() } }
        $body = $raw.Substring($m.Length)
    }
    $fm['File'] = $path; $fm['Name'] = [System.IO.Path]::GetFileName($path); $fm['Body'] = $body
    return $fm
}

function Get-KfEntries([string]$kind, [switch]$IncludeQueue) {
    # Every entry file of one kind (library first, then the local queue). Each has Location = library | queue.
    $out = New-Object System.Collections.Generic.List[object]
    $dirs = @()
    $d = Get-KfDir $kind; if ($d) { $dirs += , @($d, 'library') }
    if ($IncludeQueue) { $dirs += , @((Get-KfQueueDir $kind), 'queue') }
    foreach ($pair in $dirs) {
        if (-not (Test-Path -LiteralPath $pair[0])) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $pair[0] -Filter '*.md' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
            try { $e = Read-KfEntry $f.FullName; $e['Location'] = $pair[1]; $out.Add($e) } catch { }
        }
    }
    return @($out.ToArray())
}

function Format-KfFile([System.Collections.Specialized.OrderedDictionary]$fm, [string]$body) {
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('---')
    foreach ($k in @($fm.Keys)) { if ($k -in @('File', 'Name', 'Body', 'Location')) { continue }; $lines.Add(($k + ': ' + (ConvertTo-KfOneLine ([string]$fm[$k]) 300))) }
    $lines.Add('---')
    $text = ([string]::Join("`r`n", $lines.ToArray())) + "`r`n" + (($body -replace "`r`n", "`n") -replace "`n", "`r`n")
    return (ConvertTo-KfAscii $text)
}

function Write-KfNew([string]$kind, [string]$slugSource, [System.Collections.Specialized.OrderedDictionary]$fm, [string]$body) {
    # Writes the entry into the library (synced) or the local queue. Returns @{ Path; Name; Queued }.
    $dir = Get-KfDir $kind -Create; $queued = $false
    if (-not $dir) { $dir = Get-KfQueueDir $kind -Create; $queued = $true }
    $stem = ([DateTime]::Now.ToString('yyyy-MM-dd-HHmm') + '_' + $fm['team'] + '_' + $fm['initials'] + '_' + (ConvertTo-KfSlug $slugSource))
    $name = $stem + '.md'; $i = 2
    while ((Test-Path -LiteralPath (Join-Path $dir $name)) -or ((-not $queued) -and (Test-Path -LiteralPath (Join-Path (Get-KfQueueDir $kind) $name)))) { $name = $stem + '-' + $i + '.md'; $i++ }
    $path = Join-Path $dir $name
    [System.IO.File]::WriteAllText($path, (Format-KfFile $fm $body), (New-Object System.Text.UTF8Encoding $false))
    return @{ Path = $path; Name = $name; Queued = $queued }
}

function Invoke-KfFlush([switch]$Quiet) {
    # Move queued entries into the synced library. Returns @{ Moved; Left; Synced }.
    $res = @{ Moved = 0; Left = 0; Synced = ((Resolve-KfBase).State -eq 'ok') }
    foreach ($kind in @('gap', 'bug')) {
        $q = Get-KfQueueDir $kind
        if (-not (Test-Path -LiteralPath $q)) { continue }
        $files = @(Get-ChildItem -LiteralPath $q -Filter '*.md' -File -ErrorAction SilentlyContinue)
        if (-not $files.Count) { continue }
        if (-not $res.Synced) { $res.Left += $files.Count; continue }
        $dir = Get-KfDir $kind -Create
        foreach ($f in $files) {
            $dst = Join-Path $dir $f.Name; $i = 2
            while (Test-Path -LiteralPath $dst) { $dst = Join-Path $dir ($f.BaseName + '-' + $i + '.md'); $i++ }
            try { Move-Item -LiteralPath $f.FullName -Destination $dst; $res.Moved++; if (-not $Quiet) { Write-Output ("[Kit] Moved queued entry to the library: " + [System.IO.Path]::GetFileName($dst)) } }
            catch { $res.Left++ }
        }
    }
    return $res
}

function Find-KfEntry([string]$kind, [string]$ref) {
    # -Resolve <file>: a full path, a file name, or a unique part of a name, in the library or the queue.
    if (-not $ref) { return $null }
    if (Test-Path -LiteralPath $ref -PathType Leaf) { $e = Read-KfEntry (Resolve-Path -LiteralPath $ref).ProviderPath; $e['Location'] = 'path'; return $e }
    $all = @(Get-KfEntries $kind -IncludeQueue)
    $exact = @($all | Where-Object { $_.Name -ieq $ref -or $_.Name -ieq ($ref + '.md') })
    if ($exact.Count) { return $exact[0] }
    $part = @($all | Where-Object { $_.Name.IndexOf($ref, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
    if ($part.Count -eq 1) { return $part[0] }
    if ($part.Count -gt 1) { return @{ Ambiguous = @($part | ForEach-Object { $_.Name }) } }
    return $null
}

function Set-KfResolved($entry, [string]$note, [string]$initials) {
    $fm = [ordered]@{}
    foreach ($k in @($entry.Keys)) { if ($k -in @('File', 'Name', 'Body', 'Location')) { continue }; $fm[$k] = $entry[$k] }
    $fm['status'] = 'resolved'
    $fm['resolved'] = [DateTime]::Now.ToString('yyyy-MM-dd HH:mm')
    $fm['resolvedBy'] = $initials
    if ($note) { $fm['resolution'] = $note }
    [System.IO.File]::WriteAllText($entry.File, (Format-KfFile $fm ([string]$entry.Body)), (New-Object System.Text.UTF8Encoding $false))
}

function Write-KfNotSynced {
    # Why the library folder is not usable, with the marker the agent acts on.
    $b = Resolve-KfBase
    if ($b.State -eq 'folder-missing') {
        Write-Output 'AGENT: SETUP-KIT-FEEDBACK-FOLDER'
        Write-Output ("[Kit] The synced Enterprise Case Documents library (" + (Get-KfSyncRoot) + ") has no '" + (Get-KfFolderName) + "' folder (SharePoint: Documents/" + ((Get-KfFolderName) -replace '\\', '/') + "), so entries wait in local\kit-feedback-queue\. " +
            "Ask the dev to make sure that folder is synced (or that config kitFeedbackFolder names it); the next Kit-Health or daily run moves queued entries over.")
        return
    }
    if ($b.State -eq 'ok') { return }
    Write-Output 'AGENT: SETUP-SHAREPOINT-SYNC'
    Write-Output ('[Kit] The Enterprise Case Documents library is not synced on this PC, so the entry waits in local\kit-feedback-queue\. ' +
        'Run .\tools\Show-TeamSync.ps1 and walk the dev through syncing the top-level Documents library; the next Kit-Health or daily run moves queued entries over.')
}
