<#
.SYNOPSIS
  Find the newest Pega Tracer export in Downloads (by modified time) and return its full path.
.DESCRIPTION
  Checks file CONTENT, not just the extension: the first bytes must contain <tracelog or <TraceEvent.
  .zip files are opened; if an entry is a tracer XML it is extracted to work\_shared\analysis\tracer-unzipped\<zip name>\ and that path is returned.
  -List shows the newest candidates instead.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Get-LatestTracer.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Get-LatestTracer.ps1 -List
#>
param(
    [string]$Dir,
    [switch]$List,
    [int]$Scan = 40,
    [int]$Depth = 1
)
. "$PSScriptRoot\_Common.ps1"
if (-not $Dir) { $Dir = Get-DownloadsDir }
if (-not (Test-Path -LiteralPath $Dir)) { throw "Folder not found: $Dir" }

function Test-TracerHead([byte[]]$buf, [int]$n) {
    if ($n -le 0) { return $false }
    $s = [System.Text.Encoding]::UTF8.GetString($buf, 0, $n)
    if ($s.IndexOf([char]0) -ge 0) { $s = [System.Text.Encoding]::Unicode.GetString($buf, 0, $n) }
    return ($s -match '<tracelog\b' -or $s -match '<TraceEvent\b')
}
function Test-TracerFile([string]$p) {
    $fs = [System.IO.File]::OpenRead($p)
    try { $buf = New-Object byte[] 8192; $n = $fs.Read($buf, 0, $buf.Length); return (Test-TracerHead $buf $n) } finally { $fs.Dispose() }
}
function Find-InZip([System.IO.FileInfo]$z) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $za = $null
    try { $za = [System.IO.Compression.ZipFile]::OpenRead($z.FullName) } catch { return $null }
    try {
        foreach ($e in ($za.Entries | Sort-Object Length -Descending)) {
            if (-not $e.Name -or $e.Length -lt 100) { continue }
            $st = $e.Open(); $buf = New-Object byte[] 8192; $n = $st.Read($buf, 0, $buf.Length); $st.Dispose()
            if (Test-TracerHead $buf $n) {
                $outDir = Ensure-Dir (Join-Path (Join-Kit 'work\_shared\analysis\tracer-unzipped') ([System.IO.Path]::GetFileNameWithoutExtension($z.Name)))
                $out = Join-Path $outDir $e.Name
                if (-not (Test-Path -LiteralPath $out) -or (Get-Item -LiteralPath $out).Length -ne $e.Length) {
                    [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $out, $true)
                }
                return $out
            }
        }
    } finally { $za.Dispose() }
    return $null
}

$cands = @(Get-ChildItem -LiteralPath $Dir -File -Recurse -Depth $Depth -ErrorAction SilentlyContinue |
    Where-Object { $_.Extension -in @('.xml', '.zip', '.txt', '') -and $_.Length -gt 100 -and $_.Name -notlike '*.crdownload' -and $_.Name -notlike 'RuleExports_*' } |
    Sort-Object LastWriteTime -Descending | Select-Object -First $Scan)
$found = New-Object System.Collections.Generic.List[object]
foreach ($c in $cands) {
    $p = $null
    if ($c.Extension -ieq '.zip') { $p = Find-InZip $c } elseif (Test-TracerFile $c.FullName) { $p = $c.FullName }
    if ($p) {
        $found.Add([pscustomobject]@{ Path = $p; Source = $c.Name; Modified = $c.LastWriteTime.ToString('yyyy-MM-dd HH:mm'); SizeMB = [Math]::Round((Get-Item -LiteralPath $p).Length / 1MB, 1) })
        if (-not $List) { break }
    }
}
if ($found.Count -eq 0) { Write-Host "No tracer export found in the newest $Scan files under $Dir. Export from Tracer (Save) and try again."; exit 1 }
if ($List) { $found | Format-Table -AutoSize | Out-String | Write-Host; exit 0 }
$f = $found[0]
Write-Host ("Latest tracer: {0}  ({1} MB, modified {2}, from {3})" -f $f.Path, $f.SizeMB, $f.Modified, $f.Source)
Write-Output $f.Path
