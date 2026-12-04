<#
  _KitFeedback.ps1 - shared helpers for kit feedback: KB gaps (Log-KbGap.ps1), kit bug reports (Report-KitBug.ps1)
  and the summary (Show-KitFeedback.ps1). Dot-source after _Common.ps1. Windows PowerShell 5.1, pure ASCII.
  1.1.47: entries live in the kit repo (private, FedEx managed GitHub), ONE markdown file per entry:
    kb/gaps/<yyyy-MM-dd-HHmm>_<TEAM>_<initials>_<slug>.md   and   kit-bugs/<same naming>.md
  Front matter: type, status (open / resolved), date, team, initials, kitVersion (+ topic / kbTarget or tool / title).
  Each write is published like Update-TeamScope (tools\_RepoPublish.ps1 Publish-RepoFile): commit that ONE file,
  fetch + fast-forward main, push; another agent pushed first -> redone on the new main; push to main rejected ->
  branch plus a PR compare URL. Offline / denied / clone not on main -> the operation waits in
  local\kit-feedback-queue\ops\ and Kit-Health or the daily update replays it (Show-KitFeedback.ps1 -Health); 403 / 404
  prints AGENT: KIT-REPO-ACCESS. Secrets are always stripped before anything is written.
  One-time migration: 1.1.46 entries queued in local\kit-feedback-queue\KB Gaps|Bug Reports, or written to the
  SharePoint 'CaseCrusadersSystems\CEBS Agent Kit' folder, are imported into the repo once when found.
#>
. "$PSScriptRoot\_RepoPublish.ps1"
. "$PSScriptRoot\_KitRepo.ps1"

$script:KfKinds = @{
    gap = @{ Dir = 'kb/gaps'; Label = 'KB gap'; Type = 'kb-gap'; Prefix = 'kb-gaps'; Legacy = 'KB Gaps' }
    bug = @{ Dir = 'kit-bugs'; Label = 'Kit bug'; Type = 'bug'; Prefix = 'kit-bugs'; Legacy = 'Bug Reports' }
}
$script:KfAllowedIssue = @('password/token/key', 'connection string')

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
        $n = Get-GitUserName
        $parts = @($n.Trim() -split '[\s._-]+' | Where-Object { $_ -match '^[A-Za-z]' })
        if ($parts.Count -ge 2) { $ini = (@($parts | ForEach-Object { $_.Substring(0, 1).ToUpperInvariant() }) -join ''); if ($ini.Length -gt 4) { $ini = $ini.Substring(0, 4) }; return $ini }
    } catch { }
    return 'XX'
}

function Get-KfKitVersion {
    $p = Join-Kit 'config.example.json'
    try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json; if ($j.kitVersion) { return [string]$j.kitVersion } } catch { }
    return 'unknown'
}

function Protect-KfText([string]$text) {
    # Always strip secrets: real configured values (Hide-Secrets) plus password / token / key shapes, basic auth,
    # user:password@ in URLs and private keys. Emails, phone numbers and 12+ digit numbers (tracking) are masked too.
    if (-not $text) { return '' }
    $t = Hide-Secrets $text
    $t = [regex]::Replace($t, '(?i)\b(password|passwd|pwd|secret|client[_-]?secret|token|api[_-]?key|access[_-]?key|private[_-]?key|authorization)(\s*["'']?\s*[:=]\s*)("[^"]*"|''[^'']*''|[^\s;,]+)', '$1$2[REDACTED]')
    $t = [regex]::Replace($t, '(?i)\b(Basic|Bearer)\s+[A-Za-z0-9+/=._~-]{12,}', '$1 [REDACTED]')
    $t = [regex]::Replace($t, '(?i)(://[^/\s:@]+:)[^@\s/]+@', '$1[REDACTED]@')
    $t = [regex]::Replace($t, '(?s)-----BEGIN [A-Z ]*PRIVATE KEY-----.*?-----END [A-Z ]*PRIVATE KEY-----', '[REDACTED PRIVATE KEY]')
    $t = [regex]::Replace($t, '(?i)\bjdbc:[^\s"'']+', '[connection string]')
    $t = [regex]::Replace($t, '(?i)\b(server|data source|initial catalog|user id|uid)=[^;\s]+', '$1=[REDACTED]')
    $t = [regex]::Replace($t, '(?i)\b[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}\b', '[email]')
    $t = [regex]::Replace($t, '(?:\+?1[\s.\-]?)?\(\d{3}\)[\s.\-]?\d{3}[\s.\-]?\d{4}\b|\b\d{3}[\s.\-]\d{3}[\s.\-]\d{4}\b', '[phone]')
    $t = [regex]::Replace($t, '\b\d{12,22}\b', '[number]')
    return $t
}

