<#
.SYNOPSIS
  ALM Octane read-only lookups (release table "Octane" column, test links). UNTESTED until live Octane access exists.
.DESCRIPTION
  Sign-in with YOUR personal API key: POST <baseUrl>/authentication/sign_in {client_id, client_secret} -> cookie session
  (LWSSO_COOKIE_KEY), then REST GETs under the shared space + workspace API path (api/shared_spaces/<id>, then the workspace id).
  Config (config.json "octane"): baseUrl https://almoctane-ams.saas.microfocus.com, sharedSpaceId 642011, workspaceId 6006
  (from the UI link /ui/?&p=642011/6006). Keys: tools\Setup-Tokens.ps1 -Name OCTANE (OCTANE_CLIENT_ID / OCTANE_CLIENT_SECRET,
  secure popup). The key is never printed, logged or written to a file. Read-only: no create / update / delete calls exist here.
  Until it has been verified against live Octane, the release table's Octane column takes the ID the user gives
  (tools\Pipeline.ps1 Set -Id <ID> -Octane <id>).
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Octane.ps1 Test-Auth
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Octane.ps1 Get-Item -Id 1234567
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Octane.ps1 Find-ByV1 -BacklogId B-1234567
#>
param(
    [Parameter(Position = 0)][ValidateSet('Test-Auth', 'Get-Item', 'Find-ByV1', 'Config')][string]$Command = 'Config',
    [string]$Id, [string]$BacklogId, [string]$Entity = 'work_items', [int]$Max = 20, [switch]$Json
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
$script:OctSession = $null

function Get-OctaneSettings {
    $cfg = Get-KitConfig
    $o = @{ baseUrl = ''; sharedSpaceId = ''; workspaceId = '' }
    if ($cfg.Contains('octane') -and $cfg.octane) { foreach ($k in @('baseUrl', 'sharedSpaceId', 'workspaceId')) { if ($cfg.octane.PSObject.Properties[$k]) { $o[$k] = ([string]$cfg.octane.$k).Trim() } } }
    if (-not $o.baseUrl -or -not $o.sharedSpaceId -or -not $o.workspaceId) { throw 'config.json octane.baseUrl / sharedSpaceId / workspaceId are not set.' }
    if ($o.baseUrl -notmatch '^https://') { throw 'octane.baseUrl must be https://' }
    if (-not (Test-AllowedHost $o.baseUrl -Web)) { throw "Octane host $(Get-UrlHost $o.baseUrl) is not on the allowlist (config webAllowedHosts)." }
    $o.baseUrl = $o.baseUrl.TrimEnd('/')
    $o.api = ('{0}/api/shared_spaces/{1}/{2}/{3}' -f $o.baseUrl, $o.sharedSpaceId, 'workspaces', $o.workspaceId)
    return $o
}
function Connect-Octane {
    # UNTESTED: API-key sign-in -> cookie session kept in $script:OctSession.
    if ($script:OctSession) { return $script:OctSession }
    $s = Get-OctaneSettings
    $cid = [Environment]::GetEnvironmentVariable('OCTANE_CLIENT_ID'); if (-not $cid) { $cid = [Environment]::GetEnvironmentVariable('OCTANE_CLIENT_ID', 'User') }
    $sec = [Environment]::GetEnvironmentVariable('OCTANE_CLIENT_SECRET'); if (-not $sec) { $sec = [Environment]::GetEnvironmentVariable('OCTANE_CLIENT_SECRET', 'User') }
    if (-not $cid -or -not $sec) { throw 'Octane API key not set: run tools\Setup-Tokens.ps1 -Name OCTANE (secure popup; never paste it into chat).' }
    $body = (@{ client_id = $cid; client_secret = $sec } | ConvertTo-Json -Compress)
    $cid = $null; $sec = $null
    $ws = New-Object Microsoft.PowerShell.Commands.WebRequestSession
    try {
        [void](Invoke-WebRequest -Uri "$($s.baseUrl)/authentication/sign_in" -Method Post -ContentType 'application/json' -Body $body -WebSession $ws -UseBasicParsing -TimeoutSec 30)
    } catch {
        $m = Hide-Secrets $_.Exception.Message
        if ($m -match '\b40[13]\b') { throw "Octane rejected the API key ($m). Create a new key and run tools\Setup-Tokens.ps1 -Name OCTANE." }
        throw "Octane sign-in failed: $m"
    } finally { $body = $null }
    $script:OctSession = $ws
    return $ws
}
function Invoke-OctaneGet([string]$rel) {
    $s = Get-OctaneSettings; $ws = Connect-Octane
    $r = Invoke-WebRequest -Uri "$($s.api)/$rel" -WebSession $ws -UseBasicParsing -TimeoutSec 30 -Headers @{ 'ALM_OCTANE_TECH_PREVIEW' = 'true'; 'Accept' = 'application/json' }
    return ($r.Content | ConvertFrom-Json)
}
function Disconnect-Octane {
    if (-not $script:OctSession) { return }
    try { $s = Get-OctaneSettings; [void](Invoke-WebRequest -Uri "$($s.baseUrl)/authentication/sign_out" -Method Post -WebSession $script:OctSession -UseBasicParsing -TimeoutSec 15) } catch { }
    $script:OctSession = $null
}
function ConvertTo-OctaneRow($e) {
    $st = ''; if ($e.PSObject.Properties['phase'] -and $e.phase -and $e.phase.PSObject.Properties['name']) { $st = [string]$e.phase.name }
    $sub = ''; if ($e.PSObject.Properties['subtype']) { $sub = [string]$e.subtype }
    $s = Get-OctaneSettings
    return [pscustomobject][ordered]@{ id = [string]$e.id; name = [string]$e.name; subtype = $sub; phase = $st; url = "$($s.baseUrl)/ui/?&p=$($s.sharedSpaceId)/$($s.workspaceId)#/entity-navigation?entityType=work_item&id=$($e.id)" }
}
function Get-OctaneItem {
    <# .SYNOPSIS UNTESTED. One Octane entity by numeric ID (read-only). #>
    param([Parameter(Mandatory = $true)][string]$Id, [string]$Entity = 'work_items')
    if ($Id -notmatch '^\d+$') { throw "Octane ID must be numeric, got '$Id'." }
    if ($Entity -notmatch '^[a-z_]+$') { throw 'Bad entity name.' }
    return (ConvertTo-OctaneRow (Invoke-OctaneGet "$Entity/$Id`?fields=id,name,subtype,phase"))
}
function Find-OctaneByV1 {
    <# .SYNOPSIS UNTESTED. Octane work items / tests whose name contains the V1 backlog ID (e.g. B-1234567), read-only text search. #>
    param([Parameter(Mandatory = $true)][string]$BacklogId, [string]$Entity = 'work_items', [int]$Max = 20)
    if ($BacklogId -notmatch '^[A-Za-z]{1,3}-\d+$') { throw "Backlog ID must look like B-1234567, got '$BacklogId'." }
    if ($Entity -notmatch '^[a-z_]+$') { throw 'Bad entity name.' }
    $q = [Uri]::EscapeDataString('"name EQ ^*' + $BacklogId + '*^"')
    $r = Invoke-OctaneGet "$Entity`?query=$q&fields=id,name,subtype,phase&limit=$([Math]::Min([Math]::Max($Max, 1), 100))"
    return @(@($r.data) | ForEach-Object { ConvertTo-OctaneRow $_ })
}

try {
    switch ($Command) {
        'Config' { $s = Get-OctaneSettings; Write-Output "Octane: $($s.baseUrl) shared space $($s.sharedSpaceId) workspace $($s.workspaceId) (lookups UNTESTED until live access)" }
        'Test-Auth' { [void](Connect-Octane); Write-Output 'Octane sign-in OK (API key works).' }
        'Get-Item' { $o = Get-OctaneItem -Id $Id -Entity $Entity; if ($Json) { $o | ConvertTo-Json } else { $o | Format-List | Out-String | Write-Output } }
        'Find-ByV1' { $o = @(Find-OctaneByV1 -BacklogId $BacklogId -Entity $Entity -Max $Max); if ($Json) { ConvertTo-Json @($o) } else { Write-Output "$($o.Count) Octane match(es) for $BacklogId (UNTESTED lookup - confirm with the user before using an ID)"; $o | Format-Table -AutoSize | Out-String | Write-Output } }
    }
} catch { Write-Output ("[Octane] " + (Hide-Secrets $_.Exception.Message)); exit 2 } finally { Disconnect-Octane }
exit 0
