<#
.SYNOPSIS
  Call the CEBS case API in a test environment (L1 non-APIM, L3, L4, L6) with an OAuth2 client-credentials token (1.1.9).
.DESCRIPTION
  - URLs: the shared URL list (tools\Memory.ps1 Url), names 'CEBS API <env>' (base URL) and 'CEBS API <env> token' (token
    URL). Unknown -> exit 3 with the question to ask the user once (config apiEnvs.<env>.suggestBaseUrl is only a suggestion).
  - Never Prod: Prod host patterns are always refused; the host must be on allowedHosts / webAllowedHosts (a new host is
    added only with the user's OK: tools\Memory.ps1 Url -Set ... -AllowHost).
  - Credentials: user env vars CEBS_API_CLIENT_ID_<env> / CEBS_API_CLIENT_SECRET_<env>, falling back to CEBS_API_CLIENT_ID /
    CEBS_API_CLIENT_SECRET (tools\Setup-Tokens.ps1 -Name API [-ApiEnv L3]). Never printed, logged or saved.
  - Token request style per env (config apiEnvs.<env>.tokenRequest): form (default) | basic | json - match the spec's
    auth/token definition (<apiPortalPath>\openapi\paths\token.yaml).
  - -Operation <operationId> finds the path + method in <apiPortalPath>\openapi (or pass -Path and -Method).
  - Saves the request and response (Authorization and secrets redacted) to <item>\test-data\api\ and journals the call
    and any case ID found in the response. 1.1.21: marks the test window for tools\Dynatrace.ps1 Check (env, item, case ID). -DryRun (or kit dry run) prints the redacted request and calls nothing.
  Test data only: synthetic values, never real customer data.
.EXAMPLE
  .\tools\Api-Case.ps1 -Env L3 -Operation createCase -BodyFile work\...\test-data\api\create-case.json -Item B-1234567 -DryRun
  .\tools\Api-Case.ps1 -Env L1 -Path /cases -Method POST -BodyFile body.json -Item B-1234567
#>
param(
    [Parameter(Mandatory = $true)][ValidateSet('L1', 'L3', 'L4', 'L6')][string]$Env,
    [string]$Operation, [string]$Path,
    [ValidateSet('', 'GET', 'POST', 'PUT', 'PATCH', 'DELETE')][string]$Method = '',
    [string]$BodyFile, [Alias('Story', 'Id')][string]$Item, [string]$Agent = 'testdata',
    [switch]$DryRun, [switch]$Reset, [switch]$ConfirmReset, [int]$TimeoutSec = 0
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
Assert-NotPaused
$cfg = Get-KitConfig
if ($TimeoutSec -le 0) { $TimeoutSec = [int]$cfg.apiTimeoutSec; if ($TimeoutSec -le 0) { $TimeoutSec = 60 } }
if (Test-DryRun) { $DryRun = [switch]$true }
$ec = $null; if ($cfg.apiEnvs -and $cfg.apiEnvs.PSObject.Properties[$Env]) { $ec = $cfg.apiEnvs.$Env }
function EC([string]$n, [string]$d = '') { if ($null -ne $ec -and $ec.PSObject.Properties[$n] -and $null -ne $ec.$n -and [string]$ec.$n -ne '') { return [string]$ec.$n }; return $d }
if ($Item) { [void](Test-ItemId $Item); if (-not (Find-ItemDir $Item)) { throw "No work item folder for $Item." } }

# ---- URLs (ask once, save, reuse)
function Need-Url([string]$name, [string]$suggest, [string]$what) {
    $f = Find-RegistryUrl $name
    if ($f -and $f.entry.url) { return ([string]$f.entry.url).TrimEnd('/') }
    if ($suggest -and (Test-RetiredPegaHost (Get-UrlHost $suggest))) { $suggest = '' }   # 1.1.14: retired example host
    Write-Output "UNKNOWN URL '$name' ($what). Ask the user once$(if ($suggest) { " (suggestion: $suggest)" } else { ' (no known default - ask)' }), then:"
    Write-Output "  tools\Memory.ps1 Url -Set -Name `"$name`" -Url https://... -Agent $Agent   (add -AllowHost only after the user confirms it is a test host, never Prod)"
    exit 3
}
$base = Need-Url "CEBS API $Env" (EC 'suggestBaseUrl') "base URL of the case API in $Env$(if ((EC 'apim' 'true') -eq 'False') { ', non-APIM (direct Pega)' })"
# token URL (1.1.12): saved URL list, else local\secrets\api.json, else the spec's securitySchemes / securityDefinitions
# tokenUrl for this env; still missing -> asked in the secure popup below (pre-filled from the spec when it has one)
# 1.1.16: -Reset needs -ConfirmReset (the user only); the store keeps .bak1..bak3
if ($Reset -and -not $ConfirmReset) { Write-Output "REFUSED: -Reset deletes the saved $Env API credentials. Only the user resets them, in their own terminal: add -ConfirmReset (a copy stays in local\secrets\api.json.bak1). Agents never run it."; exit 2 }
try {
    if ($Reset) { Clear-ApiCreds $Env; Write-Output "Saved API credentials for $Env cleared (previous store kept as local\secrets\api.json.bak1) - the secure popup asks again." }
    $fc = Get-ApiCreds $Env
} catch { Write-Output $_.Exception.Message; exit 3 }
if (@($fc._failed).Count) { Write-Output "DECRYPT FAILED: the saved $Env API credentials ($(@($fc._failed) -join ', ')) are in local\secrets\api.json but cannot be decrypted by this Windows user (DPAPI). They are NOT missing and nothing was changed. The user re-enters them: tools\Api-Case.ps1 -Env $Env ... -Reset -ConfirmReset (own terminal)."; exit 3 }
$tokUrl = ''; $tf = Find-RegistryUrl "CEBS API $Env token"; if ($tf -and $tf.entry.url) { $tokUrl = ([string]$tf.entry.url).TrimEnd('/') }
if (-not $tokUrl -and $fc -and $fc.PSObject.Properties['tokenUrl'] -and $fc.tokenUrl) { $tokUrl = [string]$fc.tokenUrl }
$specTok = ''
try {
    $tu = @(& "$PSScriptRoot\Get-ApiTokenUrl.ps1" -Env $Env -BaseUrl $base 2>$null)
    if ($LASTEXITCODE -eq 0 -and $tu.Count) { $specTok = [string]$tu[-1] }
} catch { Write-Output "NOTE: Get-ApiTokenUrl failed ($($_.Exception.Message)) - will use registry / popup." }

if (-not $tokUrl -and $specTok -and -not $Reset) { $tokUrl = $specTok; Write-Output "Token URL from the spec (securitySchemes tokenUrl, $Env): $tokUrl" }
function Test-CallUrl([string]$u) {

    $h = Get-UrlHost $u
    foreach ($p in @($cfg.prodHostPatterns)) { if ($p -and $h -match ('(?i)(^|[^a-z])' + [regex]::Escape([string]$p) + '([^a-z]|$)')) { Write-Output "REFUSED: '$h' matches a Prod host pattern - the kit never calls Prod."; exit 2 } }
    if ($u -match '^(?i)http://' -and $h -notmatch '^(localhost|127\.0\.0\.1)$') { Write-Output "REFUSED: $u is not https."; exit 2 }
    if (-not (Test-AllowedHost $u -Web)) { Write-Output "REFUSED: '$h' is not on allowedHosts / webAllowedHosts. Ask the user to confirm it is a $Env test host, then: tools\Memory.ps1 Url -Set -Name `"CEBS API $Env`" -Url $u -AllowHost"; exit 2 }
}
Test-CallUrl $base; if ($tokUrl) { Test-CallUrl $tokUrl }

# ---- operation -> path + method from the local spec
function Find-Operation([string]$op) {
    $root = Join-Path (Get-ApiPortalPath) 'openapi'
    if (-not (Test-Path -LiteralPath $root)) { throw "API spec not found at $root - run tools\Sync-ApiPortal.ps1, or pass -Path and -Method." }
    $files = @(Get-ChildItem -LiteralPath $root -Recurse -File -Include '*.yaml', '*.yml' -ErrorAction SilentlyContinue)
    foreach ($f in $files) {
        $ls = @(Get-Content -LiteralPath $f.FullName)
        for ($i = 0; $i -lt $ls.Count; $i++) {
            if ($ls[$i] -notmatch ('^(\s*)operationId:\s*["'']?' + [regex]::Escape($op) + '["'']?\s*$')) { continue }
            $ind = $Matches[1].Length; $meth = ''; $pth = ''; $mi = -1
            for ($j = $i - 1; $j -ge 0; $j--) { if ($ls[$j] -match '^(\s*)(get|post|put|patch|delete):\s*$' -and $Matches[1].Length -lt $ind) { $meth = $Matches[2].ToUpperInvariant(); $mi = $j; $mind = $Matches[1].Length; break } }
            if ($mi -ge 0) { for ($j = $mi - 1; $j -ge 0; $j--) { if ($ls[$j] -match '^(\s*)["'']?(/[^"'':]*)["'']?:\s*$' -and $Matches[1].Length -lt $mind) { $pth = $Matches[2]; break } } }
            if (-not $pth) {
                # split file (Redocly): find the root path whose $ref points at this file
                $rel = $f.Name
                foreach ($g in $files) {
                    $gl = @(Get-Content -LiteralPath $g.FullName)
                    for ($k = 0; $k -lt $gl.Count; $k++) {
                        if ($gl[$k] -match ('\$ref:\s*["'']?[^"'']*' + [regex]::Escape($rel) + '["'']?\s*$')) {
                            for ($q = $k - 1; $q -ge 0; $q--) { if ($gl[$q] -match '^\s*["'']?(/[^"'':]*)["'']?:\s*$') { $pth = $Matches[1]; break } }
                            if ($pth) { break }
                        }
                    }
                    if ($pth) { break }
                }
            }
            if ($meth -and $pth) { return @{ path = $pth; method = $meth; file = $f.FullName.Substring($root.Length + 1) } }
        }
    }
    throw "operationId '$op' not found in $root (or its path / method could not be read) - pass -Path and -Method from the spec."
}
$src = ''
if ($Operation -and -not $Path) { $o = Find-Operation $Operation; $Path = $o.path; if (-not $Method) { $Method = $o.method }; $src = "spec $($o.file)" }
if (-not $Path) { throw 'Pass -Operation <operationId> or -Path </path>.' }
if (-not $Method) { $Method = $(if ($BodyFile) { 'POST' } else { 'GET' }) }
if ($Method -eq 'DELETE') { Write-Output 'REFUSED: DELETE through the API is a delete - only with the user''s explicit OK, done by the user.'; exit 2 }
if ($Path -match '\{[^}]+\}') { throw "Path $Path still has a {parameter}: pass the filled path with -Path." }
$url = $base + '/' + $Path.TrimStart('/')
Assert-AllowedHost $url -Web

$body = ''
if ($BodyFile) {
    if (-not (Test-Path -LiteralPath $BodyFile)) { throw "Body file not found: $BodyFile" }
    $body = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $BodyFile).ProviderPath)
    try { [void]($body | ConvertFrom-Json) } catch { throw "Body file is not valid JSON: $($_.Exception.Message)" }
}

