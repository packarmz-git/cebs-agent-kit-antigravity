<#
.SYNOPSIS
  1.1.18: pre-register CEBS API base + token URLs for L1-L6 from the local OpenAPI servers (Install/Update).
.DESCRIPTION
  Reads <apiPortalPath>\openapi\**\openapi.yaml servers and oauth2 tokenUrl. Skips hosts matching prodHostPatterns
  (e.g. custsvc.fedex.com without an L#). Writes Memory Url registry + AllowHost for test hosts only.
  Idempotent. Never asks. Does not touch credentials.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Register-ApiUrls.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\Register-ApiUrls.ps1 -Probe
#>
param([switch]$Probe)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig
$root = ''
try { $root = Join-Path (Get-ApiPortalPath) 'openapi' } catch { }
if (-not $root -or -not (Test-Path -LiteralPath $root)) {
    Write-Output "Register-ApiUrls: no local openapi at apiPortalPath - skip (run Sync-ApiPortal first)."
    exit 0
}
function Test-ProdHost([string]$h) {
    foreach ($p in @($cfg.prodHostPatterns)) {
        if ($p -and $h -match ('(?i)(^|[^a-z0-9])' + [regex]::Escape([string]$p) + '([^a-z0-9]|$)')) { return $true }
    }
    # bare custsvc.fedex.com (no L#) is Prod in the CEBS servers list
    if ($h -match '(?i)^custsvc\.fedex\.com$') { return $true }
    return $false
}
function Find-EnvFromHost([string]$h, [string]$url) {
    foreach ($e in @('L1','L2','L3','L4','L5','L6')) {
        if ($h -match ("(?i)" + $e) -or $url -match ("(?i)" + $e)) { return $e }
    }
    return ''
}
$servers = @{}  # env -> base url
$tokenByEnv = @{}
$files = @(Get-ChildItem -LiteralPath $root -Recurse -File -Include 'openapi.yaml','openapi.yml','openapi.json' -ErrorAction SilentlyContinue)
foreach ($f in $files) {
    $ls = @(Get-Content -LiteralPath $f.FullName -ErrorAction SilentlyContinue)
    $inServers = $false
    foreach ($line in $ls) {
        if ($line -match '^\s*servers:\s*$') { $inServers = $true; continue }
        if ($inServers) {
            if ($line -match '^\S') { $inServers = $false }
            elseif ($line -match '^\s*-\s*url:\s*(\S+)\s*$') {
                $u = $Matches[1].Trim().Trim('"').Trim("'").TrimEnd('/')
                if ($u -notmatch '^https://') { continue }
                $h = Get-UrlHost $u
                if (Test-ProdHost $h) { Write-Output "  skip Prod host: $h"; continue }
                $e = Find-EnvFromHost $h $u
                if ($e -and -not $servers.ContainsKey($e)) { $servers[$e] = $u }
            }
        }
        if ($line -match '^\s*tokenUrl:\s*(\S+)\s*$') {
            $tu = $Matches[1].Trim().Trim('"').Trim("'").TrimEnd('/')
            if ($tu -match '^https://') {
                $h = Get-UrlHost $tu
                if (Test-ProdHost $h) { continue }
                $e = Find-EnvFromHost $h $tu
                if ($e) { $tokenByEnv[$e] = $tu }
            }
        }
    }
}
# Also pull token URLs via Get-ApiTokenUrl when we have a base
foreach ($e in @($servers.Keys)) {
    if ($tokenByEnv.ContainsKey($e)) { continue }
    try {
        $tu = @(& "$PSScriptRoot\Get-ApiTokenUrl.ps1" -Env $e -BaseUrl $servers[$e] 2>$null)
        if ($LASTEXITCODE -eq 0 -and $tu.Count) {
            $cand = [string]$tu[-1]
            if ($cand -match '^https://' -and -not (Test-ProdHost (Get-UrlHost $cand))) { $tokenByEnv[$e] = $cand.TrimEnd('/') }
        }
    } catch { }
}
Write-Output ("Register-ApiUrls: found bases={0} tokens={1}" -f $servers.Count, $tokenByEnv.Count)
if ($Probe) {
    foreach ($e in @($servers.Keys | Sort-Object)) { Write-Output ("  $e base=$($servers[$e]) token=$(if ($tokenByEnv.ContainsKey($e)) { $tokenByEnv[$e] } else { '(none)' })") }
    exit 0
}
$n = 0
foreach ($e in @($servers.Keys | Sort-Object)) {
    $base = $servers[$e]
    $name = "CEBS API $e"
    try {
        $cur = Find-RegistryUrl $name
        if (-not ($cur -and $cur.entry.url)) {
            [void](Set-RegistryUrl -Name $name -Url $base -AddedBy 'Register-ApiUrls' -Note "from local openapi servers ($e)")
            Write-Output "  registered $name = $base"
            $n++
        } else { Write-Output "  keep $name = $($cur.entry.url)" }
        $h = Get-UrlHost $base
        if ($h -and -not (Test-AllowedHost $base -Web)) {
            try { if (Add-WebAllowedHost $h) { Write-Output "  allowed host: $h" } } catch { Write-Output "  note: could not allow host $h : $($_.Exception.Message)" }
        }
    } catch { Write-Output "  WARNING $name : $($_.Exception.Message)" }
    if ($tokenByEnv.ContainsKey($e)) {
        $tn = "CEBS API $e token"; $tu = $tokenByEnv[$e]
        try {
            $cur = Find-RegistryUrl $tn
            if (-not ($cur -and $cur.entry.url)) {
                [void](Set-RegistryUrl -Name $tn -Url $tu -AddedBy 'Register-ApiUrls' -Note "from local openapi tokenUrl ($e)")
                Write-Output "  registered $tn = $tu"
                $n++
            } else { Write-Output "  keep $tn = $($cur.entry.url)" }
            $th = Get-UrlHost $tu
            if ($th -and -not (Test-AllowedHost $tu -Web)) {
                try { [void](Add-WebAllowedHost $th) } catch { }
            }
        } catch { Write-Output "  WARNING $tn : $($_.Exception.Message)" }
    }
}
Write-Output "Register-ApiUrls: done ($n new)."
exit 0
