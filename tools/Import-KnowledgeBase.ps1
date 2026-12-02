<#
.SYNOPSIS
  Import numbered CEBS knowledge-base files (00-, 01-, 02- ...) into kb\ as plain text and build kb\_INDEX.md.
.DESCRIPTION
  Finds files whose name matches ^\d\d[-_ ] under -Source (default: %USERPROFILE%\Downloads, recursive, depth 2).
  .txt/.md/.csv/.json/.xml are copied as text. For a .pdf the importer tries, in order:
    1. a sibling _text\ folder holding <same name>.txt or .md
    2. the kit's pure .NET PDF extractor (tools\_Pdf.ps1: FlateDecode, object streams, ToUnicode CMaps,
       Tj/TJ text with word-gap detection; quality-checked; writes "=== Page N ===" markers for page citations)
    3. OPTIONAL Node path (-UseNode): node + pdf-parse in tools\node. pdf-parse is open source and NEEDS FOSS
       APPROVAL before you run "npm.cmd install" (npm.ps1 is blocked by policy; always use npm.cmd / npx.cmd)
    4. Microsoft Word COM ONLY with -UseWordForPdf (off by default: Word's PDF Reflow can stall on a hidden dialog)
    5. otherwise the file is listed as NOT CONVERTED in _INDEX.md with the reason (export it to text and re-run)
  For .docx/.doc/.rtf: the _text\ sibling, then Word COM (unless -NoWord).
  Word safety (1.1.2): each Word conversion runs in a background runspace with a -WordTimeoutSec limit (default 120 s
  per document). On timeout the script kills ONLY the WINWORD process it started (PID found by comparing Get-Process
  before/after it launched Word, plus that process's PDFREFLOW child) and moves on to the next converter/document.
  Its own Word instance is always quit (or killed) in a finally block, also on Ctrl+C. Other Word windows are untouched.
  Progress: one line per document, "[n/N] <name> ... <method>, <pages> pages", so a long run never looks frozen.
  No installs, no admin. PowerShell 5.1. No database: state is kb\manifest.json.

  INCREMENTAL (1.1.1): every source document is hashed (SHA-256). Only new or changed documents are converted and
  re-indexed; unchanged ones reuse their kb\NN-*.txt and the entry in kb\manifest.json (file, sha256, pages, imported
  date, title, keywords). -Full reconverts everything. Removed documents: their kb\ text and index entries are dropped
  when the source is the full set (-Commit mirror, -Source kb\docs, or -Prune). New documents are auto-assigned to agents
  by the keyword rules in kb\kb-map.json ("rules", matched against title, file name and top keywords); the run prints what it assigned and an UNASSIGNED list to map by hand.

  The KB is a CORE, tracked part of the kit (1.1.1). Maintainer flow (kit owner, on the work PC that has the documents):
    -Commit : copies the numbered source documents from -Source into kb\docs\ (sub-folders such as _text\ kept),
              builds the text + kb\_INDEX*.md from kb\docs, then stages kb\ with "git add kb" (never commits or pushes).
              Review with "git status", then commit and push yourself.
  Agents never run this; they only read and search kb\.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Import-KnowledgeBase.ps1 -Source "$env:USERPROFILE\Documents\CEBS KB" -Commit
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Import-KnowledgeBase.ps1 -Source kb\docs
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Import-KnowledgeBase.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Import-KnowledgeBase.ps1 -Source "C:\Users\me\OneDrive\CEBS Knowledge Base" -Depth 1
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Import-KnowledgeBase.ps1 -Source kb\docs -UseWordForPdf -WordTimeoutSec 180
.PARAMETER UseWordForPdf
  Also try Microsoft Word for PDFs the .NET extractor (and -UseNode) could not read. Off by default. Each Word
  conversion is time-limited (-WordTimeoutSec) and a stuck Word instance started by this script is killed.
.PARAMETER WordTimeoutSec
  Per-document limit for a Word conversion (default 120). On timeout the document falls through to NOT CONVERTED.
.PARAMETER NoWord
  Never start Word (also not for .docx).
#>
param(
    [string]$Source,
    [int]$Depth = 2,
    [string]$Dest,
    [switch]$NoWord,
    [switch]$NoBuiltinPdf,
    [switch]$UseNode,
    [switch]$UseWordForPdf,
    [int]$WordTimeoutSec = 120,
    [switch]$Clean,
    [switch]$Commit,
    [switch]$Full,
    [switch]$Prune
)
. "$PSScriptRoot\_Common.ps1"

if (-not $Source) { if ($Commit) { throw '-Commit needs -Source <folder with the numbered KB documents>.' }; $Source = Get-DownloadsDir }
if (-not $Dest) { $Dest = Join-Kit 'kb' }
if (-not (Test-Path -LiteralPath $Source)) { throw "Source folder not found: $Source" }
Ensure-Dir $Dest | Out-Null
$destFull = (Resolve-Path $Dest).ProviderPath
$docsFull = Join-Path $destFull 'docs'
$keepNames = @('README.md', 'kb-map.json', 'urls.md')
if ($Commit) {
    $kitRootFull = (Get-KitRoot).TrimEnd('\', '/')
    if (-not (Test-Path -LiteralPath (Join-Path $kitRootFull '.git'))) { throw "-Commit needs a git clone of the kit ($kitRootFull has no .git)." }
    $git = Get-Command git -ErrorAction SilentlyContinue
    if (-not $git) { throw '-Commit needs git on PATH.' }
    $srcFull = (Resolve-Path -LiteralPath $Source).ProviderPath.TrimEnd('\', '/')
    if ($srcFull.Equals($docsFull.TrimEnd('\', '/'), [System.StringComparison]::OrdinalIgnoreCase)) { Write-Host '[Import-KnowledgeBase] -Source is kb\docs: rebuilding the index only.' }
    else {
        Ensure-Dir $docsFull | Out-Null
        $rxDoc = New-Object System.Text.RegularExpressions.Regex('^\d\d[-_ ]')
        $nCopied = 0; $nSame = 0; $seen = @{}
        foreach ($f in @(Get-ChildItem -LiteralPath $srcFull -Recurse -Depth $Depth -File -ErrorAction SilentlyContinue | Where-Object { $rxDoc.IsMatch($_.Name) })) {
            $rel = $f.FullName.Substring($srcFull.Length).TrimStart('\', '/')
            $to = Join-Path $docsFull $rel; $seen[$rel.ToLowerInvariant()] = 1
            if ((Test-Path -LiteralPath $to) -and ((Get-FileHashNorm $to) -eq (Get-FileHashNorm $f.FullName))) { $nSame++; continue }
            Ensure-Dir (Split-Path $to -Parent) | Out-Null
            Copy-Item -LiteralPath $f.FullName -Destination $to -Force; $nCopied++
        }
        if (($nCopied + $nSame) -eq 0) { Write-Host "No numbered KB files (00-..., 01-...) found under $srcFull (depth $Depth)."; exit 1 }
        # kb\docs mirrors the source: numbered documents no longer in the source are removed (git keeps the history)
        $nGone = 0
        if (Test-Path -LiteralPath $docsFull) {
            foreach ($f in @(Get-ChildItem -LiteralPath $docsFull -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $rxDoc.IsMatch($_.Name) })) {
                $rel = $f.FullName.Substring($docsFull.Length).TrimStart('\', '/')
                if (-not $seen.ContainsKey($rel.ToLowerInvariant())) { Remove-Item -LiteralPath $f.FullName -Force; $nGone++; Write-Host "  removed from kb\docs (no longer in the source): $rel" }
            }
        }
        Write-Host "[Import-KnowledgeBase] kb\docs: $nCopied new/changed copied, $nSame unchanged, $nGone removed"
    }
    $Prune = $true
    $Source = $docsFull
}
if ((Resolve-Path -LiteralPath $Source).ProviderPath.TrimEnd('\', '/').Equals($docsFull.TrimEnd('\', '/'), [System.StringComparison]::OrdinalIgnoreCase)) { $Prune = $true }
if ($Clean) { Get-ChildItem -LiteralPath $destFull -File | Where-Object { $keepNames -notcontains $_.Name } | Remove-Item -Force }

$rxNum = New-Object System.Text.RegularExpressions.Regex('^\d\d[-_ ]')
$textExt = @('.txt', '.md', '.csv', '.json', '.xml', '.yaml', '.yml', '.log')
$convExt = @('.pdf', '.docx', '.doc', '.rtf')

$files = @(Get-ChildItem -LiteralPath $Source -Recurse -Depth $Depth -File -ErrorAction SilentlyContinue |
    Where-Object { $rxNum.IsMatch($_.Name) -and -not ($_.FullName.StartsWith($destFull) -and -not $_.FullName.StartsWith($docsFull)) -and
                   (($textExt -contains $_.Extension.ToLowerInvariant()) -or ($convExt -contains $_.Extension.ToLowerInvariant())) })
if ($files.Count -eq 0) { Write-Host "No numbered KB files (00-..., 01-...) found under $Source (depth $Depth)."; exit 1 }

# Group by base name; prefer files NOT inside _text (those are used as PDF fallbacks).
$groups = [ordered]@{}
foreach ($f in ($files | Sort-Object Name)) {
    $base = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
    if (-not $groups.Contains($base)) { $groups[$base] = New-Object System.Collections.Generic.List[object] }
    $groups[$base].Add($f)
}

# ---------- Word COM (docx always; PDF only with -UseWordForPdf), time-limited, own instance only ----------
$script:wordPids = New-Object System.Collections.Generic.List[int]
$script:wordProc = 'WINWORD'
$script:wordUnavailable = $false
$script:wordStart = Get-Date
$script:lineOpen = $false
$wordSim = [string]$env:CEBS_KB_WORD_SIM   # self-test only: 'ok' | 'hang' simulate Word with a child process (no Office needed)
if ($wordSim) { $script:wordProc = [System.IO.Path]::GetFileNameWithoutExtension([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) }
function Close-ProgressLine { if ($script:lineOpen) { Write-Host ''; $script:lineOpen = $false } }
function Write-KbWarning([string]$m) { Close-ProgressLine; Write-Warning $m }
$wordJob = {
    param([string]$inPath, $shared, [string]$sim, [string]$procName)
    $r = @{ ok = $false; text = $null; err = '' }
    $w = $null; $doc = $null
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('cebs_kb_' + [guid]::NewGuid().ToString('N') + '.txt')
    try {
        $before = @(Get-Process -Name $procName -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })
        if ($sim) {
            $exe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
            [void](Start-Process -FilePath $exe -ArgumentList @('-NoProfile', '-Command', 'Start-Sleep -Seconds 600') -PassThru)
            Start-Sleep -Milliseconds 300
        } else {
            $w = New-Object -ComObject Word.Application
            $w.Visible = $false; $w.DisplayAlerts = 0
        }
        foreach ($id in @(Get-Process -Name $procName -ErrorAction SilentlyContinue | ForEach-Object { $_.Id })) { if ($before -notcontains $id) { [void]$shared.pids.Add([int]$id) } }
        if ($sim -eq 'hang') { Start-Sleep -Seconds 600 }
        elseif ($sim) { $r.text = "SIMULATED WORD TEXT for the kit self-test only.`n" * 20; $r.ok = $true }
        else {
            # Open(FileName, ConfirmConversions=$false, ReadOnly=$true); 7 = wdFormatUnicodeText
            $doc = $w.Documents.Open($inPath, $false, $true)
            $doc.SaveAs2($tmp, 7)
            $doc.Close(0); $doc = $null
            $r.text = [System.IO.File]::ReadAllText($tmp, [System.Text.Encoding]::Unicode); $r.ok = $true
        }
    } catch { $r.err = $_.Exception.Message }
    finally {
        if ($doc) { try { $doc.Close(0) } catch {} }
        if ($w) { try { $w.Quit(0) } catch {}; try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($w) } catch {} }
        if ($sim) { foreach ($id in @($shared.pids)) { try { Stop-Process -Id $id -Force -ErrorAction Stop } catch {} } }
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
    $r
}
function Stop-OwnWord([int[]]$ids, [int]$graceMs = 0) {
    # Kills ONLY the given PIDs (the Word instances this script started), after checking name + start time against PID reuse.
    foreach ($id in @($ids)) {
        $p = Get-Process -Id $id -ErrorAction SilentlyContinue
        if (-not $p -or $p.ProcessName -ne $script:wordProc) { continue }
        try { if ($p.StartTime -lt $script:wordStart.AddSeconds(-2)) { continue } } catch {}
        if ($graceMs -gt 0) { try { if ($p.WaitForExit($graceMs)) { continue } } catch {} }
        try {
            if (Get-Command Get-CimInstance -ErrorAction SilentlyContinue) {
                foreach ($c in @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$id" -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '^PDFREFLOW' })) { Stop-Process -Id $c.ProcessId -Force -ErrorAction SilentlyContinue }
            }
        } catch {}
        try { Stop-Process -Id $id -Force -ErrorAction Stop; Close-ProgressLine; Write-Host "  stopped Word process $id (started by this script)" } catch {}
    }
}
function Convert-WithWord([string]$inPath, [string]$outPath) {
    if ($NoWord -or $script:wordUnavailable) { return $false }
    $name = [System.IO.Path]::GetFileName($inPath)
    $shared = [hashtable]::Synchronized(@{ pids = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList)) })
    $rs = [runspacefactory]::CreateRunspace()
    try { $rs.ApartmentState = [System.Threading.ApartmentState]::STA } catch {}
    $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($wordJob).AddArgument($inPath).AddArgument($shared).AddArgument($wordSim).AddArgument($script:wordProc)
    $h = $ps.BeginInvoke()
    $done = $h.AsyncWaitHandle.WaitOne([Math]::Max(1, $WordTimeoutSec) * 1000)
    foreach ($id in @($shared.pids)) { if (-not $script:wordPids.Contains([int]$id)) { $script:wordPids.Add([int]$id) } }
    if (-not $done) {
        Write-KbWarning "Word did not finish $name in $WordTimeoutSec s (a hidden Word dialog?) - stopping the Word instance this script started and moving on."
        Stop-OwnWord @($shared.pids)
        [void]$ps.BeginStop($null, $null)
        if ($h.AsyncWaitHandle.WaitOne(10000)) { try { $ps.Dispose(); $rs.Dispose() } catch {} }
        return $false
    }
    $res = $null
    try { $res = @($ps.EndInvoke($h) | Where-Object { $_ -is [hashtable] }) | Select-Object -Last 1 } catch { $res = @{ ok = $false; err = $_.Exception.Message } }
    try { $ps.Dispose(); $rs.Dispose() } catch {}
    if (-not $res) { $res = @{ ok = $false; err = 'no result' } }
    if (-not $res.ok) {
        if ([string]$res.err -match '(?i)80040154|class not registered|COM class|ComObject|not supported') { $script:wordUnavailable = $true; return $false }
        Write-KbWarning "Word could not convert ${name}: $($res.err)"
        return $false
    }
    Write-TextFile $outPath ([string]$res.text)
    return $true
}

# kb\ files are committed byte for byte (.gitattributes: kb/** -text): always LF, so git never warns about CRLF
$script:eolFixed = 0
function Test-HasCr([string]$path) { if (-not (Test-Path -LiteralPath $path)) { return $false }; return ([Array]::IndexOf([System.IO.File]::ReadAllBytes($path), [byte]13) -ge 0) }
function Write-KbFile([string]$path, [string]$text) { Write-TextFile $path ($text.Replace("`r`n", "`n").Replace("`r", "`n")) }
. "$PSScriptRoot\_Pdf.ps1"

function Convert-PdfDotNet([string]$inPath) {
    # Pure .NET extractor (tools\_Pdf.ps1). Returns @{ text; ok; reason; pages }
    try { return (Get-PdfText $inPath) } catch { return @{ text = ''; ok = $false; reason = "extractor error: $($_.Exception.Message)"; pages = 0 } }
}
function Convert-PdfNode([string]$inPath, [string]$outPath) {
    # OPTIONAL: node + pdf-parse in tools\node (needs FOSS approval before npm.cmd install). Returns $true on success.
    $script = Join-Path $PSScriptRoot 'node\pdf-to-text.mjs'
    $mod = Join-Path $PSScriptRoot 'node\node_modules\pdf-parse'
    if (-not (Test-Path -LiteralPath $mod)) { Write-KbWarning 'Node path skipped: tools\node\node_modules\pdf-parse not installed (FOSS approval, then: cd tools\node; npm.cmd install pdf-parse@1.1.1)'; return $false }
    $nodeExe = Get-Command node.exe -ErrorAction SilentlyContinue
    if (-not $nodeExe) { $nodeExe = Get-Command node -ErrorAction SilentlyContinue }
    if (-not $nodeExe) { Write-KbWarning 'Node path skipped: node not found on PATH'; return $false }
    & $nodeExe.Source $script $inPath $outPath | Out-Null
    return ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $outPath))
}

$stop = @{}; foreach ($w in ('the and for with that this from are was were will have has not but can all any its into when then than been also each which their there they them more most other such only over under after before about where what your you our use used using must should would could may per via see page file data rule rules case cases step steps value values true false null none new set get one two three'.Split(' '))) { $stop[$w] = 1 }
function Get-Keywords([string]$text, [int]$n = 10) {
    $cnt = @{}
    foreach ($m in [System.Text.RegularExpressions.Regex]::Matches($text, '[A-Za-z][A-Za-z0-9_\-\.]{3,40}')) {
        $w = $m.Value.Trim('.', '-')
        $k = $w.ToLowerInvariant()
        if ($stop.ContainsKey($k) -or $k.Length -lt 4) { continue }
        if ($cnt.ContainsKey($w)) { $cnt[$w]++ } else { $cnt[$w] = 1 }
    }
    # boost Pega-ish identifiers (CamelCase, Rule-, py/px/pz, D_ pages)
    $scored = foreach ($e in $cnt.GetEnumerator()) {
        $b = 1.0
        if ($e.Key -cmatch '^[a-z]+[A-Z]' -or $e.Key -cmatch '[a-z][A-Z]' -or $e.Key -match '^(Rule-|D_|py|px|pz)' -or $e.Key -match '-') { $b = 2.0 }
        [pscustomobject]@{ k = $e.Key; s = $e.Value * $b }
    }
    return (@($scored | Sort-Object -Property @{Expression = 's'; Descending = $true}, @{Expression = 'k'; Ascending = $true} | Select-Object -First $n | ForEach-Object { $_.k }) -join ', ')
}
function Get-Title([string]$text, [string]$fallback) {
    foreach ($l in ($text -split "`r?`n" | Select-Object -First 60)) {
        if ($l -match '^\s*#+\s*(.+)$') { return $Matches[1].Trim() }
    }
    foreach ($l in ($text -split "`r?`n" | Select-Object -First 60)) { if ($l.Trim() -and $l -notmatch '^=== Page \d+ ===$') { $t = $l.Trim(); if ($t.Length -gt 100) { $t = $t.Substring(0, 100) + '...' }; return $t } }
    return $fallback
}

# ---------- incremental state: kb\manifest.json ----------
$manPath = Join-Path $destFull 'manifest.json'
$man = @{}; $manUpdated = ''
if ((Test-Path -LiteralPath $manPath) -and -not $Full -and -not $Clean) {
    try {
        $mj = [System.IO.File]::ReadAllText($manPath) | ConvertFrom-Json
        $manUpdated = [string]$mj.updated
        foreach ($d in @($mj.docs)) { if ($d -and $d.base) { $man[[string]$d.base] = $d } }
    } catch { Write-Warning "kb\manifest.json unreadable ($($_.Exception.Message)) - full rebuild."; $man = @{} }
}
$srcRoot = (Resolve-Path -LiteralPath $Source).ProviderPath.TrimEnd('\', '/')
function Get-RelSource([string]$full) { if ($full.StartsWith($srcRoot, [System.StringComparison]::OrdinalIgnoreCase)) { return $full.Substring($srcRoot.Length).TrimStart('\', '/').Replace('\', '/') }; return [System.IO.Path]::GetFileName($full) }
function Get-DocHash([string]$p) { if ($textExt -contains [System.IO.Path]::GetExtension($p).ToLowerInvariant()) { return (Get-FileHashNorm $p) }; return (Get-Sha256 $p) }
function Get-PageCount([string]$text, [int]$fromExtractor) { if ($fromExtractor -gt 0) { return $fromExtractor }; return ([regex]::Matches($text, '(?m)^=== Page \d+ ===\s*$')).Count }

$rows = New-Object System.Collections.Generic.List[object]
$notConv = New-Object System.Collections.Generic.List[string]
$reasons = @{}
$added = @(); $changed = @(); $same = @()
$nDoc = 0; $nAll = $groups.Count
try {
foreach ($base in $groups.Keys) {
    $nDoc++
    $cands = $groups[$base]
    $direct = @($cands | Where-Object { ($textExt -contains $_.Extension.ToLowerInvariant()) -and $_.Directory.Name -ne '_text' } | Select-Object -First 1)
    $inText = @($cands | Where-Object { ($textExt -contains $_.Extension.ToLowerInvariant()) -and $_.Directory.Name -eq '_text' } | Select-Object -First 1)
    $conv = @($cands | Where-Object { $convExt -contains $_.Extension.ToLowerInvariant() } | Select-Object -First 1)
    $srcFile = $null; $sib = $null
    if ($direct.Count) { $srcFile = $direct[0] }
    elseif ($conv.Count) {
        $srcFile = $conv[0]
        foreach ($ext in @('.txt', '.md')) { $p = Join-Path (Join-Path $srcFile.DirectoryName '_text') ($base + $ext); if (Test-Path -LiteralPath $p) { $sib = $p; break } }
        if (-not $sib -and $inText.Count) { $sib = $inText[0].FullName }
    } elseif ($inText.Count) { $srcFile = $inText[0] }
    # hash = the document (+ its _text sibling, which changes the text too)
    $hash = Get-DocHash $srcFile.FullName
    if ($sib) { $hash = $hash + '+' + (Get-DocHash $sib).Substring(0, 16) }
    $old = $null; if ($man.ContainsKey($base)) { $old = $man[$base] }
    if ($old -and [string]$old.sha256 -eq $hash -and $old.out -and (Test-Path -LiteralPath (Join-Path $destFull ([string]$old.out)))) {
        $same += $base
        $rows.Add([pscustomobject]@{ doc = $base.Substring(0, 2); base = $base; file = [string]$old.out; src = $srcFile.Name; rel = (Get-RelSource $srcFile.FullName); method = [string]$old.method; sha256 = $hash
                                     title = [string]$old.title; size = [int]$old.chars; lines = [int]$old.lines; kw = [string]$old.keywords; pages = [int]$old.pages; imported = [string]$old.imported })
        $eolNote = ''; $op = Join-Path $destFull ([string]$old.out)
        if (Test-HasCr $op) { Write-KbFile $op ([System.IO.File]::ReadAllText($op)); $script:eolFixed++; $eolNote = ' (line endings set to LF)' }
        Write-Host ('[{0}/{1}] {2} ... unchanged ({3}), {4} pages{5}' -f $nDoc, $nAll, $base, [string]$old.method, [int]$old.pages, $eolNote)
        continue
    }
    $method = ''; $text = $null; $xpages = 0
    Write-Host ('[{0}/{1}] {2} ...' -f $nDoc, $nAll, $base) -NoNewline; $script:lineOpen = $true
    if ($direct.Count) { $method = 'copied'; $text = [System.IO.File]::ReadAllText($srcFile.FullName) }
    elseif ($conv.Count) {
        if ($sib) { $text = [System.IO.File]::ReadAllText($sib); $method = '_text sibling' }
        else {
            $tmpOut = Join-Path $destFull ($base + '.txt')
            $why = New-Object System.Collections.Generic.List[string]
            $isPdf = ($srcFile.Extension -ieq '.pdf')
            # PDFs: built-in .NET extractor first, then optional Node; Word only with -UseWordForPdf (Word's PDF Reflow can hang on a hidden dialog)
            if ($isPdf -and -not $NoBuiltinPdf) {
                $pr = Convert-PdfDotNet $srcFile.FullName
                if ($pr.ok) { $text = $pr.text; $method = '.NET PDF extractor'; if ($pr.pages) { $xpages = [int]$pr.pages } } else { $why.Add(".NET extractor: $($pr.reason)") }
            }
            if ($null -eq $text -and $isPdf -and $UseNode) {
                if (Convert-PdfNode $srcFile.FullName $tmpOut) { $text = [System.IO.File]::ReadAllText($tmpOut); $method = 'Node pdf-parse (optional)' } else { $why.Add('Node path failed or not installed') }
            }
            if ($null -eq $text -and ((-not $isPdf) -or $UseWordForPdf)) {
                if (-not $NoWord -and -not $script:wordUnavailable) { if ($script:lineOpen) { Write-Host " Word (max $WordTimeoutSec s) ..." -NoNewline } }
                if (Convert-WithWord $srcFile.FullName $tmpOut) { $text = [System.IO.File]::ReadAllText($tmpOut); $method = 'Word COM' }
                else { if ($NoWord) { $why.Add('Word skipped (-NoWord)') } elseif ($script:wordUnavailable) { $why.Add('Word COM not available') } else { $why.Add("Word COM failed or timed out ($WordTimeoutSec s)") } }
            } elseif ($null -eq $text -and $isPdf) { $why.Add('Word not used for PDFs (add -UseWordForPdf to try it)') }
            if ($null -eq $text) { $reasons[$base] = ($why -join '; ') }
        }
    } else { $method = 'copied (_text)'; $text = [System.IO.File]::ReadAllText($srcFile.FullName) }

    if ($null -eq $text) {
        $rs = 'no converter succeeded'; if ($reasons.ContainsKey($base)) { $rs = $reasons[$base] }
        $notConv.Add(('{0} ({1:N0} bytes) - {2}. Save it as .txt in a _text\ folder next to the PDF (or try -UseNode) and re-run.' -f $srcFile.Name, $srcFile.Length, $rs))
        if ($script:lineOpen) { Write-Host ' NOT CONVERTED'; $script:lineOpen = $false } else { Write-Host ('[{0}/{1}] {2} ... NOT CONVERTED' -f $nDoc, $nAll, $base) }
        continue
    }
    $ext = '.txt'; if ($method -like 'copied*' -and $srcFile.Extension -ieq '.md') { $ext = '.md' }
    if ($method -eq '_text sibling' -and $text -match '(?m)^#\s') { $ext = '.md' }
    $outName = $base + $ext
    foreach ($ox in @('.txt', '.md')) { $op = Join-Path $destFull ($base + $ox); if ($ox -ne $ext -and (Test-Path -LiteralPath $op)) { Remove-Item -LiteralPath $op -Force } }
    Write-KbFile (Join-Path $destFull $outName) $text
    if ($old) { $changed += $base } else { $added += $base }
    $rows.Add([pscustomobject]@{ doc = $base.Substring(0, 2); base = $base; file = $outName; src = $srcFile.Name; rel = (Get-RelSource $srcFile.FullName); method = $method; sha256 = $hash
                                 title = (Get-Title $text $base); size = $text.Length; lines = ($text -split "`n").Count; kw = (Get-Keywords $text); pages = (Get-PageCount $text $xpages); imported = (Get-Date).ToString('yyyy-MM-dd') })
    $pg = $rows[$rows.Count - 1].pages
    if ($script:lineOpen) { Write-Host (' {0}, {1} pages' -f $method, $pg); $script:lineOpen = $false } else { Write-Host ('[{0}/{1}] {2} ... {3}, {4} pages' -f $nDoc, $nAll, $base, $method, $pg) }
}
} finally {
    # always quit/kill this script's own Word instances (normal end, error or Ctrl+C); never any other Word window
    Close-ProgressLine
    if ($script:wordPids.Count) { Stop-OwnWord $script:wordPids.ToArray() 5000 }
}

# removed documents: drop their kb\ text + index/manifest entries (only when the source is the full set)
$removed = @()
$present = @{}; foreach ($b in $groups.Keys) { $present[$b] = 1 }
foreach ($b in @($man.Keys)) {
    if ($present.ContainsKey($b)) { continue }
    if (-not $Prune) { $o = $man[$b]; $rows.Add([pscustomobject]@{ doc = $b.Substring(0, 2); base = $b; file = [string]$o.out; src = [System.IO.Path]::GetFileName([string]$o.file); rel = [string]$o.file; method = [string]$o.method; sha256 = [string]$o.sha256; title = [string]$o.title; size = [int]$o.chars; lines = [int]$o.lines; kw = [string]$o.keywords; pages = [int]$o.pages; imported = [string]$o.imported }); continue }
    foreach ($ox in @('.txt', '.md')) { $op = Join-Path $destFull ($b + $ox); if (Test-Path -LiteralPath $op) { Remove-Item -LiteralPath $op -Force } }
    $removed += $b
}
$rows = @($rows | Sort-Object base)
$dirty = ($added.Count + $changed.Count + $removed.Count) -gt 0 -or -not (Test-Path -LiteralPath $manPath) -or -not (Test-Path -LiteralPath (Join-Path $destFull '_INDEX.md'))
# a manifest written with CRLF by an older version: rewrite it with LF (same content, same stamp)
$manCr = Test-HasCr $manPath; if ($manCr) { $script:eolFixed++ }
$stamp = $manUpdated; if ($dirty -or -not $stamp) { $stamp = Get-NowStamp }

# ---------- auto-assign new docs to agents (kb-map.json "rules": keywords -> agents) ----------
$mapFile = Join-Path $destFull 'kb-map.json'
if (-not (Test-Path -LiteralPath $mapFile)) { $mapFile = Join-Kit 'kb\kb-map.json' }
$assigned = @(); $unassigned = @(); $mapChanged = $false
if (Test-Path -LiteralPath $mapFile) {
    $km = [System.IO.File]::ReadAllText($mapFile) | ConvertFrom-Json
    $mapped = @{}; foreach ($x in @($km.shared)) { $mapped[[string]$x] = 1 }
    $agentLists = [ordered]@{}
    $order = @(); if ($km.agents) { $order = @($km.agents.PSObject.Properties | ForEach-Object { $_.Name } | Where-Object { $script:CebsAgents.Contains($_) }) }
    foreach ($ak in @($script:CebsAgents.Keys)) { if ($order -notcontains $ak) { $order += $ak } }
    foreach ($ak in $order) { $agentLists[$ak] = @(); if ($km.agents -and $km.agents.PSObject.Properties[$ak]) { $agentLists[$ak] = @($km.agents.$ak | ForEach-Object { [string]$_ }) }; foreach ($x in $agentLists[$ak]) { $mapped[$x] = 1 } }
    $rules = @(); if ($km.PSObject.Properties['rules']) { $rules = @($km.rules) }
    foreach ($rw in $rows) {
        if ($mapped.ContainsKey([string]$rw.doc)) { continue }
        $hay = (([string]$rw.title) + ' ' + ([string]$rw.kw) + ' ' + ([string]$rw.base)).ToLowerInvariant()
        # title + file name + top keywords only (body text would match every rule)
        $to = @()
        foreach ($ru in $rules) {
            $hit = @(@($ru.keywords) | Where-Object { $_ -and $hay.Contains(([string]$_).ToLowerInvariant()) })
            if ($hit.Count) { foreach ($a in @($ru.agents)) { if ($agentLists.Contains([string]$a) -and $to -notcontains [string]$a) { $to += [string]$a } } }
        }
        if ($to.Count) {
            foreach ($a in $to) { $agentLists[$a] = @(@($agentLists[$a]) + [string]$rw.doc | Sort-Object -Unique) }
            $mapped[[string]$rw.doc] = 1; $mapChanged = $true
            $assigned += ("[KB-{0}] {1} -> {2}" -f $rw.doc, $rw.base, ($to -join ', '))
        } else { $unassigned += ("[KB-{0}] {1}" -f $rw.doc, $rw.base) }
    }
    if ($mapChanged) {
        # rewrite kb-map.json in its compact one-line-per-agent layout (readme, shared, agents, rules)
        $q = { param($v) '"' + (([string]$v).Replace('\', '\\').Replace('"', '\"')) + '"' }
        $L = New-Object System.Collections.Generic.List[string]
        $L.Add('{')
        $L.Add('  "_readme": ' + (& $q ([string]$km._readme)) + ',')
        $L.Add('  "shared": [' + ((@($km.shared) | ForEach-Object { & $q $_ }) -join ', ') + '],')
        $L.Add('  "agents": {')
        $ks = @($agentLists.Keys)
        for ($i = 0; $i -lt $ks.Count; $i++) { $L.Add(('    {0,-15} [{1}]{2}' -f ((& $q $ks[$i]) + ':'), ((@($agentLists[$ks[$i]]) | ForEach-Object { & $q $_ }) -join ', '), $(if ($i -lt $ks.Count - 1) { ',' } else { '' }))) }
        if ($rules.Count) {
            $L.Add('  },')
            $L.Add('  "rules": [')
            for ($i = 0; $i -lt $rules.Count; $i++) { $ru = $rules[$i]; $L.Add(('    {{ "agents": [{0}], "keywords": [{1}] }}{2}' -f ((@($ru.agents) | ForEach-Object { & $q $_ }) -join ', '), ((@($ru.keywords) | ForEach-Object { & $q $_ }) -join ', '), $(if ($i -lt $rules.Count - 1) { ',' } else { '' }))) }
            $L.Add('  ]')
        } else { $L.Add('  }') }
        $L.Add('}')
        Write-KbFile $mapFile (($L -join "`n") + "`n")
    }
}

# ---------- manifest + indexes ----------
$srcLabel = $Source; if ($srcRoot.StartsWith((Get-KitRoot).TrimEnd('\', '/'), [System.StringComparison]::OrdinalIgnoreCase)) { $srcLabel = $srcRoot.Substring((Get-KitRoot).TrimEnd('\', '/').Length).TrimStart('\', '/') } else { $srcLabel = '<source folder> ' + (Split-Path $srcRoot -Leaf) }
if (Test-HasCr $mapFile) { Write-KbFile $mapFile ([System.IO.File]::ReadAllText($mapFile)); $script:eolFixed++ }
if ($dirty -or $mapChanged -or $manCr) {
    $md = @($rows | ForEach-Object { [pscustomobject][ordered]@{ doc = $_.doc; base = $_.base; file = $_.rel; sha256 = $_.sha256; pages = $_.pages; imported = $_.imported; out = $_.file; method = $_.method; title = $_.title; chars = $_.size; lines = $_.lines; keywords = $_.kw } })
    $mo = [ordered]@{ _about = 'KB import state (tools\Import-KnowledgeBase.ps1). One entry per document: source file, sha256, pages, imported date. Unchanged documents are not reconverted.'; updated = $stamp; source = $srcLabel; docs = $md }
    Write-KbFile $manPath (([pscustomobject]$mo) | ConvertTo-Json -Depth 4)
}
$idx = New-Object System.Text.StringBuilder
[void]$idx.AppendLine('# CEBS Knowledge Base index')
[void]$idx.AppendLine('')
[void]$idx.AppendLine("Updated $stamp by tools/Import-KnowledgeBase.ps1 from: $srcLabel (state: kb/manifest.json)")
[void]$idx.AppendLine('Cite documents as [KB-NN p.N] (two-digit number + page). Search with: tools/Search-KB.ps1 -Query "<text>"')
[void]$idx.AppendLine('')
[void]$idx.AppendLine('| Doc | File | Title | Pages | Chars | Lines | Source / method | Imported | Keywords |')
[void]$idx.AppendLine('|---|---|---|---|---|---|---|---|---|')
foreach ($r in $rows) {
    $cells = @($r.doc, $r.file, $r.title, $r.pages, ('{0:N0}' -f $r.size), $r.lines, ($r.src + ' / ' + $r.method), $r.imported, $r.kw) | ForEach-Object { ([string]$_).Replace('|', '/') }
    [void]$idx.AppendLine('| ' + ($cells -join ' | ') + ' |')
}
[void]$idx.AppendLine('')
[void]$idx.AppendLine("## Not converted: $($notConv.Count)")
if ($notConv.Count -eq 0) { [void]$idx.AppendLine('None.') } else { foreach ($n in $notConv) { [void]$idx.AppendLine('- ' + $n) } }
if ($unassigned.Count) { [void]$idx.AppendLine(''); [void]$idx.AppendLine("## Not mapped to any agent: $($unassigned.Count)"); foreach ($u in $unassigned) { [void]$idx.AppendLine('- ' + $u + ' (add it to kb/kb-map.json "agents", or a keyword to "rules")') } }
Write-KbFile (Join-Path $destFull '_INDEX.md') $idx.ToString()

# Per-agent indexes (kb\_INDEX-<key>.md) from kb\kb-map.json
if (Test-Path -LiteralPath $mapFile) {
    foreach ($ak in @($script:CebsAgents.Keys)) {
        $mine = Get-KbDocsForAgent $ak (Split-Path $mapFile -Parent)
        $ai = New-Object System.Text.StringBuilder
        [void]$ai.AppendLine("# KB index for $($script:CebsAgents[$ak]) (primary docs)")
        [void]$ai.AppendLine('')
        [void]$ai.AppendLine("Updated $stamp from kb/kb-map.json. Search these first: tools/Search-KB.ps1 -Agent $ak -Query ""<text>"". Widen to the full KB (no -Agent) only if not found.")
        [void]$ai.AppendLine('')
        [void]$ai.AppendLine('| Doc | File | Title | Pages | Chars | Keywords |')
        [void]$ai.AppendLine('|---|---|---|---|---|---|')
        $have = @()
        foreach ($r in $rows) { if ($mine -contains [string]$r.doc) { $have += [string]$r.doc; $cells = @($r.doc, $r.file, $r.title, $r.pages, ('{0:N0}' -f $r.size), $r.kw) | ForEach-Object { ([string]$_).Replace('|', '/') }; [void]$ai.AppendLine('| ' + ($cells -join ' | ') + ' |') } }
        $miss = @($mine | Where-Object { $have -notcontains $_ })
        if ($miss.Count) { [void]$ai.AppendLine(''); [void]$ai.AppendLine("Mapped but not imported here: $($miss -join ', ') (e.g. 33 = active scope, on the user's PC).") }
        Write-KbFile (Join-Path $destFull ("_INDEX-{0}.md" -f $ak)) $ai.ToString()
    }
    Write-Host "[Import-KnowledgeBase] Per-agent indexes written: kb\_INDEX-<key>.md ($($script:CebsAgents.Count))"
}

Write-Host ("[Import-KnowledgeBase] {0} docs: {1} new, {2} changed, {3} unchanged (not reconverted), {4} removed, {5} not converted" -f $rows.Count, $added.Count, $changed.Count, $same.Count, $removed.Count, $notConv.Count)
if ($script:eolFixed) { Write-Host "  LF: $($script:eolFixed) kb file(s) rewritten with LF line endings (content unchanged; kb/** is committed byte for byte)" }
foreach ($b in $added) { Write-Host "  NEW: $b" }
foreach ($b in $changed) { Write-Host "  CHANGED: $b" }
foreach ($b in $removed) { Write-Host "  REMOVED: $b (text + index entries dropped)" }
foreach ($a in $assigned) { Write-Host "  ASSIGNED: $a (kb-map.json rules)" }
if ($unassigned.Count) { Write-Host "  UNASSIGNED ($($unassigned.Count)) - map them in kb\kb-map.json (agents) or add a keyword rule:"; foreach ($u in $unassigned) { Write-Host "    $u" } } else { Write-Host '  UNASSIGNED: none' }
foreach ($n in $notConv) { Write-Host "  NOT CONVERTED: $n" }

if ($Commit) {
    Push-Location -LiteralPath $kitRootFull
    try {
        & git add -A -- kb
        if ($LASTEXITCODE -ne 0) { throw 'git add kb failed.' }
        Write-Host '[Import-KnowledgeBase] Staged (git add kb). Nothing was committed or pushed:'
        & git status --short -- kb | ForEach-Object { Write-Host "  $_" }
        Write-Host 'Review, then: git commit -m "KB: add/refresh CEBS docs"  (push when ready)'
    } finally { Pop-Location }
}