function Find-KfIssues([string]$old, [string]$new) {
    # Repo safety check for feedback files: the kit's public-repo check, keeping its secret / connection-string
    # findings that survived Protect-KfText. (Long text, file names and Pega rule titles are normal in findings.)
    $all = @(Find-SafetyIssues (Get-AddedLinesDiff $old $new))
    return @($all | Where-Object { $script:KfAllowedIssue -contains $_.Reason -and ([string]$_.Excerpt) -notmatch 'REDACTED' })
}

function ConvertTo-KfOneLine([string]$s, [int]$max = 200) {
    $t = (Protect-KfText ([string]$s)) -replace '[\r\n\t]+', ' ' -replace '\s{2,}', ' '
    $t = $t.Trim()
    if ($t.Length -gt $max) { $t = $t.Substring(0, $max).TrimEnd() + '...' }
    return $t
}

function ConvertTo-KfBlock([string]$s, [string]$dflt = '(not given)', [int]$max = 20000) {
    $t = (Protect-KfText ([string]$s)) -replace "`r`n", "`n"
    $t = $t.Trim()
    if (-not $t) { return $dflt }
    if ($t.Length -gt $max) { $t = $t.Substring(0, $max) + "`n[... cut at $max characters]" }
    return $t
}

function ConvertTo-KfAscii([string]$s) {
    if (-not $s) { return '' }
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $s.ToCharArray()) { $n = [int]$ch; if ($n -lt 128) { [void]$sb.Append($ch) } else { [void]$sb.Append('?') } }
    return $sb.ToString()
}