# ---- credentials (env only; never printed)
function Get-Cred([string]$b) {
    foreach ($n in @("${b}_$Env", $b)) { foreach ($sc in @('Process', 'User')) { $v = $null; try { $v = [Environment]::GetEnvironmentVariable($n, $sc) } catch { }; if ($v) { return @{ name = $n; value = $v } } } }
    return $null
}
# credentials (1.1.12): local\secrets\api.json (per env, secret protected), else the old env vars (migrated into the file),
# else the secure popup for exactly the missing ones. Values are never printed.
$cid = $null; $csec = $null
if ($fc.clientId) { $cid = @{ name = "local\secrets\api.json ($Env)"; value = $fc.clientId } }
if ($fc.clientSecret) { $csec = @{ name = "local\secrets\api.json ($Env)"; value = $fc.clientSecret } }
if (-not $Reset) {
    $mig = @{}
    if (-not $cid) { $c0 = Get-Cred 'CEBS_API_CLIENT_ID'; if ($c0) { $cid = $c0; $mig.clientId = $c0.value } }
    if (-not $csec) { $c0 = Get-Cred 'CEBS_API_CLIENT_SECRET'; if ($c0) { $csec = $c0; $mig.clientSecret = $c0.value } }
    if ($mig.Count) { try { Set-ApiCreds $Env $mig } catch { Write-Output $_.Exception.Message; exit 3 }; Write-Output "API credentials for $Env moved from environment variables into local\secrets\api.json (values not shown)." }
}
if (-not $cid) { $v = Get-UserSecretFromFile ("CEBS_API_CLIENT_ID_" + $Env); if (-not $v) { $v = Get-UserSecretFromFile 'CEBS_API_CLIENT_ID' }; if ($v) { $cid = @{ name = "credentials.json ($Env)"; value = $v } } }
if (-not $csec) { $v = Get-UserSecretFromFile ("CEBS_API_CLIENT_SECRET_" + $Env); if (-not $v) { $v = Get-UserSecretFromFile 'CEBS_API_CLIENT_SECRET' }; if ($v) { $csec = @{ name = "credentials.json ($Env)"; value = $v } } }
$miss = @(); if (-not $cid) { $miss += 'clientId' }; if (-not $csec) { $miss += 'clientSecret' }; if (-not $tokUrl) { $miss += 'tokenUrl' }
if ($miss.Count) {
    Write-Output "Opening the secure popup for $Env ($($miss -join ', '))..."
    $ans = Read-ApiCredDialog $Env $miss $specTok
    if ($ans) {
        $sv = @{}; foreach ($k in $miss) { if ($ans.ContainsKey($k) -and $ans[$k]) { $sv[$k] = $ans[$k] } }
        if ($sv.Count) { try { Set-ApiCreds $Env $sv } catch { Write-Output $_.Exception.Message; exit 3 }; Write-Output "Saved for $Env in local\secrets\api.json: $(@($sv.Keys) -join ', ') (values not shown)." }
        if ($sv.clientId) { $cid = @{ name = "local\secrets\api.json ($Env)"; value = $sv.clientId } }
        if ($sv.clientSecret) { $csec = @{ name = "local\secrets\api.json ($Env)"; value = $sv.clientSecret } }
        if ($sv.tokenUrl) { $tokUrl = $sv.tokenUrl.TrimEnd('/'); Test-CallUrl $tokUrl }
    }
}
if (-not $tokUrl) { Write-Output "BLOCKED: no token URL for $Env (none in the spec, popup cancelled). Run again to get the popup, or ask the user (API credentials: contact Marshal Packard (marshal.packard@fedex.com))."; exit 3 }
$style = (EC 'tokenRequest' 'form').ToLowerInvariant(); $scope = EC 'tokenScope'
$redReq = [ordered]@{
    env = $Env; operation = $Operation; source = $src; method = $Method; url = $url
    headers = [ordered]@{ Authorization = 'Bearer [REDACTED]'; 'Content-Type' = 'application/json'; Accept = 'application/json' }
    body = $(if ($body) { try { $body | ConvertFrom-Json } catch { $body } } else { $null })
    token = [ordered]@{ url = $tokUrl; style = $style; grant_type = 'client_credentials'; scope = $scope
        client_id_from = $(if ($cid) { "$($cid.name) (value redacted)" } else { 'MISSING' }); client_secret_from = $(if ($csec) { "$($csec.name) (value redacted)" } else { 'MISSING' }) }
}
function ConvertTo-RedactedJson($o, [string[]]$extra) {
    $t = ([pscustomobject]$o) | ConvertTo-Json -Depth 20
    foreach ($x in $extra) { if ($x -and $x.Length -ge 4) { $t = $t.Replace($x, '[REDACTED]') } }
    $t = [regex]::Replace($t, '(?i)("(access_token|refresh_token|id_token|client_secret|password)"\s*:\s*)"[^"]*"', '$1"[REDACTED]"')
    return (Hide-Secrets $t)
}
if ($DryRun) {
    Write-Output "[Api-Case] DRY RUN - nothing sent ($Env)"
    Write-Output (ConvertTo-RedactedJson $redReq @())
    if (-not $cid -or -not $csec) { Write-Output "NOTE: API credentials for $Env are not set - the secure popup asks on the next run." }
    exit 0
}
if (-not $cid -or -not $csec) { Write-Output "BLOCKED: API credentials for $Env are not set. Run the same command again for the secure popup (the user re-enters saved ones with -Reset -ConfirmReset); never paste them in chat. No credentials yet: contact Marshal Packard (marshal.packard@fedex.com)."; exit 4 }

