<#
.SYNOPSIS
  Shareable how-tos and browser flows agents learned (1.1.12). Agents save them to local\learn-outbox\ (git-ignored):
  <name>.md (a how-to) or <name>.js (a browser flow). This tool lists them scrubbed (tokens, case / patient / item IDs,
  emails, phones, names - the New-KitIssue sanitizer plus ID patterns), and -Approve <name> (the user)
  moves the scrubbed copy into the tracked kit: .md -> kb\howto\, .js -> tools\browser-flows\, for the maintainer to push.
  gotchas.md (1.1.14, written by tools\Memory.ps1 Gotcha) merges into kb\howto\gotchas.md line by line (auto-loaded team gotchas).
  Agents never push.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Share-Learnings.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Share-Learnings.ps1 -Show devstudio-search.js
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Share-Learnings.ps1 -Approve devstudio-search.js
#>
param([string]$Show, [string]$Approve, [switch]$Scrub, [string]$Text)
. "$PSScriptRoot\_Common.ps1"
$ob = Join-Kit 'local\learn-outbox'
function Protect-Learning([string]$s) {
    $s = (& powershell -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\New-KitIssue.ps1" -SanitizeOnly -Text $s | Out-String).TrimEnd()
    $s = [regex]::Replace($s, '\b([CBDSE]|TC|PAT|MRN)-\d{4,}\b', '<$1-ID>')
    $s = [regex]::Replace($s, '(?i)\b(patient|mrn|case)(\s*(id|no\.?|#))?\s*[:=#]\s*\w+', '$1 <ID>')
    return $s
}
if ($Scrub) { Write-Output (Protect-Learning $Text); exit 0 }
if (-not (Test-Path -LiteralPath $ob)) { New-Item -ItemType Directory -Path $ob -Force | Out-Null }
function Get-One([string]$n) { $p = Join-Path $ob ([IO.Path]::GetFileName($n)); if (-not (Test-Path -LiteralPath $p)) { Write-Output "Not in local\learn-outbox: $n"; exit 1 }; return $p }
if ($Show) { Write-Output (Protect-Learning ([IO.File]::ReadAllText((Get-One $Show)))); exit 0 }
if ($Approve) {
    $p = Get-One $Approve; $ext = [IO.Path]::GetExtension($p).ToLower()
    $dest = switch ($ext) { '.md' { Join-Kit 'kb\howto' } '.js' { Join-Kit 'tools\browser-flows' } default { '' } }
    if (-not $dest) { Write-Output "Only .md how-tos and .js browser flows can be shared."; exit 1 }
    if (-not (Test-Path -LiteralPath $dest)) { New-Item -ItemType Directory -Path $dest -Force | Out-Null }
    $t = Join-Path $dest ([IO.Path]::GetFileName($p))
    $body = Protect-Learning ([IO.File]::ReadAllText($p))
    if ([IO.Path]::GetFileName($p) -ieq 'gotchas.md' -and (Test-Path -LiteralPath $t)) {
        # 1.1.14: shared gotchas merge into the team list (one line each, no duplicates) instead of replacing it
        $cur = [IO.File]::ReadAllText($t); $have = @{}
        foreach ($l in ($cur -split "`r?`n")) { if ($l -match '^\s*-\s+\S') { $have[(ConvertTo-GotchaKey ($l -replace '^\s*-\s+(\[[^\]]*\]\s*)?', ''))] = 1 } }
        $add = @(); foreach ($l in ($body -split "`r?`n")) { if ($l -match '^\s*-\s+\S') { $k = ConvertTo-GotchaKey ($l -replace '^\s*-\s+(\[[^\]]*\]\s*)?', ''); if (-not $have.ContainsKey($k)) { $have[$k] = 1; $add += $l.Trim() } } }
        $body = $cur.TrimEnd() + $(if ($add.Count) { "`n" + ($add -join "`n") } else { '' }) + "`n"
        Write-Output "Merged $($add.Count) new gotcha(s) into $(Get-RelKit $t)."
    }
    Write-TextFile $t $body; Remove-Item -LiteralPath $p -Force
    Write-Output "Shared (scrubbed): $(Get-RelKit $t) - the maintainer reviews and pushes it."; exit 0
}
$fs = @(Get-ChildItem -LiteralPath $ob -File -ErrorAction SilentlyContinue | Where-Object { @('.md', '.js') -contains $_.Extension.ToLower() })
if (-not $fs.Count) { Write-Output 'local\learn-outbox is empty.'; exit 0 }
foreach ($f in $fs) { $first = (Protect-Learning ([IO.File]::ReadAllText($f.FullName)) -split "`n")[0]; Write-Output ("{0}  {1}" -f $f.Name, $first.Trim()) }
Write-Output 'Review: -Show <name>; share: -Approve <name> (asks you).'
exit 0