function ConvertTo-KfSlug([string]$s) {
    $t = (([string]$s).ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')
    if ($t.Length -gt 40) { $t = $t.Substring(0, 40).Trim('-') }
    if (-not $t) { $t = 'entry' }
    return $t
}

function Get-KfKey([string]$s) { return (([string]$s).ToLowerInvariant() -replace '[^a-z0-9]+', '') }

function ConvertFrom-KfText([string]$raw) {
    $raw = $raw -replace "`r`n", "`n"
    $fm = [ordered]@{}
    $body = $raw
    $m = [regex]::Match($raw, '(?s)^---\n(.*?)\n---\n?')
    if ($m.Success) {
        foreach ($l in ($m.Groups[1].Value -split "`n")) { $mm = [regex]::Match($l, '^([A-Za-z][A-Za-z0-9]*):\s?(.*)$'); if ($mm.Success) { $fm[$mm.Groups[1].Value] = $mm.Groups[2].Value.Trim() } }
        $body = $raw.Substring($m.Length)
    }
    $fm['Body'] = $body
    return $fm
}

function Read-KfEntry([string]$path) {
    $fm = ConvertFrom-KfText ([System.IO.File]::ReadAllText($path))
    $fm['File'] = $path; $fm['Name'] = [System.IO.Path]::GetFileName($path)
    return $fm
}

function Format-KfFile($fm, [string]$body) {
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('---')
    foreach ($k in @($fm.Keys)) { if (@('File', 'Name', 'Body', 'Location', 'Rel') -contains $k) { continue }; $lines.Add(($k + ': ' + (ConvertTo-KfOneLine ([string]$fm[$k]) 300))) }
    $lines.Add('---')
    return (ConvertTo-KfAscii (([string]::Join("`n", $lines.ToArray())) + "`n" + ($body -replace "`r`n", "`n")))
}

function Get-KfEntries([string]$kind) {
    # Every entry file of one kind in this clone (kb/gaps or kit-bugs), plus entries waiting in the local queue.
    $out = New-Object System.Collections.Generic.List[object]
    $d = Join-Kit ($script:KfKinds[$kind].Dir -replace '/', '\')
    if (Test-Path -LiteralPath $d) {
        foreach ($f in @(Get-ChildItem -LiteralPath $d -Filter '*.md' -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'README.md' } | Sort-Object Name)) {
            try { $e = Read-KfEntry $f.FullName; $e['Location'] = 'repo'; $e['Rel'] = ($script:KfKinds[$kind].Dir + '/' + $f.Name); $out.Add($e) } catch { }
        }
    }
    foreach ($op in @(Get-KfQueuedOps)) {
        if ($op.kind -ne $kind -or $op.op -ne 'new') { continue }
        $nm = [System.IO.Path]::GetFileName([string]$op.rel)
        if (@($out | Where-Object { $_.Name -eq $nm }).Count) { continue }
        $e = ConvertFrom-KfText ([string]$op.text); $e['File'] = ''; $e['Name'] = $nm; $e['Location'] = 'queue'; $e['Rel'] = [string]$op.rel; $out.Add($e)
    }
    return @($out.ToArray())
}

function New-KfName([string]$kind, [string]$team, [string]$ini, [string]$slugSource) {
    $stem = ([DateTime]::Now.ToString('yyyy-MM-dd-HHmm') + '_' + $team + '_' + $ini + '_' + (ConvertTo-KfSlug $slugSource))
    $dir = Join-Kit ($script:KfKinds[$kind].Dir -replace '/', '\')
    $taken = @(@(Get-KfEntries $kind) | ForEach-Object { $_.Name })
    $name = $stem + '.md'; $i = 2
    while ((Test-Path -LiteralPath (Join-Path $dir $name)) -or ($taken -contains $name)) { $name = $stem + '-' + $i + '.md'; $i++ }
    return ($script:KfKinds[$kind].Dir + '/' + $name)
}

# ---- queue (offline / denied / not on main) -------------------------------------------------------------------
function Get-KfQueueDir([switch]$Create) {
    $d = Join-Kit 'local\kit-feedback-queue\ops'
    if ($Create -and -not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    return $d
}

function Get-KfQueuedOps {
    $d = Get-KfQueueDir
    if (-not (Test-Path -LiteralPath $d)) { return @() }
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($f in @(Get-ChildItem -LiteralPath $d -Filter '*.json' -File -ErrorAction SilentlyContinue | Sort-Object Name)) {
        try { $o = [System.IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json; $o | Add-Member -NotePropertyName QueueFile -NotePropertyValue $f.FullName -Force; $out.Add($o) } catch { }
    }
    return @($out.ToArray())
}

function Add-KfQueuedOp([hashtable]$op) {
    $d = Get-KfQueueDir -Create
    $n = [DateTime]::Now.ToString('yyyyMMdd-HHmmss-fff') + '-' + ([guid]::NewGuid().ToString('N').Substring(0, 6)) + '.json'
    [System.IO.File]::WriteAllText((Join-Path $d $n), (ConvertTo-KfAscii ($op | ConvertTo-Json -Depth 5)), (New-Object System.Text.UTF8Encoding $false))
}

# ---- edits (run on the fresh main inside Publish-RepoFile) -----------------------------------------------------
function Get-KfOpValue($op, [string]$name) {
    # Ops are hashtables (fresh) or PSObjects (read back from the queue json); StrictMode-safe lookup.
    if ($null -eq $op) { return $null }
    if ($op -is [System.Collections.IDictionary]) { if ($op.Contains($name)) { return $op[$name] }; return $null }
    $p = $op.PSObject.Properties[$name]; if ($p) { return $p.Value }; return $null
}

function Copy-KfOp($op) {
    $h = @{}
    foreach ($k in @('kind', 'op', 'rel', 'msg', 'prefix', 'text', 'append', 'fallback', 'fields')) { $h[$k] = (Get-KfOpValue $op $k) }
    return $h
}

function Get-KfEditedText([string]$old, $op) {
    switch ([string](Get-KfOpValue $op 'op')) {
        'new' { if ($old) { return $old }; return [string](Get-KfOpValue $op 'text') }
        'append' {
            if (-not $old) { return [string](Get-KfOpValue $op 'fallback') }
            return ($old.TrimEnd("`n") + "`n`n" + ([string](Get-KfOpValue $op 'append')).TrimEnd("`n") + "`n")
        }
        'resolve' {
            if (-not $old) { return $old }
            $e = ConvertFrom-KfText $old
            $body = [string]$e['Body']
            $fm = [ordered]@{}
            foreach ($k in @($e.Keys)) { if ($k -ne 'Body') { $fm[$k] = $e[$k] } }
            $fm['status'] = 'resolved'
            $fl = Get-KfOpValue $op 'fields'
            if ($fl -is [System.Collections.IDictionary]) { foreach ($k in @($fl.Keys)) { if ([string]$fl[$k]) { $fm[[string]$k] = [string]$fl[$k] } } }
            elseif ($null -ne $fl) { foreach ($p in @($fl.PSObject.Properties)) { if ([string]$p.Value) { $fm[$p.Name] = [string]$p.Value } } }
            return (Format-KfFile $fm $body)
        }
    }
    return $old
}

function Invoke-KfPublish($op, [switch]$NoQueue) {
    # Publish one operation. Returns @{ Status; Lines }. Status: PUSHED | PR | UNCHANGED | BLOCKED | QUEUED | GIT.
    $lines = New-Object System.Collections.Generic.List[string]
    if (-not $NoQueue -and @(Get-KfQueuedOps).Count) {
        # Older operations are still queued: keep the order (an append may need a queued new file), queue this one
        # behind them and replay the whole queue now.
        Add-KfQueuedOp (Copy-KfOp $op)
        $fl = Invoke-KfFlush
        foreach ($l in @($fl.Lines)) { $lines.Add($l) }
        $mine = @(Get-KfQueuedOps | Where-Object { $_.rel -eq $op.rel -and $_.op -eq $op.op })
        if ($mine.Count) { $lines.Add("AGENT: KIT-FEEDBACK-QUEUED $($op.rel)"); $lines.Add("[Kit] $($fl.Left) operation(s) (this one included) still wait in local\kit-feedback-queue\; Kit-Health or the daily update publishes them."); return @{ Status = 'QUEUED'; Lines = @($lines.ToArray()) } }
        return @{ Status = 'PUSHED'; Lines = @($lines.ToArray()) }
    }
    $script:KfOp = $op
    $edit = { param($old) return (Get-KfEditedText $old $script:KfOp) }
    $check = { param($old, $new) return @(Find-KfIssues $old $new) }
    $pub = $null
    try { $pub = Publish-RepoFile -RelPosix ([string]$op.rel) -Edit $edit -Message ([string]$op.msg) -BranchPrefix ([string]$op.prefix) -Check $check }
    catch { $pub = @{ Status = 'GIT'; Message = $_.Exception.Message; Branch = ''; Compare = ''; Issues = @() } }
    switch ($pub.Status) {
        'PUSHED' { $lines.Add("[Kit] Pushed $($op.rel) to origin/main.") }
        'PR' { $lines.Add('AGENT: KIT-FEEDBACK-PR'); $lines.Add($pub.Message); if ($pub.Compare) { $lines.Add("Tell the dev to open a pull request: $($pub.Compare)") } else { $lines.Add("Tell the dev to open a pull request from branch $($pub.Branch) into main.") } }
        'UNCHANGED' { $lines.Add("[Kit] $($op.rel): no change needed.") }
        'BLOCKED' {
            $lines.Add('AGENT: KIT-FEEDBACK-BLOCKED')
            $lines.Add('Repo safety check failed (nothing was written):')
            foreach ($it in @($pub.Issues)) { $lines.Add('- [' + $it.Reason + '] ' + $it.Excerpt) }
            $lines.Add('Describe the value instead of pasting it (never a password, token or connection string) and run the command again.')
        }
        default {
            if ($NoQueue) { $lines.Add("[Kit] Still not published: $($pub.Message)"); $st = 'GIT' }
            else { Add-KfQueuedOp (Copy-KfOp $op); $lines.Add("AGENT: KIT-FEEDBACK-QUEUED $($op.rel)"); $lines.Add("[Kit] Not published yet ($(([string]$pub.Message).Trim())). Saved in local\kit-feedback-queue\; Kit-Health or the daily update publishes it."); $st = 'QUEUED' }
            if (Test-KitRepoAccessError ([string]$pub.Message)) { foreach ($l in (Get-KitRepoAccessLines)) { $lines.Add($l) } }
            return @{ Status = $st; Lines = @($lines.ToArray()) }
        }
    }
    return @{ Status = $pub.Status; Lines = @($lines.ToArray()) }
}

function Invoke-KfFlush([switch]$Quiet) {
    # Replay queued operations in order (stop at the first one that still cannot be published). @{ Done; Left; Lines }.
    $res = @{ Done = 0; Left = 0; Lines = New-Object System.Collections.Generic.List[string] }
    foreach ($l in @(Import-KfLegacy)) { $res.Lines.Add($l) }
    $ops = @(Get-KfQueuedOps)
    for ($i = 0; $i -lt $ops.Count; $i++) {
        $op = $ops[$i]
        if (@('new', 'append', 'resolve') -notcontains [string]$op.op) { Remove-Item -LiteralPath $op.QueueFile -Force; continue }
        $r = Invoke-KfPublish $op -NoQueue
        if (@('PUSHED', 'PR', 'UNCHANGED', 'BLOCKED') -contains $r.Status) {
            Remove-Item -LiteralPath $op.QueueFile -Force; $res.Done++
            if (-not $Quiet -or $r.Status -ne 'UNCHANGED') { foreach ($l in $r.Lines) { $res.Lines.Add($l) } }
        } else {
            $res.Left = $ops.Count - $i
            foreach ($l in $r.Lines) { if ($l -match '^AGENT: KIT-REPO-ACCESS' -or -not $Quiet) { $res.Lines.Add($l) } }
            break
        }
    }
    return $res
}

# ---- one-time import of 1.1.46 entries (local queue folders and the SharePoint folder) --------------------------
function Get-KfLegacyDirs {
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($kind in @('gap', 'bug')) { $out.Add(@($kind, (Join-Kit ('local\kit-feedback-queue\' + $script:KfKinds[$kind].Legacy)))) }
    $root = ''
    foreach ($rel in @('local\enterprise-case-documents-sync.json', 'local\team-sync.json')) {
        $p = Join-Kit $rel
        if ($root -or -not (Test-Path -LiteralPath $p)) { continue }
        try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { continue }
        foreach ($k in @('enterpriseCaseDocumentsPath', 'sharePointSyncPath')) { if (-not $root -and $j.PSObject.Properties[$k] -and $j.$k) { $root = ([string]$j.$k).Trim() } }
    }
    if ($root -and (Test-Path -LiteralPath $root -PathType Container)) {
        $bases = @((Join-Path $root 'CaseCrusadersSystems\CEBS Agent Kit'), (Join-Path $root 'Documents\CaseCrusadersSystems\CEBS Agent Kit'), (Join-Path $root 'Shared Documents\CaseCrusadersSystems\CEBS Agent Kit'), (Join-Path $root 'CEBS Agent Kit'))
        $leaf = Split-Path -Leaf $root
        if ($leaf -match '(?i)(^| - )CEBS Agent Kit$') { $bases += $root }
        foreach ($b in $bases) { foreach ($kind in @('gap', 'bug')) { $d = Join-Path $b $script:KfKinds[$kind].Legacy; if (Test-Path -LiteralPath $d -PathType Container) { $out.Add(@($kind, $d)) } } }
    }
    return @($out.ToArray())
}

function Import-KfLegacy {
    # Queue each 1.1.46 entry once as a 'new' repo file (same name). The SharePoint copies are left as they are.
    $lines = New-Object System.Collections.Generic.List[string]
    $stampP = Join-Kit 'local\kit-feedback-migrated.json'
    $seen = @{}
    if (Test-Path -LiteralPath $stampP) { try { $j = [System.IO.File]::ReadAllText($stampP) | ConvertFrom-Json; foreach ($n in @($j.imported)) { $seen[[string]$n] = $true } } catch { } }
    $added = 0
    foreach ($pair in @(Get-KfLegacyDirs)) {
        $kind = $pair[0]; $d = $pair[1]
        if (-not (Test-Path -LiteralPath $d -PathType Container)) { continue }
        $isQueue = $d.StartsWith((Join-Kit 'local'), [StringComparison]::OrdinalIgnoreCase)
        foreach ($f in @(Get-ChildItem -LiteralPath $d -Filter '*.md' -File -ErrorAction SilentlyContinue)) {
            $key = $kind + '|' + $f.Name
            if ($seen.ContainsKey($key)) { if ($isQueue) { Remove-Item -LiteralPath $f.FullName -Force }; continue }
            $rel = $script:KfKinds[$kind].Dir + '/' + $f.Name
            if (-not (Test-Path -LiteralPath (Join-Kit ($rel -replace '/', '\')))) {
                $txt = ConvertTo-KfAscii (Protect-KfText ([System.IO.File]::ReadAllText($f.FullName) -replace "`r`n", "`n"))
                Add-KfQueuedOp @{ kind = $kind; op = 'new'; rel = $rel; msg = ("Import 1.1.46 " + $script:KfKinds[$kind].Label + ": " + $f.BaseName); prefix = ($script:KfKinds[$kind].Prefix + '/' + (Get-KfTeam)); text = $txt }
                $added++
            }
            $seen[$key] = $true
            if ($isQueue) { Remove-Item -LiteralPath $f.FullName -Force }
        }
    }
    if ($added) {
        $lines.Add("[Kit] Imported $added 1.1.46 KB gap / kit bug file(s) (local queue or SharePoint) into the repo queue; publishing now.")
        $obj = [ordered]@{ imported = @($seen.Keys | Sort-Object); when = [DateTimeOffset]::Now.ToString('yyyy-MM-ddTHH:mm:sszzz') }
        $dir = Split-Path -Parent $stampP; if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        [System.IO.File]::WriteAllText($stampP, ($obj | ConvertTo-Json))
    }
    return @($lines.ToArray())
}

function Find-KfEntry([string]$kind, [string]$ref) {
    # -Resolve <file>: a path, a file name, or a unique part of a name (repo or queue).
    if (-not $ref) { return $null }
    $all = @(Get-KfEntries $kind)
    $leaf = [System.IO.Path]::GetFileName($ref)
    $exact = @($all | Where-Object { $_.Name -ieq $leaf -or $_.Name -ieq ($leaf + '.md') })
    if ($exact.Count) { return $exact[0] }
    $part = @($all | Where-Object { $_.Name.IndexOf($ref, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
    if ($part.Count -eq 1) { return $part[0] }
    if ($part.Count -gt 1) { return @{ Ambiguous = @($part | ForEach-Object { $_.Name }) } }
    return $null
}

function Write-KfLines($r) { foreach ($l in @($r.Lines)) { Write-Output $l } }