# ---- token
$secrets = @($cid.value, $csec.value)
$tok = $null
try {
    $th = @{ Accept = 'application/json' }; $tb = $null; $ct = 'application/x-www-form-urlencoded'
    $form = 'grant_type=client_credentials'; if ($scope) { $form += '&scope=' + [Uri]::EscapeDataString($scope) }
    switch ($style) {
        'basic' { $th['Authorization'] = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($cid.value + ':' + $csec.value)); $tb = $form }
        'json' { $ct = 'application/json'; $jb = [ordered]@{ grant_type = 'client_credentials'; client_id = $cid.value; client_secret = $csec.value }; if ($scope) { $jb.scope = $scope }; $tb = ([pscustomobject]$jb) | ConvertTo-Json -Compress }
        default { $tb = $form + '&client_id=' + [Uri]::EscapeDataString($cid.value) + '&client_secret=' + [Uri]::EscapeDataString($csec.value) }
    }
    $tr = Invoke-RestMethod -Uri $tokUrl -Method Post -Headers $th -ContentType $ct -Body $tb -TimeoutSec $TimeoutSec
    $tok = [string]$tr.access_token
} catch {
    $m = $_.Exception.Message; foreach ($x in $secrets) { if ($x) { $m = $m.Replace($x, '[REDACTED]') } }
    Write-Output "ERROR: token request to $tokUrl failed: $(Hide-Secrets $m)"; exit 5
}
if (-not $tok) { Write-Output "ERROR: the token response from $tokUrl has no access_token (check tokenRequest '$style' against the spec; still failing: contact Marshal Packard (marshal.packard@fedex.com))."; exit 5 }
$secrets += $tok

