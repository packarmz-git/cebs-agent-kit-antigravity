<#
.SYNOPSIS
  Extract text from a PDF with the kit's pure .NET extractor (no installs). Writes <out>.txt or prints to stdout.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Convert-PdfToText.ps1 -Path "C:\Users\me\Downloads\05-AutoAssign.pdf" -Out kb\05-AutoAssign.txt
#>
param([Parameter(Mandatory = $true)][string]$Path, [string]$Out)
. "$PSScriptRoot\_Common.ps1"
. "$PSScriptRoot\_Pdf.ps1"
$sw = [Diagnostics.Stopwatch]::StartNew()
$r = Get-PdfText (Resolve-Path -LiteralPath $Path).ProviderPath
if ($Out) { Write-TextFile $Out $r.text } else { Write-Output $r.text }
Write-Host ("[Convert-PdfToText] {0}: {1} pages, {2:N0} chars, {3:N0} words, quality: {4}, {5:N1}s" -f [IO.Path]::GetFileName($Path), $r.pages, $r.chars, $r.words, $r.reason, $sw.Elapsed.TotalSeconds)
if (-not $r.ok) { exit 3 }
