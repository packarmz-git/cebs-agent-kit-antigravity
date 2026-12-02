<#
.SYNOPSIS
  Resolve the OAuth2 token URL for an environment from the local OpenAPI / Swagger spec (local\api-spec, else
  <apiPortalPath>\openapi). Reads OpenAPI 3 components.securitySchemes.*.flows.clientCredentials.tokenUrl (other flows as a
  fallback) and Swagger 2 securityDefinitions.*.tokenUrl, in .yaml / .yml / .json files. Several candidates: the one naming
  the environment (L1/L3/L4/L6 in the host or path) wins, then one on the base URL's host. A relative tokenUrl is joined to
  -BaseUrl. Prints the URL (exit 0), or nothing with exit 1 when the spec has none (then ask the user). Read-only.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Get-ApiTokenUrl.ps1 -Env L3 [-BaseUrl https://...] [-List]
#>
param([Parameter(Mandatory = $true)][ValidateSet('L1', 'L3', 'L4', 'L6')][string]$Env, [string]$BaseUrl, [string]$SpecDir, [switch]$List)
. "$PSScriptRoot\_Common.ps1"
function Get-SpecDirs {
    if ($SpecDir) { return @($SpecDir) }
    $d = @(); $l = Join-Kit 'local\api-spec'; if (Test-Path -LiteralPath $l) { $d += $l }
    try { $p = Join-Path (Get-ApiPortalPath) 'openapi'; if ((Test-Path -LiteralPath $p) -and -not $d.Count) { $d += $p } } catch { }
    return $d
}
function Add-Cand($list, [string]$url, [string]$flow, [string]$file) { if ($url) { $list.Add([pscustomobject]@{ url = $url.Trim().Trim('"', "'"); flow = $flow; file = $file }) } }
function Read-JsonSpec($o, $list, [string]$file) {
    $sets = @()
    if ($o.PSObject.Properties['components'] -and $o.components.PSObject.Properties['securitySchemes']) { $sets += $o.components.securitySchemes }
    if ($o.PSObject.Properties['securityDefinitions']) { $sets += $o.securityDefinitions }
    foreach ($ss in $sets) { foreach ($s in $ss.PSObject.Properties) {
        $v = $s.Value
        if ($v.PSObject.Properties['flows']) { foreach ($f in $v.flows.PSObject.Properties) { if ($f.Value.PSObject.Properties['tokenUrl']) { Add-Cand $list ([string]$f.Value.tokenUrl) $f.Name $file } } }
        elseif ($v.PSObject.Properties['tokenUrl']) { Add-Cand $list ([string]$v.tokenUrl) $(if ($v.PSObject.Properties['flow']) { [string]$v.flow } else { '' }) $file }
    } }
}
function Read-YamlSpec([string[]]$lines, $list, [string]$file) {
    # indentation scan of the standard structure; a file that IS a split-out security scheme (e.g. securitySchemes.yaml,
    # token.yaml) is read whole. Tracks the current flow name (clientCredentials / application / ...).
    $whole = ([IO.Path]::GetFileNameWithoutExtension($file) -match '(?i)secur|token|auth|oauth')
    $inSec = -1; $flow = ''; $flowInd = -1
    foreach ($raw in $lines) {
        $ln = $raw -replace '\s+#.*$', ''; if (-not $ln.Trim() -or $ln.Trim().StartsWith('#')) { continue }
        $ind = $ln.Length - $ln.TrimStart().Length; $t = $ln.Trim()
        if ($inSec -ge 0 -and $ind -le $inSec) { $inSec = -1 }
        if ($t -match '^(securitySchemes|securityDefinitions)\s*:\s*$') { $inSec = $ind; continue }
        if ($flowInd -ge 0 -and $ind -le $flowInd) { $flow = ''; $flowInd = -1 }
        if ($t -match '^(clientCredentials|authorizationCode|password|implicit)\s*:\s*$') { $flow = $Matches[1]; $flowInd = $ind; continue }
        if ($t -match '^flow\s*:\s*(\S+)') { $flow = $Matches[1].Trim('"', "'") }
        if ($t -match '^tokenUrl\s*:\s*(.+)$' -and ($inSec -ge 0 -or $whole)) { Add-Cand $list $Matches[1] $flow $file }
    }
}
$c = New-Object System.Collections.Generic.List[object]
foreach ($d in (Get-SpecDirs)) {
    foreach ($f in @(Get-ChildItem -LiteralPath $d -Recurse -File -ErrorAction SilentlyContinue | Where-Object { @('.yaml', '.yml', '.json') -contains $_.Extension.ToLower() })) {
        try {
            if ($f.Extension -ieq '.json') { Read-JsonSpec ([System.IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json) $c $f.Name }
            else { Read-YamlSpec ([System.IO.File]::ReadAllLines($f.FullName)) $c $f.Name }
        } catch { }
    }
}
if (-not $c.Count) { exit 1 }
foreach ($x in $c) { if ($x.url -notmatch '^(?i)https?://' -and $BaseUrl) { $x.url = ([Uri]::new([Uri]($BaseUrl.TrimEnd('/') + '/'), $x.url.TrimStart('/'))).AbsoluteUri } }
$envRe = '(?i)(^|[^a-z0-9])' + $Env + '([^0-9]|$)'
$bh = ''; if ($BaseUrl) { try { $bh = ([Uri]$BaseUrl).Host } catch { } }
function Score($x) {
    $s = 0; $h = ''; try { $h = ([Uri]$x.url).Host } catch { }
    if ($x.url -match $envRe) { $s += 100 } elseif ($x.url -match '(?i)(^|[^a-z0-9])L[1-6]([^0-9]|$)') { $s -= 100 }
    if ($bh -and $h -ieq $bh) { $s += 50 }
    if ($x.flow -match '(?i)^(clientCredentials|application)$') { $s += 10 }
    return $s
}
$ranked = @($c | Sort-Object -Property @{ Expression = { Score $_ }; Descending = $true }, url -Unique:$false)
if ($List) { foreach ($x in $ranked) { Write-Output ("{0}  [{1}] {2} (score {3})" -f $x.url, $x.flow, $x.file, (Score $x)) } }
$best = $ranked[0]
if ((Score $best) -lt 0 -or $best.url -notmatch '^(?i)https?://') { exit 1 }   # only other envs' URLs, or relative with no base
Write-Output $best.url
exit 0