# ---- call
$status = 0; $respText = ''; $callMs = [string][DateTimeOffset]::Now.ToUnixTimeMilliseconds()
try {
    $p = @{ Uri = $url; Method = $Method; Headers = @{ Authorization = "Bearer $tok"; Accept = 'application/json' }; TimeoutSec = $TimeoutSec; UseBasicParsing = $true }
    if ($body) { $p.Body = [Text.Encoding]::UTF8.GetBytes($body); $p.ContentType = 'application/json' }
    $r = Invoke-WebRequest @p
    $status = [int]$r.StatusCode; $respText = [string]$r.Content
} catch {
    $resp = $null; try { $resp = $_.Exception.Response } catch { }
    if ($resp) { try { $status = [int]$resp.StatusCode } catch { }; try { $sr = New-Object System.IO.StreamReader($resp.GetResponseStream()); $respText = $sr.ReadToEnd() } catch { } }
    if (-not $respText) { $respText = $_.Exception.Message }
}
$tok = $null
foreach ($x in $secrets) { if ($x) { $respText = $respText.Replace($x, '[REDACTED]') } }
$respObj = $respText; try { $respObj = $respText | ConvertFrom-Json } catch { }
$caseId = ''
if ($respObj -is [psobject]) {
    foreach ($cand in @($respObj, $(if ($respObj.PSObject.Properties['data']) { $respObj.data }))) {
        if ($null -eq $cand -or -not ($cand -is [psobject])) { continue }
        foreach ($k in @('caseId', 'caseID', 'CaseID', 'ID', 'id', 'pyID', 'pzInsKey')) { if ($cand.PSObject.Properties[$k] -and $cand.$k) { $caseId = [string]$cand.$k; break } }
        if ($caseId) { break }
    }
}
$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss'); $lbl = $(if ($Operation) { $Operation } else { ($Path.Trim('/') -replace '[^A-Za-z0-9]+', '-') }); if (-not $lbl) { $lbl = 'call' }
$outDir = $null
if ($Item) { $outDir = Ensure-Dir (Join-Path (Join-Path (Get-ItemDir $Item) 'test-data') 'api') } else { $outDir = Ensure-Dir (Join-Kit 'work\_shared\api') }
$rq = Join-Path $outDir "$stamp-$Env-$lbl.request.json"; $rs = Join-Path $outDir "$stamp-$Env-$lbl.response.json"
Write-TextFile $rq (ConvertTo-RedactedJson $redReq $secrets)
Write-TextFile $rs (ConvertTo-RedactedJson ([ordered]@{ status = $status; caseId = $caseId; body = $respObj }) $secrets)
$ok = ($status -ge 200 -and $status -lt 300)
# 1.1.18: CEBS API often returns HTTP 200 with HighestSeverity ERROR + field messages (e.g. phone must be 10 digits, code 1004)
$appErr = $false; $appMsgs = @()
if ($ok -and $respObj -is [psobject]) {
    $sev = ''
    foreach ($k in @('HighestSeverity', 'highestSeverity', 'Severity', 'severity')) {
        if ($respObj.PSObject.Properties[$k] -and $respObj.$k) { $sev = [string]$respObj.$k; break }
    }
    if ($sev -match '(?i)^ERROR|FAIL') {
        $appErr = $true; $ok = $false
        # collect field-level messages
        foreach ($bag in @($respObj, $(if ($respObj.PSObject.Properties['Notifications']) { $respObj.Notifications }), $(if ($respObj.PSObject.Properties['messages']) { $respObj.messages }), $(if ($respObj.PSObject.Properties['Errors']) { $respObj.Errors }))) {
            if ($null -eq $bag) { continue }
            $items = @($bag); if ($bag -is [psobject] -and $bag.PSObject.Properties['Notification']) { $items = @($bag.Notification) }
            foreach ($it in $items) {
                if ($null -eq $it) { continue }
                if ($it -is [string]) { $appMsgs += $it; continue }
                if (-not ($it -is [psobject])) { continue }
                $code = ''; $msg = ''; $field = ''
                foreach ($k in @('Code','code','Message','message','MessageText','text','Description','description')) { if ($it.PSObject.Properties[$k] -and $it.$k) { if ($k -match '(?i)code') { $code = [string]$it.$k } elseif ($k -match '(?i)field') { $field = [string]$it.$k } else { $msg = [string]$it.$k } } }
                foreach ($k in @('Field','field','Path','path','Property','property')) { if ($it.PSObject.Properties[$k] -and $it.$k) { $field = [string]$it.$k } }
                $appMsgs += (@($code, $field, $msg) | Where-Object { $_ }) -join ' | '
            }
        }
    }
}
Save-TestWindow -Env $Env -Item $Item -Correlation @($caseId) -Start $callMs -End 'now' -Source 'Api-Case'   # 1.1.21: Dynatrace.ps1 Check defaults to this window
if ($Item) { Add-ItemJournal $Item (Resolve-AgentKey $Agent) 'api' ("$Method $url ($Env) -> HTTP $status$(if ($appErr) { ' APP-ERROR' })$(if ($caseId) { "; CASE ID $caseId" }). Files: test-data/api/$(Split-Path -Leaf $rq), $(Split-Path -Leaf $rs). Test data only. [AI-assisted]") }
Write-Output "[Api-Case] $Method $url -> HTTP $status$(if ($appErr) { ' (HighestSeverity ERROR - treated as failure)' })"
if ($caseId) { Write-Output "CASE ID: $caseId  (record it in test-data\test-data-spec.md)" }
if ($appMsgs.Count) { Write-Output 'APP ERRORS:'; foreach ($m in $appMsgs) { if ($m) { Write-Output ("  - " + (Hide-Secrets $m)) } } }
Write-Output "  request:  $rq"
Write-Output "  response: $rs"
if (-not $ok) { exit 6 }
exit 0
