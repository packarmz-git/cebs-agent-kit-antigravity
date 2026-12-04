# _Common.ps1 - shared helpers for the CEBS Agent Kit. Dot-source only:  . "$PSScriptRoot\_Common.ps1"
# PowerShell 5.1 compatible, built-in .NET only, plain ASCII.
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }  # PS 5.1: allow TLS 1.2
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'
$script:KitRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).ProviderPath
$script:KitCredPath = ''
$script:KitCredCache = $null
$script:DecisionKeys = [ordered]@{}
$script:DecisionRequired = @()
$script:DbConnectForms = ''
# Test isolation: Test-Kit sets CEBS_TEST_ROOT to its temp copy; a tool that resolves to any other kit folder refuses to run.
function ConvertTo-CebsCanonPath([string]$p) {
    # Full path, no trailing slash, 8.3 short segments (3707566~1, RUNNER~1) expanded to their long names. Compare case-insensitively.
    if (-not $p) { return '' }
    try { $p = [System.IO.Path]::GetFullPath($p) } catch { }
    if ($p.IndexOf('~') -ge 0) {
        $root = [System.IO.Path]::GetPathRoot($p); $cur = $root
        foreach ($seg in $p.Substring($root.Length).Split([char[]]@('\', '/'), [System.StringSplitOptions]::RemoveEmptyEntries)) {
            $name = $seg
            if ($seg.IndexOf('~') -ge 0) { try { $hit = @([System.IO.Directory]::GetFileSystemEntries($cur, $seg)); if ($hit.Count -eq 1) { $name = [System.IO.Path]::GetFileName($hit[0]) } } catch { } }
            $cur = [System.IO.Path]::Combine($cur, $name)
        }
        $p = $cur
    }
    return $p.TrimEnd('\', '/')
}
if ($env:CEBS_TEST_ROOT) {
    $tr = ConvertTo-CebsCanonPath $env:CEBS_TEST_ROOT; $kr = ConvertTo-CebsCanonPath $script:KitRoot
    $same = $kr.Equals($tr, [System.StringComparison]::OrdinalIgnoreCase)
    if (-not $same -and $env:CEBS_TEST_ID) {
        # same folder under another spelling (junction, subst drive, TEMP alias): the temp copy carries the run's id; a real kit never does
        $mk = [System.IO.Path]::Combine($script:KitRoot, 'local', '.cebs-test-root')
        try { if ([System.IO.File]::Exists($mk) -and ([System.IO.File]::ReadAllText($mk).Trim() -eq $env:CEBS_TEST_ID)) { $same = $true } } catch { }
    }
    if (-not $same) { [Console]::Error.WriteLine("REFUSED: CEBS_TEST_ROOT is set ($tr) but this tool runs from $kr - tests never touch a real kit."); [Environment]::Exit(7) }
}
$script:Utf8 = New-Object System.Text.UTF8Encoding($false)
$script:RetiredPegaHostSha = 'D8C9498EAA'   # 1.1.14: the old example Pega host (retired; dropped from older configs by hash)
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

function Get-KitRoot { return $script:KitRoot }

function Join-Kit([string]$rel) {
    $p = $script:KitRoot
    foreach ($part in ($rel -split '[\\/]')) { if ($part) { $p = Join-Path $p $part } }
    return $p
}

function Get-UserHome {
    if ($env:USERPROFILE) { return $env:USERPROFILE }
    return $HOME
}

function Get-SharedEnvPath { return (Join-Kit 'config\environments.json') }
$script:KitUrlWarnShown = $false
$script:KitUrlIgnoreNote = 'config.json (or local\config.json) has URL/host keys that are ignored; URLs live in config\environments.json. Use localOverrides for a personal test.'
function Test-SharedEndpointTopKey([string]$name) {
    $keys = @('pegaHost', 'devStudioUrl', 'pegaPortalUrl', 'pegaUrls', 'allowedHosts', 'webAllowedHosts', 'prodHostPatterns', 'apiEnvs', 'dtBaseUrl', 'dtEnvironmentName', 'dtAccountUuid', 'dtSegmentName', 'dtSegmentId', 'dtSegmentVariable', 'dtSegmentValue', 'dtHosts', 'v1BaseUrl', 'octane')
    return ($keys -contains $name)
}
function Get-StaleUrlKeyList($obj, [string]$prefix) {
    $out = New-Object System.Collections.Generic.List[string]
    if ($null -eq $obj) { return $out }
    foreach ($p in $obj.PSObject.Properties) {
        $name = [string]$p.Name
        if ($name -like '_*' -or $name -eq 'localOverrides') { continue }
        $path = $(if ($prefix) { $prefix + '.' + $name } else { $name })
        if (Test-SharedEndpointTopKey $name) {
            if ($null -ne $p.Value -and [string]$p.Value) { $out.Add($path) }
            continue
        }
        if ($name -eq 'environments' -and $null -ne $p.Value) {
            foreach ($en in $p.Value.PSObject.Properties) {
                if ($en.Name -like '_*' -or $null -eq $en.Value) { continue }
                $ev = $en.Value
                $ep = $path + '.' + $en.Name
                foreach ($k in @('pegaUrl', 'pegaUrlLdap')) {
                    if ($ev.PSObject.Properties[$k] -and (Get-CredProp $ev $k)) { $out.Add($ep + '.' + $k) }
                }
                if ($ev.PSObject.Properties['api'] -and $null -ne $ev.api) {
                    foreach ($k in @('baseUrl', 'tokenUrl', 'tokenRequest', 'tokenScope')) {
                        if (Get-CredProp $ev.api $k) { $out.Add($ep + '.api.' + $k) }
                    }
                    if ($ev.api.PSObject.Properties['apim'] -and $null -ne $ev.api.apim) { $out.Add($ep + '.api.apim') }
                }
                if ($ev.PSObject.Properties['db'] -and $null -ne $ev.db) {
                    foreach ($k in @('connect', 'user')) {
                        if (Get-CredProp $ev.db $k) { $out.Add($ep + '.db.' + $k) }
                    }
                }
            }
            continue
        }
        if ($name -eq 'versionOne' -and $null -ne $p.Value -and (Get-CredProp $p.Value 'baseUrl')) { $out.Add($path + '.baseUrl') }
        if ($name -eq 'dynatrace' -and $null -ne $p.Value) {
            foreach ($k in @('tenantUrl', 'environmentName', 'accountUuid', 'segmentName', 'segmentId', 'segmentVariable', 'segmentValue', 'hosts')) {
                if ($p.Value.PSObject.Properties[$k] -and $null -ne $p.Value.$k -and [string]$p.Value.$k) { $out.Add($path + '.' + $k) }
            }
        }
    }
    return $out
}
function Merge-UserEnvSecrets($cfg, $userEnvs) {
    if ($null -eq $userEnvs) { return }
    if (-not $cfg.Contains('environments') -or $null -eq $cfg.environments) { $cfg['environments'] = [pscustomobject]@{} }
    foreach ($en in $userEnvs.PSObject.Properties) {
        if ($en.Name -like '_*' -or $null -eq $en.Value) { continue }
        $pwd = ''
        if ($en.Value.PSObject.Properties['db'] -and $null -ne $en.Value.db) { $pwd = Get-CredProp $en.Value.db 'password' }
        if (-not $pwd) { continue }
        $cur = $null
        if ($cfg.environments.PSObject.Properties[$en.Name]) { $cur = $cfg.environments.($en.Name) }
        if ($null -eq $cur) {
            $cfg.environments | Add-Member -NotePropertyName $en.Name -NotePropertyValue ([pscustomobject]@{ db = [pscustomobject]@{ password = $pwd } }) -Force
        } elseif (-not $cur.PSObject.Properties['db'] -or $null -eq $cur.db) {
            $cur | Add-Member -NotePropertyName db -NotePropertyValue ([pscustomobject]@{ password = $pwd }) -Force
        } else {
            $cur.db | Add-Member -NotePropertyName password -NotePropertyValue $pwd -Force
        }
    }
}
function Merge-SecretObject($cfg, [string]$key, $src, [string[]]$fields) {
    if ($null -eq $src) { return }
    $cur = $null
    if ($cfg.Contains($key)) { $cur = $cfg[$key] }
    if ($null -eq $cur) { $cur = [pscustomobject]@{}; $cfg[$key] = $cur }
    foreach ($f in $fields) {
        $v = Get-CredProp $src $f
        if ($v) { $cur | Add-Member -NotePropertyName $f -NotePropertyValue $v -Force }
    }
}
function Add-UniqueHosts($list, $more) {
    $ah = @($list)
    foreach ($h in @($more)) {
        $s = [string]$h
        if ($s -and -not (Test-HostInList $s $ah)) { $ah += $s }
    }
    return $ah
}
function Merge-LocalOverrides($cfg, $ov) {
    if ($null -eq $ov) { return }
    foreach ($p in $ov.PSObject.Properties) {
        $name = [string]$p.Name
        if ($name -like '_*' -or $null -eq $p.Value) { continue }
        if ($name -eq 'environments') {
            if (-not $cfg.Contains('environments') -or $null -eq $cfg.environments) { $cfg['environments'] = [pscustomobject]@{} }
            foreach ($en in $p.Value.PSObject.Properties) {
                if ($en.Name -like '_*' -or $null -eq $en.Value) { continue }
                $cur = $null
                if ($cfg.environments.PSObject.Properties[$en.Name]) { $cur = $cfg.environments.($en.Name) }
                if ($null -eq $cur) {
                    $cfg.environments | Add-Member -NotePropertyName $en.Name -NotePropertyValue $en.Value -Force
                    continue
                }
                foreach ($k in $en.Value.PSObject.Properties) {
                    if ($k.Name -like '_*') { continue }
                    if ($k.Name -in @('api', 'db') -and $null -ne $k.Value) {
                        $sub = $null
                        if ($cur.PSObject.Properties[$k.Name]) { $sub = $cur.($k.Name) }
                        if ($null -eq $sub) { $cur | Add-Member -NotePropertyName $k.Name -NotePropertyValue $k.Value -Force; continue }
                        foreach ($sk in $k.Value.PSObject.Properties) {
                            if ($sk.Name -like '_*') { continue }
                            $sub | Add-Member -NotePropertyName $sk.Name -NotePropertyValue $sk.Value -Force
                        }
                    } else {
                        $cur | Add-Member -NotePropertyName $k.Name -NotePropertyValue $k.Value -Force
                    }
                }
            }
            continue
        }
        if ($name -in @('allowedHosts', 'webAllowedHosts')) {
            $cfg[$name] = @(Add-UniqueHosts @($cfg[$name]) @($p.Value))
            continue
        }
        if ($name -in @('dynatrace', 'octane', 'versionOne') -and $null -ne $p.Value) {
            $cur = $null
            if ($cfg.Contains($name)) { $cur = $cfg[$name] }
            if ($null -eq $cur) { $cfg[$name] = $p.Value; continue }
            foreach ($k in $p.Value.PSObject.Properties) {
                if ($k.Name -like '_*') { continue }
                $cur | Add-Member -NotePropertyName $k.Name -NotePropertyValue $k.Value -Force
            }
            continue
        }
        $cfg[$name] = $p.Value
    }
}
function Merge-UserCebsApi($cfg, $src) {
    if ($null -eq $src) { return }
    $cur = $null
    if ($cfg.Contains('cebsApi')) { $cur = $cfg['cebsApi'] }
    if ($null -eq $cur) { $cur = [pscustomobject]@{}; $cfg['cebsApi'] = $cur }
    foreach ($f in @('clientId', 'clientSecret')) {
        $v = Get-CredProp $src $f
        if ($v) { $cur | Add-Member -NotePropertyName $f -NotePropertyValue $v -Force }
    }
    foreach ($en in @('L1', 'L2', 'L3', 'L4', 'L5', 'L6')) {
        if (-not $src.PSObject.Properties[$en] -or $null -eq $src.$en) { continue }
        $block = $src.$en
        $has = $false
        $h = [ordered]@{}
        foreach ($f in @('clientId', 'clientSecret')) {
            $v = Get-CredProp $block $f
            if ($v) { $h[$f] = $v; $has = $true }
        }
        if ($has) { $cur | Add-Member -NotePropertyName $en -NotePropertyValue ([pscustomobject]$h) -Force }
    }
}
function Get-KitConfig {
    # 1.1.33: shared config\environments.json is authoritative for URLs and hosts.
    $cfg = [ordered]@{
        pegaHost       = ''
        pegaApp        = ''
        team           = 'PP'
        downloadsDir   = ''
        memoryRoot     = 'memory'
        workRoot       = 'work'
        pegaPortalUrl  = ''
        devStudioUrl   = ''
        exportVia      = 'browser'
        prodHostPatterns = @('prod', 'prd', 'production')
        allowedHosts   = @()
        pegaUrls       = $null
        pegaEnv        = ''
        webAllowedHosts = @('www19.v1host.com', 'localhost', '127.0.0.1')
        v1BaseUrl      = ''
        v1Team         = ''
        v1AcField      = ''
        v1Fields       = $null
        v1AcFields     = $null
        v1TimeboxFilter = 'CEBS'
        dtBaseUrl      = 'https://luh09093.apps.dynatrace.com'
        dtEnvironmentName = 'NPE-FEC-FullStack'
        dtSegmentName  = 'pcf-fedex-eai'
        dtSegmentId    = 'lwSJGCYMwZt'
        dtSegmentVariable = 'label'
        dtSegmentValue = '3534799'
        sessionsDir    = '.sessions'
        edgePath       = ''
        pipelineQaSignoff = $true
        pipelineMaxReviewRounds = 3
        pipelineMaxHops = 24
        pipelineGateRetries = 3
        pipelineMaxDefectCycles = 2
        staleStageMinutes = 30
        heartbeatStaleMinutes = 5
        designGate     = $false   # 1.1.18 lean: warn in skills, not a hard Start block by default
        devReadyGate   = $false
        exportHashGate = $false  # 1.1.18 lean: export-hash drift is a note, not auto-invalidate
        pipelineTestDataStage = $true
        lockStaleSec   = 60
        lockTimeoutSec = 15
        lockTtlHours   = 4
        memoryMaxBullets = 50
        dryRun         = $false
        paused         = $false
        defaultAgent   = 'kit'
        exportTimeoutSec = 180
        exportPollSec  = 2
        exportNoStartSec = 45
        exportUrlForm  = 'app'
        maxOutputKB    = 40
        apiPortalPath  = ''
        apiPortalRepo  = ''
        gitExe         = ''
        apiEnvs        = $null
        apiTimeoutSec  = 60
        dbDriverVersion = '19.18.0'
        ruleLookupView = 'pr4_rule_vw'
    }
    # 1.1.33: config\environments.json is authoritative for URLs and hosts.
    # config.example.json supplies non-URL kit defaults. config.json / local\config.json supply
    # secrets and per-user fields only. URL keys in those files are ignored (one warning)
    # unless they are under localOverrides (personal testing).
    $shared = $null
    $sf = Get-SharedEnvPath
    if (Test-Path -LiteralPath $sf) {
        try { $shared = [System.IO.File]::ReadAllText($sf) | ConvertFrom-Json } catch { throw "Cannot parse config\environments.json: $($_.Exception.Message)" }
        foreach ($p in $shared.PSObject.Properties) {
            if ($p.Name -like '_*' -or $p.Name -eq 'pegaEnvDefault') { continue }
            $cfg[$p.Name] = $p.Value
        }
    }
    $ignored = New-Object System.Collections.Generic.List[string]
    $overrides = @()
    foreach ($name in @('config.example.json', 'config.json', 'local\config.json')) {
        $f = Join-Kit $name
        if (-not (Test-Path -LiteralPath $f)) { continue }
        try { $j = [System.IO.File]::ReadAllText($f) | ConvertFrom-Json } catch { throw "Cannot parse ${name}: $($_.Exception.Message)" }
        if ($name -eq 'config.example.json') {
            foreach ($p in $j.PSObject.Properties) {
                if ($p.Name -like '_*') { continue }
                if (Test-SharedEndpointTopKey $p.Name) { continue }
                if ($p.Name -in @('environments', 'dynatrace', 'versionOne', 'octane', 'localOverrides')) { continue }
                $cfg[$p.Name] = $p.Value
            }
            continue
        }
        foreach ($k in @(Get-StaleUrlKeyList $j $name)) { $ignored.Add($k) }
        if ($j.PSObject.Properties['localOverrides'] -and $null -ne $j.localOverrides) { $overrides += ,$j.localOverrides }
        foreach ($p in $j.PSObject.Properties) {
            if ($p.Name -like '_*') { continue }
            if ($p.Name -eq 'kitVersion') { continue }
            if ($p.Name -eq 'localOverrides') { continue }
            if (Test-SharedEndpointTopKey $p.Name) { continue }
            if ($p.Name -eq 'environments') { Merge-UserEnvSecrets $cfg $p.Value; continue }
            if ($p.Name -eq 'versionOne') { Merge-SecretObject $cfg 'versionOne' $p.Value @('token'); continue }
            if ($p.Name -eq 'dynatrace') { Merge-SecretObject $cfg 'dynatrace' $p.Value @('platformToken', 'classicToken', 'oauthClientId', 'oauthClientSecret'); continue }
            if ($p.Name -eq 'octane') { continue }
            if ($p.Name -eq 'cebsApi') { Merge-UserCebsApi $cfg $p.Value; continue }
            $cfg[$p.Name] = $p.Value
        }
    }
    foreach ($ov in $overrides) { Merge-LocalOverrides $cfg $ov }
    if ($null -ne $shared -and -not [string]$cfg['pegaEnv']) {
        $d = Get-CredProp $shared 'pegaEnvDefault'
        if ($d) { $cfg['pegaEnv'] = $d }
    }
    # Fold environments / versionOne / dynatrace sections into the older flat keys when those keys are empty.
    if ($cfg.Contains('environments') -and $null -ne $cfg.environments) {
        $mu = [ordered]@{}
        if ($cfg.pegaUrls) { foreach ($q in $cfg.pegaUrls.PSObject.Properties) { if ([string]$q.Value) { $mu[$q.Name] = [string]$q.Value } } }
        $ae = $null
        if ($cfg.Contains('apiEnvs') -and $null -ne $cfg.apiEnvs) { $ae = $cfg.apiEnvs }
        foreach ($en in @('L1', 'L2', 'L3', 'L4', 'L5', 'L6')) {
            if (-not $cfg.environments.PSObject.Properties[$en] -or $null -eq $cfg.environments.$en) { continue }
            $ev = $cfg.environments.$en
            $pu = Get-CredProp $ev 'pegaUrl'
            if ($pu) { $mu[$en] = $pu }
            if ($ev.PSObject.Properties['api'] -and $null -ne $ev.api) {
                $cur = $null
                if ($null -ne $ae -and $ae.PSObject.Properties[$en]) { $cur = $ae.$en }
                $h = [ordered]@{}
                if ($null -ne $cur) { foreach ($q in $cur.PSObject.Properties) { $h[$q.Name] = $q.Value } }
                foreach ($ak in @('baseUrl', 'tokenUrl', 'apim', 'tokenRequest', 'tokenScope')) {
                    $v = Get-CredProp $ev.api $ak
                    if ($ak -eq 'apim') {
                        if ($ev.api.PSObject.Properties['apim'] -and $null -ne $ev.api.apim) { $h['apim'] = [bool]$ev.api.apim }
                    } elseif ($v) { $h[$ak] = $v }
                }
                if ($h.Contains('baseUrl') -and $h['baseUrl'] -and -not $h['suggestBaseUrl']) { $h['suggestBaseUrl'] = $h['baseUrl'] }
                if ($h.Count) {
                    if ($null -eq $ae) { $ae = [pscustomobject]@{} }
                    $ae | Add-Member -NotePropertyName $en -NotePropertyValue ([pscustomobject]$h) -Force
                }
            }
        }
        if ($mu.Count) { $cfg['pegaUrls'] = [pscustomobject]$mu }
        if ($null -ne $ae) { $cfg['apiEnvs'] = $ae }
    }
    if ($cfg.Contains('versionOne') -and $null -ne $cfg.versionOne) {
        $vb = Get-CredProp $cfg.versionOne 'baseUrl'
        if ($vb -and -not [string]$cfg['v1BaseUrl']) { $cfg['v1BaseUrl'] = $vb }
    }
    if ($cfg.Contains('dynatrace') -and $null -ne $cfg.dynatrace) {
        $map = @{ tenantUrl = 'dtBaseUrl'; environmentName = 'dtEnvironmentName'; accountUuid = 'dtAccountUuid'; segmentName = 'dtSegmentName'; segmentId = 'dtSegmentId'; segmentVariable = 'dtSegmentVariable'; segmentValue = 'dtSegmentValue' }
        foreach ($k in $map.Keys) {
            $v = Get-CredProp $cfg.dynatrace $k
            if ($v -and -not [string]$cfg[$map[$k]]) { $cfg[$map[$k]] = $v }
        }
    }
    # Older copied config.json may still have a retired placeholder in pegaHost / devStudioUrl; drop those.
    # Shared and localOverrides environments.*.pegaUrl / pegaUrls entries are kept (including the real L1 host from KB-01).
    foreach ($n in @('pegaHost', 'devStudioUrl', 'pegaPortalUrl')) { if ([string]$cfg[$n] -and (Test-RetiredPegaHost (Get-UrlHost ([string]$cfg[$n])))) { $cfg[$n] = '' } }
    $ah = @(@($cfg.allowedHosts) | Where-Object { $_ -and -not (Test-RetiredPegaHost ([string]$_)) })
    if ($cfg.pegaUrls) {
        foreach ($pp in $cfg.pegaUrls.PSObject.Properties) { $h = Get-UrlHost ([string]$pp.Value); if ($h -and -not (Test-HostInList $h $ah)) { $ah += $h } }
        $de = [string]$cfg.pegaEnv; if (-not $de -or -not $cfg.pegaUrls.PSObject.Properties[$de]) { $de = @($cfg.pegaUrls.PSObject.Properties | ForEach-Object { $_.Name } | Sort-Object | Select-Object -First 1)[0] }
        if ($de) {
            $du = [string]$cfg.pegaUrls.$de
            if (-not [string]$cfg.devStudioUrl) { $cfg.devStudioUrl = $du }
            if (-not [string]$cfg.pegaHost) { try { $cfg.pegaHost = ([uri]$du).Authority } catch { } }
            $cfg.pegaEnv = $de
        }
    }
    # 1.1.27: kit-default L1/L3/L4/L6 CEBS API hosts (and token URL hosts) are known non-Prod and pre-allowed.
    foreach ($h in @(Get-CebsTestApiHosts $cfg)) {
        if ($h -and -not (Test-IsDeniedProdHost $h $cfg.prodHostPatterns) -and -not (Test-HostInList $h $ah)) { $ah += $h }
    }
    $cfg.allowedHosts = $ah
    if ($ignored.Count -and -not $script:KitUrlWarnShown) {
        $script:KitUrlWarnShown = $true
        Write-Warning $script:KitUrlIgnoreNote
    }
    return $cfg
}
function Test-RetiredPegaHost([string]$h) {
    if (-not $h) { return $false }
    $h = ($h -replace ':\d+$', '').Trim().ToLowerInvariant()
    return ((Get-Sha $h) -eq $script:RetiredPegaHostSha)
}

# ---- 1.1.33: per-env Pega URLs come from config\environments.json (shared). localOverrides is a personal test only. ----
$script:PegaEnvNames = @('L1', 'L2', 'L3', 'L4', 'L5', 'L6')
function Get-PegaEnvUrl([string]$envName) {
    $c = Get-KitConfig
    if ($c.pegaUrls -and $envName -and $c.pegaUrls.PSObject.Properties[$envName]) { return ([string]$c.pegaUrls.$envName) }
    return ''
}
function Test-PegaUrlText([string]$u) {
    # '' when the URL is usable as a Pega environment URL; else why not.
    if (-not $u) { return 'empty URL' }
    if ($u -notmatch '^(?i)https?://[^\s/?#]+') { return 'not an http(s) URL' }
    if ($u -match '^(?i)https?://[^/?#]*@') { return 'user:pass@ in a URL is not allowed (credentials never go in a URL)' }
    if ($u -match '(?i)[?&](access_token|token|password|pwd|secret|apikey|api_key|code)=') { return 'the URL carries a token-like parameter' }
    $h = Get-UrlHost $u
    if ($h -notmatch '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$') { return "bad host '$h'" }
    $c = Get-KitConfig
    foreach ($p in @($c.prodHostPatterns)) { if ($p -and $h -match ('(?i)(^|[^a-z])' + [regex]::Escape([string]$p) + '([^a-z]|$)')) { return "'$h' matches a Prod host pattern - the kit never touches Prod" } }
    return ''
}
function Set-PegaEnvUrl([string]$envName, [string]$url, [switch]$MakeDefault) {
    # 1.1.33: personal test only. Writes local\config.json localOverrides.environments.<env>.pegaUrl.
    # Shared URLs live in config\environments.json (the kit owner edits and pushes).
    if ($script:PegaEnvNames -notcontains $envName) { throw "Unknown environment '$envName' (L1-L6)." }
    $url = ([string]$url).Trim()
    $why = Test-PegaUrlText $url; if ($why) { throw "REFUSED: $why." }
    $lp = Join-Kit 'local\config.json'
    $j = [ordered]@{}
    if (Test-Path -LiteralPath $lp) { $o = [System.IO.File]::ReadAllText($lp) | ConvertFrom-Json; foreach ($pp in $o.PSObject.Properties) { $j[$pp.Name] = $pp.Value } }
    $ov = [ordered]@{}
    if ($j.Contains('localOverrides') -and $j['localOverrides']) { foreach ($pp in $j['localOverrides'].PSObject.Properties) { $ov[$pp.Name] = $pp.Value } }
    $envs = [ordered]@{}
    if ($ov.Contains('environments') -and $ov['environments']) { foreach ($pp in $ov['environments'].PSObject.Properties) { $envs[$pp.Name] = $pp.Value } }
    $ent = [ordered]@{}
    if ($envs.Contains($envName) -and $envs[$envName]) { foreach ($pp in $envs[$envName].PSObject.Properties) { $ent[$pp.Name] = $pp.Value } }
    $ent['pegaUrl'] = $url
    $envs[$envName] = [pscustomobject]$ent
    $ov['environments'] = [pscustomobject]$envs
    $j['localOverrides'] = [pscustomobject]$ov
    $cur = [string](Get-KitConfig).pegaEnv
    if ($MakeDefault -or (-not ($j.Contains('pegaEnv') -and [string]$j['pegaEnv']) -and -not $cur)) { $j['pegaEnv'] = $envName }
    Write-TextFile $lp (([pscustomobject]$j) | ConvertTo-Json -Depth 8)
    return $url
}
function Read-PegaUrlDialog([string]$envName, [string]$suggest) {
    # Topmost popup asking for the env's Pega URL (not a secret; plain box). $null when there is no desktop or it was cancelled.
    # Tests (CEBS_TEST_ROOT set) answer from CEBS_TEST_PEGA_URL (empty = cancelled) instead of a window.
    if ($env:CEBS_TEST_ROOT) { if ($env:CEBS_TEST_PEGA_URL) { return [string]$env:CEBS_TEST_PEGA_URL }; return $null }
    if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) { return $null }
    try { Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop; if (-not [System.Windows.Forms.SystemInformation]::UserInteractive) { return $null } } catch { return $null }
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $f = New-Object System.Windows.Forms.Form; $f.Text = "CEBS Agent Kit - Pega URL ($envName)"; $f.TopMost = $true; $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $h = New-Object System.Windows.Forms.Label; $h.Text = "Personal override for $envName (this PC only). Prefer the non-LDAP form, e.g. https://<host>:<port>/prweb/ or .../prweb/app/<App>/. Shared URLs live in config\environments.json; the kit owner updates that file. Never Prod. No user name or password in the URL."; $h.SetBounds(14, 10, 470, 54)
    $t = New-Object System.Windows.Forms.TextBox; $t.SetBounds(14, 68, 470, 24); if ($suggest) { $t.Text = $suggest }
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = 'Save'; $ok.SetBounds(308, 104, 84, 30); $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $cn = New-Object System.Windows.Forms.Button; $cn.Text = 'Cancel'; $cn.SetBounds(400, 104, 84, 30); $cn.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $f.Controls.AddRange(@($h, $t, $ok, $cn)); $f.AcceptButton = $ok; $f.CancelButton = $cn; $f.ClientSize = New-Object System.Drawing.Size(500, 146)
    try { if ($f.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }; return $t.Text.Trim() } finally { $f.Dispose() }
}
function Get-PegaUrlAsk([string]$envName) {
    $sf = 'config\environments.json'
    if (-not (Test-Path -LiteralPath (Get-SharedEnvPath))) {
        return "ASK: $sf is missing (shared, git-tracked URLs). Restore it from git. Never copy URLs into config.json; never edit $sf locally."
    }
    if (-not $envName) {
        return "ASK: no Pega URL is set in $sf. Ask the kit owner to add the environment URL there and run /update-kit, or for a personal test add localOverrides.environments.<L?>.pegaUrl in config.json. Never guess a host."
    }
    return "ASK: no Pega URL for $envName in $sf. Ask the kit owner to add environments.$envName.pegaUrl (prefer the non-LDAP /prweb/ form; .../prweb/PRWebLDAP1/ is also accepted) and run /update-kit, or for a personal test: tools\Memory.ps1 Pega-Url -Env $envName -Url <the URL> (saves a localOverrides entry on this PC only). Never guess a host."
}
function Resolve-PegaEnvUrl([string]$envName, [switch]$NoPopup) {
    # Saved URL for the env (or the default env when -Env is empty); none -> the popup asks once and saves; '' = still unknown.
    $c = Get-KitConfig
    if (-not $envName) { $envName = [string]$c.pegaEnv }
    if (-not $envName) { return '' }
    $u = Get-PegaEnvUrl $envName; if ($u) { return $u }
    if ($NoPopup) { return '' }
    $a = Read-PegaUrlDialog $envName ''
    if (-not $a) { return '' }
    return (Set-PegaEnvUrl $envName $a)
}
function Get-PegaUrlParts([string]$u) {
    # 1.1.15: any saved env URL shape -> origin (scheme://host[:port]), context root ('/prweb'), app alias ('' when none).
    #   https://h:1 | h:1 | .../prweb | .../PRWeb/ | .../prweb/app/<A> | .../prweb/app/<A>/<hash>*/!STANDARD?x=y |
    #   .../prweb/PRServlet | .../prweb/PRWebLDAP1 | .../prweb/PRAuth/<svc> | .../prweb/app/<A>/PRWeb/app/<A> (a doubled error URL) -> same parts.
    $u = ([string]$u).Trim().Trim('"', "'", '<', '>')
    if ($u -and $u -notmatch '^(?i)[a-z][a-z0-9+.-]*://') { $u = 'https://' + $u }
    $m = [regex]::Match($u, '^(?i)(https?)://([^/?#\s]+)([^?#\s]*)')
    if (-not $m.Success) { return [pscustomobject]@{ Origin = ''; Root = ''; App = '' } }
    $origin = $m.Groups[1].Value.ToLower() + '://' + $m.Groups[2].Value.ToLower()
    $segs = @($m.Groups[3].Value -split '/' | Where-Object { $_ })
    $servlets = '^(?i)(PRServlet\w*|PRAuth|PRWebLDAP\d*|PRSOAPServlet|PRRestService|PRHTTPService|PRWebSSO|PRServletContainerAuth|PRServletCustom\w*)$'
    $ctx = 'prweb'; $app = ''
    if ($segs.Count) {
        $first = [string]$segs[0]
        if ($first -match '^(?i)prweb$') { $ctx = 'prweb' }
        elseif ($first -match '^(?i)app$' -or $first -match $servlets -or $first -match '[*!]') { $ctx = 'prweb' }
        else { $ctx = $first }
        for ($k = 0; $k -lt $segs.Count - 1; $k++) {
            if ($segs[$k] -match '^(?i)app$') { $a = [string]$segs[$k + 1]; if ($a -and $a -notmatch '[*!]' -and $a -notmatch '^(?i)default$' -and $a -notmatch $servlets) { $app = $a }; break }
        }
    }
    return [pscustomobject]@{ Origin = $origin; Root = $origin + '/' + $ctx; App = $app }
}
function Convert-ToPegaNonLdapUrl([string]$u) {
    # 1.1.32: bot login uses .../prweb/ (non-LDAP). .../prweb/PRWebLDAP1/... is company SSO (LDAP).
    # Strip the PRWebLDAP servlet segment so a saved LDAP URL can be opened for pegaLogin.
    if (-not $u) { return $u }
    return [regex]::Replace([string]$u, '(?i)/PRWebLDAP\d*', '')
}
function Get-PegaExportUrl([string]$envUrl, [string]$app, [string]$ruleList, [string]$form) {
    # 1.1.15: the ONE place the batch-export URL is built (the 1.1.0 known-working form):
    #   app     <origin>/prweb/app/<alias>/?pyActivity=%40baseclass.ExportRuleXMLBatch&RuleList=<list>   (default)
    #   servlet <origin>/prweb/PRServlet?pyActivity=%40baseclass.ExportRuleXMLBatch&RuleList=<list>     (config exportUrlForm)
    # Nothing from the saved URL's path or query is carried over, so segments are never doubled.
    $p = Get-PegaUrlParts $envUrl
    if (-not $p.Root) { return '' }
    $q = '?pyActivity=%40baseclass.ExportRuleXMLBatch&RuleList=' + [Uri]::EscapeDataString($ruleList)
    if ($form -eq 'servlet' -or -not $app) { return ($p.Root + '/PRServlet' + $q) }
    return ($p.Root + '/app/' + [Uri]::EscapeDataString($app) + '/' + $q)
}

function Get-DownloadsDir {
    if ($env:CEBS_DOWNLOADS) { return $env:CEBS_DOWNLOADS }
    $cfg = Get-KitConfig
    if ($cfg.downloadsDir) { return [Environment]::ExpandEnvironmentVariables([string]$cfg.downloadsDir) }
    return (Join-Path (Get-UserHome) 'Downloads')
}

function Resolve-ConfigPath([string]$p) {
    if (-not $p) { return $null }
    $p = [Environment]::ExpandEnvironmentVariables($p)
    if ([System.IO.Path]::IsPathRooted($p)) { return $p }
    return (Join-Kit $p)
}

function Get-MemoryRoot {
    # Shared memory (shared/, stories/, archive/) can live on OneDrive or a shared repo via config.memoryRoot.
    if ($env:CEBS_MEMORY_ROOT) { return $env:CEBS_MEMORY_ROOT }
    $cfg = Get-KitConfig
    $r = Resolve-ConfigPath ([string]$cfg.memoryRoot)
    if (-not $r) { $r = Join-Kit 'memory' }
    return $r
}

function Get-AgentMemoryRoot {
    # Personal agent memory always stays local in the kit.
    return (Join-Kit 'memory')
}

function Ensure-Dir([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { Assert-NotFlatItemPath $p; New-Item -ItemType Directory -Path $p -Force | Out-Null }
    return $p
}
function Assert-NotFlatItemPath([string]$p) {
    # 1.1.6: nothing may create a NEW top-level work\<B|D|E|S|TK|AT>-NNN folder (pre-1.1.1 flat layout). Every item lives in
    # work\<Team>\<PI>\<Kind>\<ID> (New-ItemDir / V1.ps1 To-WorkItem). Existing legacy folders stay writable until migrated.
    if (-not $p) { return }
    $wr = ''
    try { $wr = [System.IO.Path]::GetFullPath((Get-WorkRoot)).TrimEnd('\', '/') } catch { return }
    try { $full = [System.IO.Path]::GetFullPath($p) } catch { return }
    if ($full.Length -le $wr.Length + 1 -or -not $full.StartsWith($wr, [System.StringComparison]::OrdinalIgnoreCase)) { return }
    $sep = $full[$wr.Length]; if ($sep -ne '\' -and $sep -ne '/') { return }
    $first = @($full.Substring($wr.Length + 1) -split '[\\/]')[0]
    if ($first -match '^(?i)(B|D|E|S|TK|AT)-\d+$' -and -not (Test-Path -LiteralPath (Join-Path $wr $first))) {
        throw "REFUSED: would create work\$first\ (flat layout). Work items live in work\<Team>\<PI>\Stories|Defects|Features\$first - run tools\V1.ps1 To-WorkItem -Number $first first."
    }
}

function Write-TextFile([string]$path, [string]$text) {
    # Atomic: write <path>.<pid>.tmp, then replace/move it over the target (readers never see a half-written file).
    Ensure-Dir ([System.IO.Path]::GetDirectoryName($path)) | Out-Null
    $tmp = $path + '.' + $PID + '.' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.tmp'
    [System.IO.File]::WriteAllText($tmp, $text, $script:Utf8)
    for ($i = 1; $i -le 40; $i++) {
        try {
            if ([System.IO.File]::Exists($path)) { [System.IO.File]::Replace($tmp, $path, [NullString]::Value) } else { [System.IO.File]::Move($tmp, $path) }
            return
        } catch {
            if ($i -eq 40) { try { [System.IO.File]::Delete($tmp) } catch { }; throw "Cannot write ${path}: $($_.Exception.Message)" }
            Start-Sleep -Milliseconds 50
        }
    }
}

function Add-TextFile([string]$path, [string]$text) {
    Ensure-Dir ([System.IO.Path]::GetDirectoryName($path)) | Out-Null
    $lk = Lock-KitFile $path
    try { [System.IO.File]::AppendAllText($path, $text, $script:Utf8) } finally { Unlock-KitFile $lk }
}

# ---------------------------------------------------------------- file locks (shared state: pipeline.md, tasks.md, locks.md, journals)
# Exclusive <file>.lock (CreateNew + FileShare.None + DeleteOnClose). Content = pid/owner/heartbeat; a lock file older than
# config.lockStaleSec is stale (crashed holder) and is removed. Re-entrant inside one process. Always release in finally.
$script:HeldLocks = @{}
function Lock-KitFile([string]$path, [string]$owner = '') {
    $lp = [System.IO.Path]::GetFullPath($path + '.lock')
    if ($script:HeldLocks.ContainsKey($lp)) { $script:HeldLocks[$lp].n++; return $script:HeldLocks[$lp] }
    Ensure-Dir ([System.IO.Path]::GetDirectoryName($lp)) | Out-Null
    $cfg = Get-KitConfig
    $stale = [int]$cfg.lockStaleSec; if ($stale -le 0) { $stale = 60 }
    $wait = [int]$cfg.lockTimeoutSec; if ($wait -le 0) { $wait = 15 }
    $deadline = (Get-Date).AddSeconds($wait)
    while ($true) {
        try {
            $fs = New-Object System.IO.FileStream($lp, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None, 4096, [System.IO.FileOptions]::DeleteOnClose)
            $b = $script:Utf8.GetBytes("pid=$PID owner=$owner heartbeat=$([DateTime]::UtcNow.ToString('o'))")
            $fs.Write($b, 0, $b.Length); $fs.Flush()
            $h = @{ fs = $fs; path = $lp; n = 1 }
            $script:HeldLocks[$lp] = $h
            return $h
        } catch {
            try {
                if ([System.IO.File]::Exists($lp) -and ([DateTime]::UtcNow - [System.IO.File]::GetLastWriteTimeUtc($lp)).TotalSeconds -gt $stale) { [System.IO.File]::Delete($lp); continue }
                # Holder process gone (crash without cleanup): the file is readable only when nobody holds it open.
                $txt = ''; try { $txt = [System.IO.File]::ReadAllText($lp) } catch { }
                $pm = [regex]::Match($txt, 'pid=(\d+)')
                if ($pm.Success -and [int]$pm.Groups[1].Value -ne $PID -and -not (Get-Process -Id ([int]$pm.Groups[1].Value) -ErrorAction SilentlyContinue)) { [System.IO.File]::Delete($lp); continue }
            } catch { }
            if ((Get-Date) -gt $deadline) { throw "LOCKED: $([System.IO.Path]::GetFileName($path)) is busy (another agent is writing). Retry in a few seconds." }
            Start-Sleep -Milliseconds (Get-Random -Minimum 30 -Maximum 120)
        }
    }
}
function Unlock-KitFile($h) {
    if (-not $h) { return }
    $h.n--
    if ($h.n -gt 0) { return }
    $script:HeldLocks.Remove($h.path)
    try { $h.fs.Dispose() } catch { }
    try { if ([System.IO.File]::Exists($h.path)) { [System.IO.File]::Delete($h.path) } } catch { }
}
function Lock-KitFiles([string[]]$paths, [string]$owner = '') {
    # Lock several files in a fixed order (pipeline < tasks < locks < others) to avoid deadlocks.
    $rank = { param($p) $n = [System.IO.Path]::GetFileName($p); if ($n -eq 'pipeline.md') { 0 } elseif ($n -eq 'tasks.md') { 1 } elseif ($n -eq 'locks.md') { 2 } else { 3 } }
    $hs = New-Object System.Collections.Generic.List[object]
    try { foreach ($p in @($paths | Where-Object { $_ } | Sort-Object { & $rank $_ }, { $_ })) { $hs.Add((Lock-KitFile $p $owner)) } }
    catch { Unlock-KitFiles $hs; throw }
    return ,$hs
}
function Unlock-KitFiles($hs) {
    if ($null -eq $hs) { return }
    if ($hs -is [System.Collections.IList]) { for ($i = $hs.Count - 1; $i -ge 0; $i--) { Unlock-KitFile $hs[$i] } } else { Unlock-KitFile $hs }
}

# ---------------------------------------------------------------- kill switch + dry run
function Get-StopPath { return (Join-Kit 'STOP') }
function Test-Paused {
    if (Test-Path -LiteralPath (Get-StopPath)) { return $true }
    $cfg = Get-KitConfig
    return ([string]$cfg.paused -match '^(?i)(true|1)$')
}
function Assert-NotPaused {
    if (Test-Paused) {
        Write-Output 'PAUSED: a STOP file exists in the kit folder. Do nothing else; tell the user. Resume: the user deletes that file.'
        exit 9
    }
}
function Test-DryRun {
    if ($env:CEBS_DRYRUN -eq '1') { return $true }
    $cfg = Get-KitConfig
    return ([string]$cfg.dryRun -match '^(?i)(true|1)$')
}

function Read-TextFile([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    return [System.IO.File]::ReadAllText($path)
}

function Get-FileHashNorm([string]$path) {
    # SHA256 of the file with CR bytes removed, so LF (zip/Linux) and CRLF (git on Windows) copies hash the same.
    $b = [System.IO.File]::ReadAllBytes($path)
    $l1 = [System.Text.Encoding]::GetEncoding(28591)
    $b = $l1.GetBytes($l1.GetString($b).Replace("`r", ''))
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { return (([BitConverter]::ToString($sha.ComputeHash($b))) -replace '-', '').ToLowerInvariant() } finally { $sha.Dispose() }
}
function Get-RelKit([string]$full) { return ($full.Substring((Get-KitRoot).Length).TrimStart('\', '/') -replace '\\', '/') }
function Get-NowStamp { return (Get-Date).ToString('yyyy-MM-dd HH:mm zzz') }

function Get-SecretValues {
    # Values of the personal tokens in this process/user scope (never printed; used only to redact).
    $o = New-Object System.Collections.Generic.List[string]
    $apiN = @(); foreach ($bn in @('CEBS_API_CLIENT_ID', 'CEBS_API_CLIENT_SECRET')) { $apiN += $bn; foreach ($e in @('L1', 'L3', 'L4', 'L6')) { $apiN += ($bn + '_' + $e) } }
    try { $st = Read-ApiCredStore; foreach ($k in $st.Keys) { foreach ($f in @('clientId', 'clientSecret')) { if ($st[$k].PSObject.Properties[$f]) { $v = Unprotect-CredValue ([string]$st[$k].$f); if ($v -and $v.Length -ge 6 -and -not $o.Contains($v)) { $o.Add($v) } } } } } catch { }
    foreach ($n in (@('V1_TOKEN', 'DT_TOKEN', 'DT_PLATFORM_TOKEN', 'DT_CLIENT_ID', 'DT_CLIENT_SECRET', 'OCTANE_CLIENT_ID', 'OCTANE_CLIENT_SECRET', 'GH_TOKEN', 'GITHUB_TOKEN', 'GH_ENTERPRISE_TOKEN') + $apiN)) {
        foreach ($sc in @('Process', 'User')) {
            $v = $null; try { $v = [Environment]::GetEnvironmentVariable($n, $sc) } catch { }
            if ($v -and $v.Length -ge 8 -and -not $o.Contains($v)) { $o.Add($v) }
        }
        try { $v = Get-UserSecretFromFile $n; if ($v -and $v.Length -ge 6 -and -not $o.Contains($v)) { $o.Add($v) } } catch { }
    }
    try {
        $cf = Read-KitCredentials
        if ($cf -and $cf.PSObject.Properties['db'] -and $cf.db) {
            foreach ($e in @('L1', 'L2', 'L3', 'L4', 'L5', 'L6')) {
                if (-not $cf.db.PSObject.Properties[$e]) { continue }
                foreach ($f in @('password', 'user', 'connect')) {
                    $v = Get-CredProp $cf.db.$e $f
                    if ($v -and $v.Length -ge 4 -and -not $o.Contains($v)) { $o.Add($v) }
                }
            }
        }
        if ($cf -and $cf.PSObject.Properties['pegaLogin'] -and $cf.pegaLogin) {
            foreach ($f in @('password', 'username', 'user')) {
                $v = Get-CredProp $cf.pegaLogin $f
                if ($v -and $v.Length -ge 4 -and -not $o.Contains($v)) { $o.Add($v) }
            }
        }
        if ($cf -and $cf.PSObject.Properties['versionOne'] -and $cf.versionOne) {
            $v = Get-CredProp $cf.versionOne 'token'
            if ($v -and $v.Length -ge 6 -and -not $o.Contains($v)) { $o.Add($v) }
        }
    } catch { }
    try {
        foreach ($e in @('', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')) {
            $c = Get-PegaCreds $e -Exact:([bool]$e)
            if ($c.password -and $c.password.Length -ge 4 -and -not $o.Contains($c.password)) { $o.Add($c.password) }
        }
    } catch { }
    try {
        $v1s = Get-V1TokenStored
        if ($v1s.token -and $v1s.token.Length -ge 6 -and -not $o.Contains($v1s.token)) { $o.Add($v1s.token) }
    } catch { }
    return ,$o
}
function Hide-Secrets([string]$text) {
    # Redacts real token values plus generic token shapes from any text the kit prints or writes.
    if (-not $text) { return $text }
    foreach ($v in (Get-SecretValues)) { $text = $text.Replace($v, '[REDACTED]') }
    $text = [regex]::Replace($text, '(?i)\bBearer\s+[A-Za-z0-9\-._~+/=]{16,}', 'Bearer [REDACTED]')
    $text = [regex]::Replace($text, '\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|dt0[cs]\d\d\.[A-Za-z0-9._-]{16,}|eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]*)', '[REDACTED]')
    return $text
}

function Limit-Text([string]$text, [int]$maxKB, [string]$hint) {
    $text = Hide-Secrets $text
    $max = $maxKB * 1024
    if ($text.Length -le $max) { return $text }
    $cut = $text.Substring(0, $max)
    $nl = $cut.LastIndexOf("`n"); if ($nl -gt 0) { $cut = $cut.Substring(0, $nl) }
    return $cut + "`n`n[OUTPUT TRUNCATED at ~$maxKB KB. $hint]`n"
}

function Expand-ZipTo([string]$zip, [string]$dest) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Ensure-Dir $dest | Out-Null
    $za = [System.IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $root = (Resolve-Path $dest).ProviderPath
        foreach ($e in $za.Entries) {
            if (-not $e.Name) { continue }
            $target = [System.IO.Path]::GetFullPath((Join-Path $root $e.FullName))
            if (-not $target.StartsWith($root)) { continue }   # zip-slip check
            Ensure-Dir ([System.IO.Path]::GetDirectoryName($target)) | Out-Null
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($e, $target, $true)
        }
    } finally { $za.Dispose() }
    return $dest
}

function Get-Sha([string]$s) {
    $sha = [System.Security.Cryptography.SHA1]::Create()
    return ([BitConverter]::ToString($sha.ComputeHash($script:Utf8.GetBytes($s)))).Replace('-', '').Substring(0, 10)
}

$script:AiLabel = 'AI-assisted output (the agent + CEBS Agent Kit). Verify before use.'

function Get-ScopePath { return (Join-Kit 'dashboard\SCOPE.md') }

function Get-CurrentStory {
    # Current story = "- ID: <id>" line in dashboard\SCOPE.md ('' when none).
    $t = Read-TextFile (Get-ScopePath)
    $m = [regex]::Match($t, '(?m)^- ID:[ \t]*([^\r\n]*)$')
    if (-not $m.Success) { return '' }
    $id = $m.Groups[1].Value.Trim()
    if ($id -eq '' -or $id -like '(*') { return '' }
    return $id
}

function Test-StoryId([string]$id) {
    if ($id -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{1,40}$') { throw "Bad story id '$id'. Use letters, digits, . _ - (e.g. B-1234567)." }
    return $id
}

function Get-WorkRoot {
    # Work items (work\<Team>\<PI>\<Kind>\<ID>\...) - local by default; point config.workRoot (or env CEBS_WORK_ROOT) at a team share to share them.
    if ($env:CEBS_WORK_ROOT) { return $env:CEBS_WORK_ROOT }
    $cfg = Get-KitConfig
    $r = Resolve-ConfigPath ([string]$cfg.workRoot)
    if (-not $r) { $r = Join-Kit 'work' }
    return $r
}

# Sub-folders of every work item.
$script:ItemFolders = @('ac', 'architecture', 'dev', 'exports', 'reviews', 'test-cases', 'test-data', 'tracers', 'defects', 'screenshots', 'status')

# ---- 1.1.1 work layout: work\<Team>\<PI>\Features|Stories|Defects\<ID>\  (work\ stays local / git-ignored)
# work\<Team>\ exists only after the team was validated in V1 (V1.ps1 Set-Team). Folders are created ONLY for an ID the user gave.
$script:ItemKindFolders = @('Features', 'Stories', 'Defects')
function ConvertTo-SafeName([string]$s, [string]$fallback = 'Unnamed') {
    # Folder-safe name: no \ / : * ? " < > | or control chars, spaces -> '-', max 60 chars, no trailing dots.
    if ($null -eq $s) { $s = '' }
    $t = [regex]::Replace($s.Trim(), '[\x00-\x1F\\/:*?"<>|]+', '-')
    $t = [regex]::Replace($t, '\s+', '-')
    $t = [regex]::Replace($t, '-{2,}', '-').Trim('-', '.', ' ')
    if ($t.Length -gt 60) { $t = $t.Substring(0, 60).Trim('-', '.', ' ') }
    if ($t -match '^(?i)(CON|PRN|AUX|NUL|COM\d|LPT\d)$') { $t = '_' + $t }
    if (-not $t) { return $fallback }
    return $t
}
function Get-ItemKindFolder([string]$id, [string]$type) {
    if ($type -match '^(?i)(Feature|Epic)$' -or ($id -match '^(?i)E-' -and -not $type)) { return 'Features' }
    if ($type -match '^(?i)Defect$' -or ($id -match '^(?i)D-' -and -not $type)) { return 'Defects' }
    return 'Stories'
}
function ConvertTo-TeamCode([string]$c) {
    $t = ([string]$c).Trim().ToUpperInvariant()
    if ($t -notmatch '^[A-Z]{1,6}$') { throw "Team code must be 1-6 letters (e.g. PP for Pega Pioneers), got '$c'." }
    return $t
}
function ConvertTo-FolderName([string]$s, [string]$fallback = 'Unnamed') {
    # 1.1.6: display folder name (spaces allowed, e.g. 'Pega Pioneers'): no \ / : * ? " < > | or control chars, single spaces, max 60.
    if ($null -eq $s) { $s = '' }
    $t = [regex]::Replace($s.Trim(), '[\x00-\x1F\\/:*?"<>|]+', ' ')
    $t = [regex]::Replace($t, '\s+', ' ').Trim(' ', '.', '-')
    if ($t.Length -gt 60) { $t = $t.Substring(0, 60).Trim(' ', '.', '-') }
    if ($t -match '^(?i)(CON|PRN|AUX|NUL|COM\d|LPT\d)$') { $t = '_' + $t }
    if (-not $t) { return $fallback }
    return $t
}
# Words used to split an all-caps V1 team code (COM-CE-CEBS-PEGAPIONEERS -> Pega Pioneers). Longest match first.
$script:TeamWords = @('PIONEERS', 'PIONEER', 'PEGA', 'CEBS', 'TEAM', 'SQUAD', 'CREW', 'CORE', 'DATA', 'DEV', 'DEVS', 'QA', 'OPS', 'PLATFORM', 'INTEGRATION', 'INTEGRATIONS', 'BILLING', 'CLAIMS', 'CUSTOMER', 'SERVICE', 'SERVICES', 'CASE', 'CASES', 'PORTAL', 'MOBILE', 'WEB', 'API', 'APIS', 'RELEASE', 'TEST', 'TESTING', 'AUTOMATION', 'ROCKETS', 'ROCKET', 'NINJAS', 'NINJA', 'AVENGERS', 'TITANS', 'EAGLES', 'FALCONS', 'HAWKS', 'LIONS', 'TIGERS', 'WOLVES', 'PHOENIX', 'VOYAGERS', 'EXPLORERS', 'TRAILBLAZERS', 'MAVERICKS', 'WARRIORS', 'KNIGHTS', 'RANGERS', 'BUILDERS', 'MAKERS', 'STARS', 'ALPHA', 'BETA', 'GAMMA', 'DELTA', 'OMEGA', 'BLUE', 'RED', 'GREEN', 'GOLD', 'SILVER', 'FAST', 'TRACK', 'EXPRESS', 'FREIGHT', 'GROUND', 'SHIP', 'SHIPPING', 'ORDER', 'ORDERS', 'PAYMENT', 'PAYMENTS', 'RATES', 'RATING')
function Get-TeamDisplayProposal([string]$name, [string]$code) {
    # 1.1.6: proposed display name for a V1 team (the Business Lead confirms it with the user once, then Set-Team -DisplayName).
    # Strips an org prefix (COM-CE-CEBS-), splits the last part into words. PP / *PEGAPIONEERS* -> 'Pega Pioneers'.
    $n = ([string]$name).Trim()
    if ($code -match '^(?i)PP$' -or $n -match '(?i)PEGA[ _-]?PIONEERS') { return 'Pega Pioneers' }
    if (-not $n) { return '' }
    $parts = @($n -split '\s*[-_/:.]\s*' | Where-Object { $_ })
    $last = $n; if ($parts.Count) { $last = $parts[$parts.Count - 1] }
    if ($last -cmatch '[a-z]') {
        $w = [regex]::Replace($last, '([a-z])([A-Z])', '$1 $2')
    } else {
        $u = $last.ToUpperInvariant() -replace '\s+', ''
        # word break (DP): best[i] = words covering u[0..i)
        $best = @{ 0 = @() }
        for ($i = 0; $i -lt $u.Length; $i++) {
            if (-not $best.ContainsKey($i)) { continue }
            foreach ($d in $script:TeamWords) {
                $e = $i + $d.Length
                if ($e -le $u.Length -and $u.Substring($i, $d.Length) -eq $d -and -not $best.ContainsKey($e)) { $best[$e] = @($best[$i]) + @($d) }
            }
        }
        $words = @(); if ($best.ContainsKey($u.Length)) { $words = @($best[$u.Length]) }
        if ($words.Count) { $w = ($words -join ' ') } else { $w = ($last -replace '\s+', ' ') }
    }
    $ti = (Get-Culture).TextInfo
    $out = @($w -split '\s+' | Where-Object { $_ } | ForEach-Object { if ($_ -match '^(?i)(QA|API|APIS|CEBS)$') { $_.ToUpperInvariant() } else { $ti.ToTitleCase($_.ToLowerInvariant()) } }) -join ' '
    return (ConvertTo-FolderName $out 'Team')
}
function Get-UserTeam {
    # Your validated V1 team from local\user.json: @{ name; oid; folder; code; displayName; v1Folder } or $null.
    # 1.1.6: folder = teamDisplayName (spaces allowed, e.g. work\Pega Pioneers) when saved, else the V1 name made folder-safe.
    $p = Join-Kit 'local\user.json'
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { return $null }
    $pp = $j.PSObject.Properties['v1Team']
    if (-not $pp -or $null -eq $pp.Value -or -not $pp.Value.PSObject.Properties['oid'] -or -not $pp.Value.oid) { return $null }
    $nm = ''; if ($pp.Value.PSObject.Properties['name']) { $nm = [string]$pp.Value.name }
    $tc = ''; if ($j.PSObject.Properties['teamCode'] -and $j.teamCode) { $tc = [string]$j.teamCode }
    $dn = ''; if ($j.PSObject.Properties['teamDisplayName'] -and $j.teamDisplayName) { $dn = [string]$j.teamDisplayName }
    $v1f = ConvertTo-SafeName $nm 'Team'
    $f = $v1f; if ($dn) { $f = ConvertTo-FolderName $dn $v1f }
    return @{ name = $nm; oid = [string]$pp.Value.oid; folder = $f; code = $tc; displayName = $dn; v1Folder = $v1f }
}
function Merge-Folder([string]$src, [string]$dst) {
    # 1.1.6: move $src into $dst without deleting user files. Missing files move; identical files drop the duplicate;
    # different files stay in $src (warned). Empty source folders are removed. Returns @{ moved; same; conflicts[] }.
    $r = @{ moved = 0; same = 0; conflicts = (New-Object System.Collections.Generic.List[string]) }
    if (-not (Test-Path -LiteralPath $src -PathType Container)) { return $r }
    if (-not (Test-Path -LiteralPath $dst)) {
        $pd = [System.IO.Path]::GetDirectoryName($dst); if ($pd -and -not (Test-Path -LiteralPath $pd)) { New-Item -ItemType Directory -Path $pd -Force | Out-Null }
        Move-Item -LiteralPath $src -Destination $dst; $r.moved = 1; return $r
    }
    $srcFull = (Resolve-Path -LiteralPath $src).Path.TrimEnd('\', '/')
    foreach ($f in @(Get-ChildItem -LiteralPath $src -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        $relp = $f.FullName.Substring($srcFull.Length).TrimStart('\', '/')
        $t = Join-Path $dst $relp
        if (-not (Test-Path -LiteralPath $t)) {
            $td = [System.IO.Path]::GetDirectoryName($t); if (-not (Test-Path -LiteralPath $td)) { New-Item -ItemType Directory -Path $td -Force | Out-Null }
            Move-Item -LiteralPath $f.FullName -Destination $t; $r.moved++
        } elseif ((Get-Sha256 $f.FullName) -eq (Get-Sha256 $t)) {
            Remove-Item -LiteralPath $f.FullName -Force; $r.same++
        } else { $r.conflicts.Add($relp) }
    }
    foreach ($d in @(Get-ChildItem -LiteralPath $src -Recurse -Directory -Force -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending)) {
        if (-not @(Get-ChildItem -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $d.FullName -Force }
    }
    if (-not @(Get-ChildItem -LiteralPath $src -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $src -Force }
    return $r
}
function Repair-TeamFolder {
    # 1.1.6: once a teamDisplayName is saved, work\<V1-safe-name> (e.g. work\COM-CE-CEBS-PEGAPIONEERS) is merged into
    # work\<display name> (work\Pega Pioneers). Never deletes user files; conflicts stay in the old folder. Returns messages.
    $msg = New-Object System.Collections.Generic.List[string]
    $t = Get-UserTeam
    if (-not $t -or -not $t.displayName -or $t.v1Folder -eq $t.folder) { return $msg.ToArray() }
    $wr = Get-WorkRoot
    $old = Join-Path $wr $t.v1Folder; $new = Join-Path $wr $t.folder
    if (-not (Test-Path -LiteralPath $old -PathType Container)) { return $msg.ToArray() }
    # case-only rename on a case-insensitive file system
    if ($t.v1Folder -ieq $t.folder) { return $msg.ToArray() }
    $r = Merge-Folder $old $new
    if ($r.conflicts.Count) { $msg.Add("WARNING: team folder merge work\$($t.v1Folder) -> work\$($t.folder): $($r.conflicts.Count) file(s) differ and stayed in the old folder: " + ((@($r.conflicts) | Select-Object -First 5) -join ', ')) }
    else { $msg.Add("Team folder: work\$($t.v1Folder) -> work\$($t.folder)") }
    return $msg.ToArray()
}
function Get-AllItemDirs {
    # Every work item folder: nested work\<Team>\<PI>\<Kind>\<ID> plus legacy flat work\<ID> (pre-1.1.1). Objects: id, dir, team, pi, kind, legacy.
    $wr = Get-WorkRoot
    $out = New-Object System.Collections.Generic.List[object]
    if (-not (Test-Path -LiteralPath $wr)) { return @() }
    foreach ($t in @(Get-ChildItem -LiteralPath $wr -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '_*' -and $_.Name -notlike '.*' })) {
        # 1.1.6: any top-level folder named like a work item ID (work\B-123, work\D-1, work\E-1) is the legacy flat layout
        $isItem = ($t.Name -match '^(?i)(B|D|E|S)-\d+$') -or (Test-Path -LiteralPath (Join-Path $t.FullName 'README.md')) -or (Test-Path -LiteralPath (Join-Path $t.FullName 'pipeline.md'))
        if ($isItem) { $out.Add([pscustomobject]@{ id = $t.Name; dir = $t.FullName; team = ''; pi = ''; kind = ''; legacy = $true }); continue }
        foreach ($pi in @(Get-ChildItem -LiteralPath $t.FullName -Directory -ErrorAction SilentlyContinue)) {
            foreach ($kf in $script:ItemKindFolders) {
                $kd = Join-Path $pi.FullName $kf
                if (-not (Test-Path -LiteralPath $kd)) { continue }
                foreach ($d in @(Get-ChildItem -LiteralPath $kd -Directory -ErrorAction SilentlyContinue)) { $out.Add([pscustomobject]@{ id = $d.Name; dir = $d.FullName; team = $t.Name; pi = $pi.Name; kind = $kf; legacy = $false }) }
            }
        }
    }
    return $out.ToArray()
}
function Find-ItemDir([string]$id) {
    # Existing folder of a work item by ID anywhere in the layout ('' when none). Nested wins over a legacy flat folder.
    if (-not $id) { return '' }
    $wr = Get-WorkRoot
    if (-not (Test-Path -LiteralPath $wr)) { return '' }
    foreach ($t in @(Get-ChildItem -LiteralPath $wr -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '_*' -and $_.Name -notlike '.*' -and $_.Name -ne $id })) {
        foreach ($pi in @(Get-ChildItem -LiteralPath $t.FullName -Directory -ErrorAction SilentlyContinue)) {
            foreach ($kf in $script:ItemKindFolders) { $d = Join-Path (Join-Path $pi.FullName $kf) $id; if (Test-Path -LiteralPath $d -PathType Container) { return $d } }
        }
    }
    $flat = Join-Path $wr $id
    if (Test-Path -LiteralPath $flat -PathType Container) { return $flat }
    return ''
}
function Get-ItemDir([string]$id) {
    # Folder of an existing work item; for an unknown ID the (non-existing) legacy path, so Test-Path checks fail as before.
    $d = Find-ItemDir $id
    if ($d) { return $d }
    return (Join-Path (Get-WorkRoot) $id)
}
function Get-StoryDir([string]$id) { return (Get-ItemDir $id) }   # backward-compatible name
function Assert-ItemDir([string]$id) {
    $d = Find-ItemDir $id
    if (-not $d) { throw "No work item folder for $id. Folders are created only for an ID the user gives: tools\Memory.ps1 New-WorkItem -Id $id -V1 (Business Lead)." }
    return $d
}
function New-ItemDir([string]$id, [string]$type, [string]$pi) {
    # Create work\<Team>\<PI>\<Kind>\<ID> for the user's validated team. Existing items stay where they are.
    $d = Find-ItemDir $id
    if ($d) { return $d }
    $t = Get-UserTeam
    if (-not $t) { throw 'No validated V1 team yet: run tools\V1.ps1 List-Teams, let the user pick, then tools\V1.ps1 Set-Team -Oid <Team:nnnn> (creates work\<Team>\).' }
    $td = Join-Path (Get-WorkRoot) $t.folder
    if (-not (Test-Path -LiteralPath $td) -and $t.displayName) { New-Item -ItemType Directory -Path $td -Force | Out-Null }
    if (-not (Test-Path -LiteralPath $td)) { throw "work\$($t.folder)\ is missing - re-run tools\V1.ps1 Set-Team -Oid $($t.oid) to validate the team and create it." }
    return (Ensure-Dir (Get-ItemTargetDir $id $type $pi))
}
function Get-ItemTargetDir([string]$id, [string]$type, [string]$pi) {
    # 1.1.6: where an item belongs (work\<Team>\<PI>\<Kind>\<ID>) - nothing created. '' when no team is saved.
    $t = Get-UserTeam
    if (-not $t) { return '' }
    return (Join-Path (Join-Path (Join-Path (Join-Path (Get-WorkRoot) $t.folder) (ConvertTo-SafeName $pi 'NoPI')) (Get-ItemKindFolder $id $type)) $id)
}
$script:KitGeneratedRx = '^(?i)(.*[\\/])?(readme\.md|scope\.md|notes\.md|journal\.md|pipeline\.md|status\.json|phases\.(md|json)|decisions\.(md|json)|feature-context\.md|[^\\/]*template[^\\/]*|[^\\/]*\.lock|[^\\/]*\.tmp)$|^(?i)ac[\\/]'
function Test-KitOnlyFolder([string]$dir) {
    # 1.1.6: $true when every file in an item folder was written by the kit (README / SCOPE / notes / journal / pipeline /
    # status / ac\**). A folder with any user file (dev notes, exports, test cases, screenshots...) is never moved silently.
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { return $false }
    $root = (Resolve-Path -LiteralPath $dir).Path.TrimEnd('\', '/')
    foreach ($f in @(Get-ChildItem -LiteralPath $dir -Recurse -File -Force -ErrorAction SilentlyContinue)) {
        $rel = $f.FullName.Substring($root.Length).TrimStart('\', '/')
        if ($rel -notmatch $script:KitGeneratedRx) { return $false }
        if ($rel -match '^(?i)(.*[\\/])?notes\.md$') { if (@([System.IO.File]::ReadAllLines($f.FullName) | Where-Object { $_ -match '^### ' }).Count) { return $false } }
    }
    return $true
}
function Move-FlatItemFolders {
    # 1.1.6: every top-level work\<ID>\ (legacy flat layout, or written by an older / wrong writer) moves into
    # work\<Team>\<PI>\<Kind>\<ID>\. When the nested folder exists the flat one is MERGED into it (phase / pipeline state kept;
    # identical files dropped; differing files stay in the flat folder with a WARNING). Never deletes user files.
    $msg = New-Object System.Collections.Generic.List[string]
    $flat = @(Get-AllItemDirs | Where-Object { $_.legacy })
    if (-not $flat.Count) { return $msg.ToArray() }
    $t = Get-UserTeam
    $td = ''; if ($t) { $td = Join-Path (Get-WorkRoot) $t.folder }
    if (-not $t -or -not (Test-Path -LiteralPath $td)) {
        $msg.Add("WARNING: $($flat.Count) work item folder(s) are still in the old flat layout (" + ((@($flat | Select-Object -First 5 | ForEach-Object { $_.id })) -join ', ') + "). Left in place. After the team is set (V1.ps1 Set-Team) run: tools\Memory.ps1 Migrate-Work")
        return $msg.ToArray()
    }
    foreach ($f in $flat) {
        $nested = ''
        foreach ($d in @(Get-AllItemDirs | Where-Object { -not $_.legacy -and $_.id -eq $f.id })) { $nested = $d.dir; break }
        $dst = $nested
        if (-not $dst) {
            $rd = Read-TextFile (Join-Path $f.dir 'README.md')
            $pi = ''; $m = [regex]::Match($rd, '(?m)^- PI:[ \t]*(\S.*)$'); if ($m.Success) { $pi = $m.Groups[1].Value.Trim() }
            if (-not $pi) { $m = [regex]::Match($rd, '(?m)^- Sprint:[ \t]*(.*)$'); if ($m.Success) { $pi = Get-PiFromText $m.Groups[1].Value } }
            if ($pi -eq 'NoPI') { $pi = '' }
            $dst = Get-ItemTargetDir $f.id (Get-ItemType $f.id) $pi
        }
        $r = Merge-Folder $f.dir $dst
        $relDst = $dst.Substring((Get-WorkRoot).Length).TrimStart('\', '/')
        if ($r.conflicts.Count) { $msg.Add("WARNING: work\$($f.id) merged into work\$relDst but $($r.conflicts.Count) file(s) differ and stayed in work\$($f.id): " + ((@($r.conflicts) | Select-Object -First 5) -join ', ') + ' - compare and move them by hand.') }
        else { $msg.Add("work\$($f.id) -> work\$relDst") }
        Add-ItemJournal $f.id 'businesslead' 'note' "Folder moved from the flat work\$($f.id) to work\$relDst (1.1.6 layout repair)$(if ($r.conflicts.Count) { "; $($r.conflicts.Count) differing file(s) left in work\$($f.id)" })."
    }
    return $msg.ToArray()
}
function Get-PiFromText([string]$text) {
    # "CEBS - CY26 - PI.05.01" -> "CY26-PI.05"; "CY26 - PI.05" -> "CY26-PI.05"; "PI.05" / "PI 05" / "PI05" -> "PI.05"; '' when no PI token.
    # Only for V1 Planning Level (Scope.Name), sprint (Timebox.Name) or PI fields - NEVER a title ("Carryover from PI04").
    if (-not $text) { return '' }
    $m = [regex]::Match($text, '(?i)(?<![A-Za-z0-9])PI[ ._-]?(\d{1,3})(?!\d)')
    if (-not $m.Success) { return '' }
    $pi = 'PI.' + $m.Groups[1].Value
    $y = [regex]::Match($text, '(?i)(?<![A-Za-z0-9])(CY|FY)[ ._-]?(\d{2,4})(?!\d)')
    if ($y.Success) { $pi = $y.Groups[1].Value.ToUpperInvariant() + $y.Groups[2].Value + '-' + $pi }
    return $pi
}
function Resolve-PiFolderName([string]$pi, [string[]]$hints) {
    # 1.1.6: keep one folder per PI. 'PI.05' (Planning Level without a year) joins 'CY26-PI.05' when a hint (the item's sprint,
    # its parent / children) or exactly one existing PI folder of the team carries the year. Otherwise 'PI.05' stays as is.
    if (-not $pi -or $pi -notmatch '^PI\.(\d+)$') { return $pi }
    $num = $Matches[1]
    foreach ($h in @($hints)) { if ($h -and $h -match ('^(CY|FY)\d{2,4}-PI\.' + [regex]::Escape($num) + '$')) { return $h } }
    $t = Get-UserTeam
    if ($t) {
        $td = Join-Path (Get-WorkRoot) $t.folder
        if (Test-Path -LiteralPath $td) {
            $c = @(Get-ChildItem -LiteralPath $td -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match ('^(CY|FY)\d{2,4}-PI\.' + [regex]::Escape($num) + '$') })
            if ($c.Count -eq 1) { return $c[0].Name }
        }
    }
    return $pi
}

function Get-CurrentItem([string]$agent) {
    # Per chat/agent: memory\agents\<agent>\current.txt (Set-CurrentItem -Agent). Without -Agent: the dashboard view (display only).
    # Write commands never fall back to this - they need -Id/-Story.
    $k = ''; if ($agent) { $k = Resolve-AgentKey $agent }
    if ($k) { $f = Join-Path (Join-Path (Get-AgentMemoryRoot) $k) 'current.txt'; $v = (Read-TextFile $f).Trim(); return $v }
    return (Get-CurrentStory)
}
function Set-AgentCurrentItem([string]$agent, [string]$id) {
    $k = Resolve-AgentKey $agent; if (-not $k) { return }
    Write-TextFile (Join-Path (Ensure-Dir (Join-Path (Get-AgentMemoryRoot) $k)) 'current.txt') $id
}
function Test-ItemId([string]$id) { return (Test-StoryId $id) }

function Get-ItemType([string]$id) {
    $d = Get-ItemDir $id
    $t = Read-TextFile (Join-Path $d 'README.md')
    $m = [regex]::Match($t, '(?m)^- Type:[ \t]*(\S+)')
    if ($m.Success) { return $m.Groups[1].Value }
    if ($id -match '^(?i)D-') { return 'Defect' }
    if ($id -match '^(?i)E-') { return 'Feature' }
    return 'Story'
}

function Get-ItemSubDir([string]$id, [string]$sub) {
    # Folder for an agent output inside an EXISTING work item (sub-folder created on demand). Returns '' when no id is given.
    if (-not $id) { return '' }
    [void](Test-ItemId $id)
    return (Ensure-Dir (Join-Path (Assert-ItemDir $id) $sub))
}

function Test-Sensitive([string]$text) {
    # 1.1.19: no-op. Kit is FedEx test-env only (no medical/customer data); the old filter burned tokens on false refusals.
    # Kept so callers (Memory, Update-Dashboard, V1, notes) still resolve. Always empty = never refuse text.
    $why = New-Object System.Collections.Generic.List[string]
    return ,$why
}
function ConvertTo-Html([string]$s) { return [System.Net.WebUtility]::HtmlEncode($s) }

# The 8 CEBS custom agents: role key (stable; memory folder, commands) -> role (default display name).
# Role rule file: .agent/rules/role-<key>.md. Optional display names (chat/dashboard only) live in local\display-names.json.
$script:CebsAgents = [ordered]@{ 'businesslead' = 'Business Lead'; 'qa' = 'QA Lead'; 'pegadevlead' = 'Pega Dev Lead'; 'pegadev' = 'Pega Dev'; 'architect' = 'Architect'; 'defects' = 'Defects'; 'codereview' = 'Code Review'; 'testdata' = 'Test Data' }
function Add-ItemJournal([string]$id, [string]$agent, [string]$kind, [string]$text) {
    # Episodic log of one work item: work\<ID>\journal.md. Every save / check-in / export / review is logged here.
    if (-not $id) { return }
    $text = Hide-Secrets $text
    if (Test-DryRun) { $text = '[DRY RUN] ' + $text }
    $d = Find-ItemDir $id
    if (-not $d) { return }
    if (-not $agent) { $agent = 'tool' }
    $p = Join-Path $d 'journal.md'
    if (-not (Test-Path -LiteralPath $p)) { Write-TextFile $p "# Journal - $id`n<!-- Append-only activity log. ### <date> | <agent> | <kind> | $id -->`n" }
    Add-TextFile $p ("`n### $(Get-NowStamp) | $agent | $kind | $id`n" + $text.Trim() + "`n")
}

function Get-TestWindowPath { return (Join-Path (Join-Path (Join-Path (Get-WorkRoot) '_shared') 'dynatrace') 'test-window.json') }
function Save-TestWindow([string]$Env, [string]$Item = '', [string]$HostName = '', [string[]]$Correlation = @(), [string]$Start = '', [string]$End = '', [string]$Source = 'tool') {
    # 1.1.21: the last test execution window (env, item, host, correlation ids, start/end as UTC ms) for tools\Dynatrace.ps1.
    # Start/End: 'now', unix ms, or '' (Start '' keeps the saved start of the same env = a Stop; End '' = still running). Never fails the caller.
    try {
        $p = Get-TestWindowPath; $old = $null; $sMs = ''; $eMs = ''
        $nowMs = [string][DateTimeOffset]::Now.ToUnixTimeMilliseconds()
        if ($Start -eq 'now') { $sMs = $nowMs } elseif ($Start -match '^\d{10,}$') { $sMs = $Start }
        if ($End -eq 'now') { $eMs = $nowMs } elseif ($End -match '^\d{10,}$') { $eMs = $End }
        if (Test-Path -LiteralPath $p) { try { $old = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { } }
        if (-not $sMs -and $old -and (Get-JsonText $old 'env') -eq $Env) { $sMs = Get-JsonText $old 'startMs'; if (-not $Item) { $Item = Get-JsonText $old 'item' }; if (-not $HostName) { $HostName = Get-JsonText $old 'host' }; if (-not @($Correlation | Where-Object { $_ }).Count -and $old.PSObject.Properties['correlation']) { $Correlation = @($old.correlation) } }
        if (-not $sMs) { $sMs = $nowMs }
        $txt = { param($ms) if ($ms) { [DateTimeOffset]::FromUnixTimeMilliseconds([long]$ms).ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss zzz') } else { '' } }
        $o = [ordered]@{ env = $Env; item = $Item; host = $HostName; correlation = @($Correlation | Where-Object { $_ } | Select-Object -Unique); startMs = $sMs; endMs = $eMs; startText = (& $txt $sMs); endText = (& $txt $eMs); source = $Source }
        Write-TextFile $p (([pscustomobject]$o) | ConvertTo-Json -Depth 4)
    } catch { }
}
function Read-TestWindow {
    $p = Get-TestWindowPath
    if (-not (Test-Path -LiteralPath $p)) { return $null }
    try { return ([System.IO.File]::ReadAllText($p) | ConvertFrom-Json) } catch { return $null }
}

function Get-UrlHost([string]$u) {
    # 'https://h:1/x' / 'h:1' / 'h' -> 'h' (lower case). '' when there is no host.
    if (-not $u) { return '' }
    $u = $u.Trim()
    if ($u -match '^(?i)(about|file|data|blob|chrome|edge):') { return '' }
    $m = [regex]::Match($u, '^(?i)(?:[a-z][a-z0-9+.-]*://)?(?:[^@/\s]*@)?(\[[^\]]+\]|[^:/?#\s]+)')
    if (-not $m.Success) { return '' }
    return $m.Groups[1].Value.Trim('[', ']').ToLowerInvariant()
}
function Test-HostInList([string]$h, $list) {
    foreach ($p in @($list)) { if ($p -and $h -like ([string]$p).ToLowerInvariant()) { return $true } }
    return $false
}
function Test-IsDeniedProdHost([string]$h, $patterns) {
    # $true when this host is Production and must stay blocked. Bare custsvc.fedex.com (no Ln) is always Prod.
    if (-not $h) { return $false }
    $h = ($h -replace ':\d+$', '').Trim().ToLowerInvariant()
    if ($h -eq 'custsvc.fedex.com') { return $true }
    foreach ($p in @($patterns)) {
        if ($p -and $h -match ('(?i)(^|[^a-z])' + [regex]::Escape([string]$p) + '([^a-z]|$)')) { return $true }
    }
    return $false
}
function Get-CebsTestApiHosts($cfg) {
    # Known non-Prod CEBS case-API hosts. Kit defaults cover L3, L4 and L6 (L1 has no kit-default API URL).
    # Also include any L1/L3/L4/L6 API base or token URL already in config.
    $hosts = @('custsvcl3.gtest.fedex.com', 'custsvcl4.gtest.fedex.com', 'custsvcl6.g.fedex.com')
    if ($null -eq $cfg) { return $hosts }
    foreach ($en in @('L1', 'L3', 'L4', 'L6')) {
        $urls = @()
        if ($cfg.Contains('apiEnvs') -and $null -ne $cfg.apiEnvs -and $cfg.apiEnvs.PSObject.Properties[$en]) {
            $e = $cfg.apiEnvs.$en
            if ($null -ne $e) {
                foreach ($k in @('baseUrl', 'tokenUrl', 'suggestBaseUrl')) {
                    if ($e.PSObject.Properties[$k] -and [string]$e.$k) { $urls += [string]$e.$k }
                }
            }
        }
        if ($cfg.Contains('environments') -and $null -ne $cfg.environments -and $cfg.environments.PSObject.Properties[$en] -and $null -ne $cfg.environments.$en) {
            $ev = $cfg.environments.$en
            if ($ev.PSObject.Properties['api'] -and $null -ne $ev.api) {
                foreach ($k in @('baseUrl', 'tokenUrl')) {
                    if ($ev.api.PSObject.Properties[$k] -and [string]$ev.api.$k) { $urls += [string]$ev.api.$k }
                }
            }
        }
        foreach ($u in $urls) {
            $uh = Get-UrlHost $u
            if ($uh) { $hosts += $uh }
        }
    }
    return $hosts
}
function Test-AllowedHost([string]$u, [switch]$Web) {
    # HARD STOP: the kit only talks to hosts on config.allowedHosts (Pega test/dev) - plus webAllowedHosts / the V1 + DT
    # hosts for browser/fetch with -Web. Anything else (Prod or unknown) is refused. prodHostPatterns is an extra deny list.
    # 1.1.27: kit-default L1/L3/L4/L6 CEBS API hosts are known non-Prod and pre-allowed (also merged into allowedHosts in Get-KitConfig).
    # 1.1.32: this is a host check, so both Pega URL forms on an allowed host (.../prweb/ and .../prweb/PRWebLDAP1/) are accepted.
    # 1.1.33: allowedHosts and prodHostPatterns come from config\environments.json (plus hosts derived from those URLs, and localOverrides).
    $h = Get-UrlHost $u
    if (-not $h) { return $true }
    $cfg = Get-KitConfig
    if (Test-IsDeniedProdHost $h $cfg.prodHostPatterns) { return $false }
    if (Test-HostInList $h $cfg.allowedHosts) { return $true }
    if (Test-HostInList $h (Get-CebsTestApiHosts $cfg)) { return $true }
    if ($Web) {
        $oc = ''; if ($cfg.Contains('octane') -and $cfg.octane -and $cfg.octane.PSObject.Properties['baseUrl']) { $oc = Get-UrlHost ([string]$cfg.octane.baseUrl) }
        $extra = @($cfg.webAllowedHosts) + @((Get-UrlHost ([string]$cfg.v1BaseUrl)), (Get-UrlHost ([string]$cfg.dtBaseUrl)), $oc)
        if (Test-HostInList $h $extra) { return $true }
    }
    return $false
}
function Test-ProdHost([string]$h) { return (-not (Test-AllowedHost $h)) }   # kept for older callers: "not allowed" = treat as Prod
function Assert-NotProd([string]$h) {
    if (-not (Test-AllowedHost $h)) { throw "REFUSED: '$(Get-UrlHost $h)' is not on config.allowedHosts (Pega dev/test only). The CEBS Agent Kit never touches Prod or unknown hosts." }
}
function Assert-AllowedHost([string]$u, [switch]$Web) {
    if (-not (Test-AllowedHost $u -Web:$Web)) { throw "REFUSED: '$(Get-UrlHost $u)' is not on config.allowedHosts / webAllowedHosts." }
}
function Get-LocksPath { return (Join-Path (Join-Path (Get-MemoryRoot) 'shared') 'locks.md') }

# ---------------------------------------------------------------- rule locks + dev task board
function Norm-RuleKey([string]$r) { return (($r.Trim() -replace '\s*\|\s*', '|').ToLowerInvariant()) }
function Test-RuleOverlap([string]$a, [string]$b) {
    # Same rule? Compare Name|RuleClass, and Class unless either side is '*'. RuleSet/Version are ignored.
    $x = (Norm-RuleKey $a).Split('|'); $y = (Norm-RuleKey $b).Split('|')
    if ($x.Count -lt 3 -or $y.Count -lt 3) { return ((Norm-RuleKey $a) -eq (Norm-RuleKey $b)) }
    if ($x[1] -ne $y[1] -or $x[2] -ne $y[2]) { return $false }
    return ($x[0] -eq '*' -or $y[0] -eq '*' -or $x[0] -eq $y[0])
}
function Read-Locks([switch]$Live) {
    # -Live drops locks older than config.lockTtlHours (abandoned chats). Pega checkout stays the real rule lock.
    $o = New-Object System.Collections.Generic.List[object]
    $ttl = [double](Get-KitConfig).lockTtlHours
    foreach ($l in ((Read-TextFile (Get-LocksPath)) -split "`r?`n")) {
        $m = [regex]::Match($l, '^- (\S+) \| (\S+) \| (\S+) \| (\S+) \| (.+)$')
        if (-not $m.Success) { continue }
        $w = $m.Groups[5].Value.Trim()
        $exp = $false; $d = [DateTimeOffset]::MinValue
        if ($ttl -gt 0 -and [DateTimeOffset]::TryParseExact($w, 'yyyy-MM-dd HH:mm zzz', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { $exp = (([DateTimeOffset]::Now - $d).TotalHours -gt $ttl) }
        if ($Live -and $exp) { continue }
        $o.Add([pscustomobject]@{ rule = $m.Groups[1].Value; agent = $m.Groups[2].Value; item = $m.Groups[3].Value; task = $m.Groups[4].Value; when = $w; expired = $exp })
    }
    return ,$o
}
function Write-Locks($locks) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("# Rule locks (shared)`n<!-- One line per rule being edited: - Class|Name|RuleClass | agent | item | task | since. Managed by tools\Memory.ps1 Lock-Rule / Unlock-Rule / Claim-Task / Set-Task.`n     Check BEFORE checking out a rule. Never edit a rule another agent holds. Stale lock? Ask the user before Unlock-Rule -Force. -->`n")
    foreach ($k in $locks) { [void]$sb.Append("- $($k.rule) | $($k.agent) | $($k.item) | $($k.task) | $($k.when)`n") }
    Write-TextFile (Get-LocksPath) $sb.ToString()
}
function Get-TasksPath([string]$id) { return (Join-Path (Join-Path (Get-ItemDir $id) 'dev') 'tasks.md') }
function Read-Tasks([string]$id) {
    $o = New-Object System.Collections.Generic.List[object]
    $cur = $null
    foreach ($l in ((Read-TextFile (Get-TasksPath $id)) -split "`r?`n")) {
        $m = [regex]::Match($l, '^## (T\d+):\s*(.*)$')
        if ($m.Success) { $cur = [pscustomobject]@{ id = $m.Groups[1].Value; title = $m.Groups[2].Value.Trim(); rules = @(); est = 0.0; owner = ''; status = 'todo'; depends = @(); updated = ''; notes = '' }; $o.Add($cur); continue }
        if ($null -eq $cur) { continue }
        $f = [regex]::Match($l, '^- (Rules|Estimate|Owner|Status|Depends|Updated|Notes):[ \t]*(.*)$')
        if (-not $f.Success) { continue }
        $v = $f.Groups[2].Value.Trim()
        switch ($f.Groups[1].Value) {
            'Rules' { $cur.rules = @($v.Split(';') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -ne '-' }) }
            'Estimate' { $d = 0.0; [void][double]::TryParse(($v -replace '[^\d.]', ''), [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$d); $cur.est = $d }
            'Owner' { if ($v -ne '-') { $cur.owner = $v } }
            'Status' { $cur.status = $v.ToLowerInvariant() }
            'Depends' { $cur.depends = @($v.Split(',;'.ToCharArray()) | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^T\d+$' }) }
            'Updated' { $cur.updated = $v }
            'Notes' { $cur.notes = $v }
        }
    }
    return ,$o
}
function Write-Tasks([string]$id, $tasks) {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("# Dev task board - $id`n<!-- Shared by Pega Dev Lead and Pega Dev. Managed by tools\Memory.ps1 Add-Task / Assign-Tasks / Claim-Task / Set-Task.`n     Status: todo | claimed | in-progress | done. One rule belongs to ONE task only. Finish a task -> Claim-Task the next one (no idling). -->`n")
    foreach ($t in $tasks) {
        $ow = $t.owner; if (-not $ow) { $ow = '-' }
        $dp = '-'; if (@($t.depends).Count) { $dp = (@($t.depends) -join ', ') }
        $rl = '-'; if (@($t.rules).Count) { $rl = (@($t.rules) -join '; ') }
        [void]$sb.Append("`n## $($t.id): $($t.title)`n- Rules: $rl`n- Estimate: $($t.est)h`n- Owner: $ow`n- Status: $($t.status)`n- Depends: $dp`n- Updated: $($t.updated)`n")
        if ($t.notes) { [void]$sb.Append("- Notes: $($t.notes)`n") }
    }
    Write-TextFile (Get-TasksPath $id) $sb.ToString()
}
$script:DevAgents = @('pegadevlead', 'pegadev')
$script:AgentAlias = @{ 'ba' = 'businesslead'; 'bl' = 'businesslead'; 'business' = 'businesslead'; 'lead' = 'businesslead'; 'dev' = 'pegadev'; 'developer' = 'pegadev'; 'pega' = 'pegadev'; 'arch' = 'architect'; 'defect' = 'defects'; 'triage' = 'defects'; 'review' = 'codereview'; 'reviewer' = 'codereview'; 'cr' = 'codereview'; 'data' = 'testdata'; 'td' = 'testdata'; 'devlead' = 'pegadevlead'; 'leaddev' = 'pegadevlead'; 'techlead' = 'pegadevlead'; 'pdl' = 'pegadevlead'; 'lead2' = 'pegadevlead' }
function Resolve-AgentKey([string]$a) {
    # 'pegadev' / 'Pega Dev' / 'dev' / chosen name / old 'Pega Dev' -> 'pegadev'. Returns $null when unknown.
    if (-not $a) { return $null }
    $k = ($a.ToLowerInvariant() -replace '^cebs[-_ ]?', '') -replace '[-_ ]', ''
    if ($script:AgentAlias.ContainsKey($k)) { $k = $script:AgentAlias[$k] }
    if ($script:CebsAgents.Contains($k)) { return $k }
    foreach ($ck in $script:CebsAgents.Keys) {
        $r = ($script:CebsAgents[$ck].ToLowerInvariant() -replace '[-_ ]', '')
        if ($k -eq $r) { return $ck }
        $cn = Get-AgentChosenName $ck
        if ($cn -and ($a.Trim() -ieq $cn -or $a.Trim() -ieq (Get-AgentRoleName $ck))) { return $ck }
    }
    return $null
}


# ---------- KB map (kb\kb-map.json): primary docs per agent ----------
function Get-Sha256([string]$path) {
    # lowercase hex SHA-256 of a file (no Get-FileHash dependency)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $fs = [System.IO.File]::OpenRead($path)
    try { $h = $sha.ComputeHash($fs) } finally { $fs.Dispose(); $sha.Dispose() }
    return (($h | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Get-KbTitles([string]$kbDir) {
    # base name -> title from kb\manifest.json (empty when no manifest)
    $t = @{}
    if (-not $kbDir) { $kbDir = Join-Kit 'kb' }
    $mp = Join-Path $kbDir 'manifest.json'
    if (-not (Test-Path -LiteralPath $mp)) { return $t }
    try { foreach ($d in @(([System.IO.File]::ReadAllText($mp) | ConvertFrom-Json).docs)) { if ($d -and $d.out) { $t[[string]$d.out] = [pscustomobject]@{ title = [string]$d.title; pages = [int]$d.pages; file = [string]$d.file } } } } catch {}
    return $t
}

function Get-KbDocsForAgent([string]$agent, [string]$kbDir) {
    if (-not $kbDir) { $kbDir = Join-Kit 'kb' }
    $k = Resolve-AgentKey $agent
    if (-not $k) { throw "Unknown agent '$agent'. Known: $(@($script:CebsAgents.Keys) -join ', ')" }
    $mp = Join-Path $kbDir 'kb-map.json'
    if (-not (Test-Path -LiteralPath $mp)) { $mp = Join-Kit 'kb\kb-map.json' }
    if (-not (Test-Path -LiteralPath $mp)) { return ,@() }
    $m = (Read-TextFile $mp) | ConvertFrom-Json
    $d = @()
    foreach ($x in @($m.shared)) { $d += [string]$x }
    if ($m.agents.PSObject.Properties.Name -contains $k) { foreach ($x in @($m.agents.$k)) { $d += [string]$x } }
    return ,@($d | Select-Object -Unique)
}


# ---------- Agent names (ship unnamed; each user's install may name them) ----------
# 1.1.16: nicknames are DISPLAY-ONLY (chat + dashboard): local\display-names.json { "qa": { "name": "Sam", "emoji": "" }, ... }
# (git-ignored). Role files keep the role name - nothing is rewritten.
function Get-AgentNamesPath { return (Join-Kit 'local\display-names.json') }
function Get-LegacyAgentNamesPath { return (Join-Kit 'local\agent-names.json') }
function Get-AgentNameMap {
    $m = @{}
    $p = Get-AgentNamesPath
    if (-not (Test-Path -LiteralPath $p)) { $p = Get-LegacyAgentNamesPath }
    if (-not (Test-Path -LiteralPath $p)) { return $m }
    try { $j = (Read-TextFile $p) | ConvertFrom-Json } catch { return $m }
    foreach ($pp in @($j.PSObject.Properties)) {
        if (-not $script:CebsAgents.Contains($pp.Name)) { continue }
        $v = $pp.Value; $n = ''; $e = ''
        if ($v -is [string]) { $n = $v } else { if ($v.PSObject.Properties['name']) { $n = [string]$v.name }; if ($v.PSObject.Properties['emoji']) { $e = [string]$v.emoji } }
        if ($n) { $m[$pp.Name] = @{ name = $n; emoji = $e } }
    }
    return $m
}
function Get-AgentRole([string]$k) { if ($script:CebsAgents.Contains($k)) { return $script:CebsAgents[$k] }; return $k }
function Get-AgentChosenName([string]$k) { $m = Get-AgentNameMap; if ($m.ContainsKey($k)) { return $m[$k].name }; return '' }
function Get-AgentRoleName([string]$k) {
    # The role name (nicknames are display-only).
    return (Get-AgentRole $k)
}
function Get-AgentLabel([string]$k) {
    # For chat, notes and the dashboard: "Sam (QA Lead)" when named, else "QA Lead".
    $k2 = Resolve-AgentKey $k; if (-not $k2) { return $k }
    $n = Get-AgentChosenName $k2; if ($n) { return "$n ($(Get-AgentRole $k2))" }
    return (Get-AgentRole $k2)
}
function Get-AgentEmoji([string]$k) { $k = Resolve-AgentKey $k; if (-not $k) { return '' }; $m = Get-AgentNameMap; if ($m.ContainsKey($k)) { return [string]$m[$k].emoji }; return '' }
function Get-AgentEmojiHtml([string]$k) {
    $e = Get-AgentEmoji $k; if (-not $e) { return '' }
    $o = ''; for ($i = 0; $i -lt $e.Length; $i++) { $c = [int]$e[$i]; if ([char]::IsHighSurrogate($e[$i]) -and $i + 1 -lt $e.Length) { $c = [char]::ConvertToUtf32($e[$i], $e[$i + 1]); $i++ }; $o += ('&#x{0:X};' -f $c) }
    return $o
}
function Get-AgentSignature([string]$k) {
    # e.g. "-- Sam (QA Lead)" or "-- QA Lead" - appended to memory entries and inbox notes
    $k2 = Resolve-AgentKey $k; if (-not $k2) { return '' }
    $e = Get-AgentEmoji $k2; return ('-- ' + $(if ($e) { $e + ' ' } else { '' }) + (Get-AgentLabel $k2))
}

# ---------------------------------------------------------------- phase tracker (stories / defects only; features are group headers)
# <item>\status.json: V1 info -> Analyzed (Business, QA test cases, Architect spec) -> Dev started -> Dev complete (incl. code
# review) -> Test data (spec after dev + deploy) -> Testing started -> Testing complete -> Merged -> Deployed.
# Pipeline stages tick them; merged/deployed only with the user's OK.
$script:PhaseList = [ordered]@{
    'v1info' = 'V1 info retrieved'; 'analyzed' = 'Analyzed'; 'analyzed.business' = 'Analyzed: Business'; 'analyzed.qacases' = 'Analyzed: QA test cases'
    'analyzed.archspec' = 'Analyzed: Architect spec'; 'devstarted' = 'Development started'
    'devcomplete' = 'Development complete (code review passed)'; 'testdata' = 'Test data spec ready (after dev + deploy)'; 'teststarted' = 'Testing started'; 'testcomplete' = 'Testing complete'; 'merged' = 'Merged'; 'deployed' = 'Deployed'
}
$script:PhaseMain = @('v1info', 'analyzed', 'devstarted', 'devcomplete', 'testdata', 'teststarted', 'testcomplete', 'merged', 'deployed')
$script:PhaseShort = @{ 'v1info' = 'V1'; 'analyzed' = 'Analyzed'; 'devstarted' = 'Dev start'; 'devcomplete' = 'Dev done'; 'testdata' = 'Test data'; 'teststarted' = 'Test start'; 'testcomplete' = 'Test done'; 'merged' = 'Merged'; 'deployed' = 'Deployed' }
$script:PhaseUserOnly = @('merged', 'deployed')
function ConvertTo-PhaseStatus([string]$s) {
    $t = ($s -replace '[\s_]+', '-').Trim().ToLowerInvariant()
    switch -regex ($t) {
        '^(not-?started|todo|-|)$' { return 'not-started' }
        '^(in-?progress|running|started|failed)$' { return 'in-progress' }
        '^(done|complete|completed|pass|passed|skipped|ok)$' { return 'done' }
        '^(blocked)$' { return 'blocked' }
    }
    throw "Unknown phase status '$s'. Use: not-started | in-progress | done | blocked."
}
function Test-PhaseItem([string]$id) { return ((Get-ItemType $id) -ne 'Feature') }
function Read-ItemPhases([string]$id) {
    # ordered key -> @{ status; updated; agent; note } (missing keys = not-started)
    $ph = [ordered]@{}
    foreach ($k in $script:PhaseList.Keys) { $ph[$k] = [ordered]@{ status = 'not-started'; updated = ''; agent = ''; note = '' } }
    $d = Find-ItemDir $id
    if (-not $d) { return $ph }
    $p = Join-Path $d 'status.json'
    if (-not (Test-Path -LiteralPath $p)) { return $ph }
    try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { return $ph }
    if ($j.PSObject.Properties['phases']) {
        foreach ($x in @($j.phases)) {
            $k = [string]$x.key
            if (-not $ph.Contains($k)) { continue }
            foreach ($f in @('status', 'updated', 'agent', 'note')) { if ($x.PSObject.Properties[$f] -and $null -ne $x.$f) { $ph[$k][$f] = [string]$x.$f } }
        }
    }
    return $ph
}
function Update-AnalyzedRollup($ph) {
    $subs = @($ph.Keys | Where-Object { $_ -like 'analyzed.*' } | ForEach-Object { $ph[$_].status })
    $st = 'not-started'
    if (@($subs | Where-Object { $_ -eq 'blocked' }).Count) { $st = 'blocked' }
    elseif (@($subs | Where-Object { $_ -eq 'done' }).Count -eq $subs.Count) { $st = 'done' }
    elseif (@($subs | Where-Object { $_ -ne 'not-started' }).Count) { $st = 'in-progress' }
    $nt = ((@($ph.Keys | Where-Object { $_ -like 'analyzed.*' } | ForEach-Object { ($_ -replace '^analyzed\.', '') + '=' + $ph[$_].status })) -join ', ')
    if ($ph['analyzed'].status -ne $st -or $ph['analyzed'].note -ne $nt) { $ph['analyzed'].status = $st; $ph['analyzed'].updated = (Get-Date).ToString('yyyy-MM-dd HH:mm'); $ph['analyzed'].note = $nt }
}
function Write-ItemPhaseView([string]$id, $ph) {
    # dashboard\items\<ID>.md - per-item phase view (local, regenerated on every change).
    $d = Find-ItemDir $id
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("# Phases - $id`n<!-- Generated from the item's status.json by the kit tools. Do not edit; use tools\Pipeline.ps1 Phase. -->`n`n")
    if ($d) { [void]$sb.Append("Folder: ``$d```n`n") }
    [void]$sb.Append("| Phase | Status | Updated | Agent | Note |`n|---|---|---|---|---|`n")
    foreach ($k in $ph.Keys) {
        $lbl = $script:PhaseList[$k]; if ($k -like 'analyzed.*') { $lbl = '&nbsp;&nbsp;- ' + ($lbl -replace '^Analyzed: ', '') }
        $mk = @{ 'done' = '[x]'; 'in-progress' = '[~]'; 'blocked' = '[!]'; 'not-started' = '[ ]' }[$ph[$k].status]
        [void]$sb.Append("| $lbl | $mk $($ph[$k].status) | $($ph[$k].updated) | $($ph[$k].agent) | $(([string]$ph[$k].note) -replace '\|', '/' -replace '\s+', ' ') |`n")
    }
    $dec = Read-ItemDecisions $id
    [void]$sb.Append("`n## Decisions (confirmed by the user; plan / build cannot start without the required ones)`n`n| Decision | Value | Set | By | Note |`n|---|---|---|---|---|`n")
    foreach ($k in $script:DecisionKeys.Keys) { $v = $dec[$k].value; if (-not $v) { $v = $(if ($script:DecisionRequired -contains $k) { '**MISSING (required)**' } else { '(not set)' }) }; [void]$sb.Append("| $($script:DecisionKeys[$k]) | $v | $($dec[$k].updated) | $($dec[$k].by) | $(([string]$dec[$k].note) -replace '\|', '/') |`n") }
    [void]$sb.Append("`nSet with ``tools\Pipeline.ps1 Set -Id $id -RulesetVersion 03-59 -TargetRelease <yyyy-MM-dd> [-ManualSteps yes|no]`` (feature RSV = major-minor for all rulesets, e.g. 03-59; the exact version is resolved at code review).`n")
    $bp = Get-ItemBreakpoint $id; if ($bp) { [void]$sb.Append("`n**Paused** (breakpoint): $bp`n") }
    [void]$sb.Append("`n## PPM checklist`n`n| Folder | What | Needed for | Status |`n|---|---|---|---|`n")
    foreach ($r in @(Get-PpmStatus $id)) { $mk = '[ ] missing'; if ($r.ok) { $mk = "[x] $($r.files) file(s)" } elseif ($r.need -like 'n/a*') { $mk = '- n/a' }; [void]$sb.Append("| $($r.key -replace '\\', '/') | $($r.label) | $($r.need) | $mk |`n") }
    [void]$sb.Append("`nMerged needs PPM/CodeReview (human review, uploaded by a person) + PPM/TestCases; Deployed (L6) needs PPM/L6-Attestation; flagged manual steps need a doc in ManualSteps.`n")
    Write-TextFile (Join-Path (Ensure-Dir (Join-Kit 'dashboard\items')) ($id + '.md')) $sb.ToString()
}
function Set-ItemPhase {
    # -Auto: from a pipeline stage / tool - never moves a done phase back and never ticks merged/deployed.
    param([string]$Id, [string]$Key, [string]$Status = 'done', [string]$Agent = '', [string]$Note = '', [switch]$Auto)
    if (-not (Test-PhaseItem $Id)) { if ($Auto) { return }; throw "$Id is a feature - phases are tracked on its stories/defects only." }
    $Key = $Key.Trim().ToLowerInvariant()
    if (-not $script:PhaseList.Contains($Key)) { throw "Unknown phase '$Key'. Phases: $((@($script:PhaseList.Keys)) -join ', ')" }
    if ($Auto -and $script:PhaseUserOnly -contains $Key) { return }
    $d = Find-ItemDir $Id
    if (-not $d) { if ($Auto) { return }; throw "No work item folder for $Id." }
    $st = ConvertTo-PhaseStatus $Status
    if ($Key -eq 'devstarted' -and $st -ne 'not-started') { $md = @(Get-MissingDecisions $Id); if ($md.Count) { if ($Auto) { return }; throw "Development cannot start for ${Id}: decision(s) missing: $($md -join ', '). Ask the user for the feature RSV only if none is given and none can be derived from the feature, then tools\Pipeline.ps1 Set -Id $Id -RulesetVersion 03-59 -TargetRelease .." } }
    if ($script:PhaseUserOnly -contains $Key -and $st -eq 'done') { $gp = @(Get-PpmGateProblems $Id $Key); if ($gp.Count) { throw "REFUSED: '$Key' needs PPM evidence: $($gp -join '; ')." } }
    $p = Join-Path $d 'status.json'
    $lk = Lock-KitFiles @($p) $(if ($Agent) { $Agent } else { 'phase' })
    try {
        $ph = Read-ItemPhases $Id
        $keys = @($Key); if ($Key -eq 'analyzed') { $keys = @($ph.Keys | Where-Object { $_ -like 'analyzed.*' }) }
        $changed = @()
        foreach ($k in $keys) {
            $o = $ph[$k]
            if ($Auto -and $o.status -eq 'done' -and $st -ne 'blocked') { continue }
            if ($Auto -and $o.status -eq 'done' -and $st -eq 'blocked') { continue }
            if ($o.status -eq $st -and (-not $Note -or $o.note -eq $Note)) { continue }
            $o.status = $st; $o.updated = (Get-Date).ToString('yyyy-MM-dd HH:mm'); if ($Agent) { $o.agent = $Agent }; if ($Note) { $o.note = (Hide-Secrets $Note) }
            $changed += $k
        }
        if (-not $changed.Count) { return }
        Update-AnalyzedRollup $ph
        Write-ItemStatusFile $Id $ph (Read-ItemDecisions $Id)
    } finally { Unlock-KitFiles $lk }
    Add-ItemJournal $Id $(if ($Agent) { $Agent } else { 'tool' }) 'phase' ("$((@($changed)) -join ', ') -> $st$(if ($Note) { ': ' + $Note })")
    Write-ItemPhaseView $Id $ph
    if ($st -eq 'done' -and @($changed | Where-Object { $_ -in @('testcomplete', 'deployed') }).Count) {
        # release table hook (non-fatal): Testing complete + L6 attestation, or Deployed
        try { if (Test-ReleaseRowDue $Id) { $rr = Update-ReleaseRow -Id $Id -Agent $Agent -Auto; if ($rr.ok) { Write-Host "[Release] $Id row in $($rr.dir)" }; if ($rr.warn) { Write-Host $rr.warn } } } catch { Write-Host "[Release] row for $Id not updated: $($_.Exception.Message)" }
    }
}
function Sync-PhaseFromStage([string]$id, [string]$stage, [string]$status, [string]$agent, [string]$note) {
    # Pipeline stage -> phase (automatic). todo is ignored; done phases never move back (Reopen resets explicitly).
    $s = ''
    switch ($status) { 'running' { $s = 'in-progress' } 'failed' { $s = 'in-progress' } 'done' { $s = 'done' } 'skipped' { $s = 'done' } 'blocked' { $s = 'blocked' } default { return } }
    $n = "stage $stage $status$(if ($note) { ': ' + $note })"; if ($n.Length -gt 140) { $n = $n.Substring(0, 137) + '...' }
    switch ($stage) {
        'intake' { Set-ItemPhase -Id $id -Key 'analyzed.business' -Status $s -Agent $agent -Note $n -Auto; if ($s -eq 'done') { Set-ItemPhase -Id $id -Key 'v1info' -Status 'done' -Agent $agent -Note 'intake gate passed' -Auto } }
        'testcases' { Set-ItemPhase -Id $id -Key 'analyzed.qacases' -Status $s -Agent $agent -Note $n -Auto }
        'spec' { Set-ItemPhase -Id $id -Key 'analyzed.archspec' -Status $s -Agent $agent -Note $n -Auto }
        'plan' { if ($s -ne 'done') { Set-ItemPhase -Id $id -Key 'devstarted' -Status $s -Agent $agent -Note $n -Auto } }
        'build' {
            if ($s -eq 'in-progress') { Set-ItemPhase -Id $id -Key 'devstarted' -Status 'done' -Agent $agent -Note $n -Auto; Set-ItemPhase -Id $id -Key 'devcomplete' -Status 'in-progress' -Agent $agent -Note $n -Auto }
            elseif ($s -eq 'done') { Set-ItemPhase -Id $id -Key 'devcomplete' -Status 'in-progress' -Agent $agent -Note 'build gate passed - waiting for code review' -Auto }
            else { Set-ItemPhase -Id $id -Key 'devcomplete' -Status $s -Agent $agent -Note $n -Auto }
        }
        'review' { if ($s -eq 'done' -or $s -eq 'blocked') { Set-ItemPhase -Id $id -Key 'devcomplete' -Status $s -Agent $agent -Note $n -Auto } }
        'testdata' { Set-ItemPhase -Id $id -Key 'testdata' -Status $s -Agent $agent -Note $n -Auto }
        'signoff' { if ($s -eq 'done') { Set-ItemPhase -Id $id -Key 'teststarted' -Status 'in-progress' -Agent $agent -Note $n -Auto } }
        'qaexec' {
            if ($s -eq 'in-progress') { Set-ItemPhase -Id $id -Key 'teststarted' -Status 'done' -Agent $agent -Note $n -Auto; Set-ItemPhase -Id $id -Key 'testcomplete' -Status 'in-progress' -Agent $agent -Note $n -Auto }
            else { if ($s -eq 'done') { Set-ItemPhase -Id $id -Key 'teststarted' -Status 'done' -Agent $agent -Note $n -Auto }; Set-ItemPhase -Id $id -Key 'testcomplete' -Status $s -Agent $agent -Note $n -Auto }
        }
    }
}

# ---------------------------------------------------------------- per-item decisions + PPM evidence folders (stories / defects)
# Decisions (status.json "decisions"): rulesetVersion and targetReleaseDate are REQUIRED, confirmed by the user (agents offer
# the V1 value or the last-used value as the default). Development (plan / build) cannot start until both are set.
# manualSteps = yes|no (yes -> ManualSteps\ must hold a doc before Merged / Deployed).
$script:DecisionKeys = [ordered]@{
    'rulesetVersion' = 'Ruleset version'; 'targetReleaseDate' = 'Target release date'; 'manualSteps' = 'Manual steps needed'
    'releaseName' = 'Release name'; 'productVersion' = 'Product version'; 'ppmNumber' = 'PPM number'; 'octaneId' = 'Octane ID'
    'dependentProduct' = 'Dependent product'; 'systemDependency' = 'System dependency'; 'developerName' = 'Developer name'
    'testedInL6By' = 'Tested in L6 by'; 'description' = 'Release description'
}
$script:DecisionRequired = @('rulesetVersion', 'targetReleaseDate')
# Pipeline.ps1 Set parameter -> decision key (all user-confirmed; only rulesetVersion + targetReleaseDate gate development)
$script:DecisionParams = [ordered]@{ RulesetVersion = 'rulesetVersion'; TargetRelease = 'targetReleaseDate'; ManualSteps = 'manualSteps'; ReleaseName = 'releaseName'; ProductVersion = 'productVersion'; PpmNumber = 'ppmNumber'; Octane = 'octaneId'; DependentProduct = 'dependentProduct'; SystemDependency = 'systemDependency'; Developer = 'developerName'; TestedBy = 'testedInL6By'; Description = 'description' }
# PPM evidence folders created in every story / defect folder. CodeReview = the HUMAN code review (uploaded by a person; agents
# never author or fake it - the AI review stays in reviews\). TestCases = QA Lead's downloadable test case file.
# L6-Attestation = the L6 test attestation after an L6 deploy. ManualSteps = manual deployment / config steps docs.
$script:PpmFolders = [ordered]@{
    'PPM\CodeReview' = 'Human code review (uploaded by a person - agents never write here; the AI review stays in reviews\)'
    'PPM\TestCases' = 'Downloadable test case file from the QA Lead (template: templates\test-cases\TestCases-template.csv - placeholder until the official QA template arrives)'
    'PPM\L6-Attestation' = 'L6 test attestation after the L6 deploy (template: templates\ppm\L6-Attestation-template.md)'
    'ManualSteps' = 'Manual steps docs, if the item needs any (template: templates\ppm\ManualSteps-template.md)'
}
function Initialize-PpmFolders([string]$dir) {
    # Creates the PPM / ManualSteps folders (each with a README.md that does not count as evidence). Safe to re-run.
    if (-not $dir -or -not (Test-Path -LiteralPath $dir)) { return }
    foreach ($k in $script:PpmFolders.Keys) {
        $d = Join-Path $dir $k
        if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
        $rm = Join-Path $d 'README.md'
        if (-not (Test-Path -LiteralPath $rm)) { Write-TextFile $rm ("# $($k -replace '\\', '/')`n`n$($script:PpmFolders[$k]).`nREADME.md and *template* files do not count as evidence.`n") }
    }
}
function Get-PpmFiles([string]$dir, [string]$sub) {
    $d = Join-Path $dir $sub
    if (-not (Test-Path -LiteralPath $d)) { return @() }
    return @(Get-ChildItem -LiteralPath $d -File -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'README.md' -and $_.Name -notlike '.git*' -and $_.Name -notlike '*template*' -and $_.Length -gt 0 })
}
function Read-ItemDecisions([string]$id) {
    $dec = [ordered]@{}
    foreach ($k in $script:DecisionKeys.Keys) { $dec[$k] = [ordered]@{ value = ''; updated = ''; by = ''; note = '' } }
    $d = Find-ItemDir $id
    if (-not $d) { return $dec }
    $p = Join-Path $d 'status.json'
    if (-not (Test-Path -LiteralPath $p)) { return $dec }
    try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { return $dec }
    if ($j.PSObject.Properties['decisions'] -and $j.decisions) {
        foreach ($k in $script:DecisionKeys.Keys) {
            if (-not $j.decisions.PSObject.Properties[$k]) { continue }
            $x = $j.decisions.$k
            foreach ($f in @('value', 'updated', 'by', 'note')) { if ($x.PSObject.Properties[$f] -and $null -ne $x.$f) { $dec[$k][$f] = [string]$x.$f } }
        }
    }
    return $dec
}
function Get-MissingDecisions([string]$id) {
    $dec = Read-ItemDecisions $id
    return @($script:DecisionRequired | Where-Object { -not $dec[$_].value })
}
function Get-LastDecisionsPath { return (Join-Kit 'local\last-decisions.json') }
function Read-ItemV1Json([string]$id) {
    $d = Find-ItemDir $id; if (-not $d) { return $null }
    $vj = Join-Path (Join-Path $d 'ac') 'v1-item.json'
    if (-not (Test-Path -LiteralPath $vj)) { return $null }
    try { return ([System.IO.File]::ReadAllText($vj) | ConvertFrom-Json) } catch { return $null }
}
function Get-JsonText($o, [string]$k) { if ($null -ne $o -and $o.PSObject.Properties[$k] -and $null -ne $o.$k) { return [string]$o.$k }; return '' }
function Get-ItemRole([string]$id) {
    # 'active' = the item someone asked for (has pipeline.md); 'context' = sibling filed only as feature context
    # (no pipeline run until someone asks); '' = no folder / feature.
    $d = Find-ItemDir $id; if (-not $d) { return '' }
    if ((Get-ItemType $id) -eq 'Feature') { return '' }
    if (Test-Path -LiteralPath (Join-Path $d 'pipeline.md')) { return 'active' }
    if ((Get-JsonText (Read-ItemV1Json $id) 'role') -eq 'context') { return 'context' }
    return 'active'
}
function Get-FeatureContextPath([string]$id) {
    # Features\E-x\feature-context.md of the item's parent feature (or of the feature itself); '' when none.
    $fid = $id
    if ((Get-ItemType $id) -ne 'Feature') { $fid = Get-JsonText (Read-ItemV1Json $id) 'parent' }
    if (-not $fid) { return '' }
    $fd = Find-ItemDir $fid; if (-not $fd) { return '' }
    $p = Join-Path $fd 'feature-context.md'
    if (Test-Path -LiteralPath $p) { return $p }
    return ''
}
function Get-DecisionDefaults([string]$id) {
    # Defaults to OFFER the user (never applied silently): V1 value (ac\v1-item.json, config.v1DecisionFields) -> a sibling
    # under the same feature -> derived -> last used (local\last-decisions.json). Returns key, key+'Source'.
    $o = [ordered]@{}
    foreach ($k in @('rulesetVersion', 'targetReleaseDate', 'releaseName', 'productVersion', 'ppmNumber', 'developerName')) { $o[$k] = ''; $o[$k + 'Source'] = '' }
    $v = Read-ItemV1Json $id
    foreach ($k in @('rulesetVersion', 'targetReleaseDate', 'ppmNumber')) { $x = Get-JsonText $v $k; if ($x) { $o[$k] = $x; $o[$k + 'Source'] = 'V1' } }
    $own = Get-JsonText $v 'owner'; if ($own) { $o.developerName = $own; $o.developerNameSource = 'V1 owner' }
    $par = Get-JsonText $v 'parent'
    if ($par) {
        foreach ($sib in @(Get-AllItemDirs | Where-Object { $_.id -ne $id -and $_.kind -ne 'Features' })) {
            if ((Get-JsonText (Read-ItemV1Json $sib.id) 'parent') -ne $par) { continue }
            $sd = Read-ItemDecisions $sib.id
            foreach ($k in @('ppmNumber', 'releaseName', 'targetReleaseDate', 'rulesetVersion')) { if (-not $o[$k] -and $sd[$k].value) { $o[$k] = $sd[$k].value; $o[$k + 'Source'] = "feature $par ($($sib.id))" } }
        }
    }
    $dec = Read-ItemDecisions $id
    $rs = $dec.rulesetVersion.value; if (-not $rs) { $rs = $o.rulesetVersion }
    if (-not $o.productVersion) { $pvx = ConvertTo-ProductVersion $rs; if ($pvx) { $o.productVersion = $pvx; $o.productVersionSource = 'ruleset version (always equal)' } }
    $lp = Get-LastDecisionsPath
    if (Test-Path -LiteralPath $lp) {
        try {
            $l = [System.IO.File]::ReadAllText($lp) | ConvertFrom-Json
            foreach ($k in @('rulesetVersion', 'targetReleaseDate', 'releaseName', 'productVersion', 'ppmNumber')) { $x = Get-JsonText $l $k; if (-not $o[$k] -and $x) { $o[$k] = $x; $o[$k + 'Source'] = "last used ($(Get-JsonText $l 'item'))" } }
        } catch { }
    }
    return $o
}
function ConvertTo-RulesetVersion([string]$s) {
    # Feature RSV is a MAJOR-MINOR for ALL rulesets. '03-59' or 'EBSFW:03-59' = next available patch under 03-59 on each
    # (or the named) ruleset; 'EBSFW:03-59-50' = next available at or after 03-59-50 (a floor) until the exact version is
    # resolved at code review. Exact = the version the rules are checked in to (RuleSet:03-59-05).
    $t = ([string]$s).Trim()
    if ($t -notmatch '^([A-Za-z][A-Za-z0-9_-]*:)?\d{2}-\d{2}(-\d{2})?$') { throw "Bad ruleset version '$s'. Use 03-59 (feature RSV for all rulesets), RuleSetName:03-59 (major: next available), RuleSetName:03-59-50 (next available at or after) or the exact version RuleSetName:03-59-05." }
    return $t
}
function Get-RulesetParts([string]$v) {
    # 'EBSFW:03-59-05' -> @{ name='EBSFW'; major='03-59'; patch='05'; version='03-59-05' }; '03-59' or 'EBSFW:03-59' -> patch ''. $null when not a ruleset version.
    $m = [regex]::Match(([string]$v).Trim(), '^(?:([A-Za-z][A-Za-z0-9_-]*):)?(\d{2}-\d{2})(?:-(\d{2}))?$')
    if (-not $m.Success) { return $null }
    $ver = $m.Groups[2].Value; if ($m.Groups[3].Success) { $ver += '-' + $m.Groups[3].Value }
    return @{ name = $m.Groups[1].Value; major = $m.Groups[2].Value; patch = $(if ($m.Groups[3].Success) { $m.Groups[3].Value } else { '' }); version = $ver }
}
function ConvertTo-ProductVersion([string]$rulesetVersion) {
    # Ruleset version = product version: 03-59-05 -> 03.59.05. '' for a major-only / feature RSV (not resolved yet).
    $p = Get-RulesetParts $rulesetVersion
    if (-not $p -or -not $p.patch) { return '' }
    return ($p.version -replace '-', '.')
}
function Get-RulesetVersionHint([string]$v) {
    # One line saying what the stored RSV / ruleset version means.
    $p = Get-RulesetParts $v; if (-not $p) { return '' }
    $who = $(if ($p.name) { "on $($p.name)" } else { "for all rulesets the story touches" })
    return "feature RSV $($p.major) ${who}: next available patch $(if ($p.patch) { "at or after $($p.version)" } else { "under $($p.major) (e.g. EBSFW:$($p.major)-xx)" }); exact version resolved at code review (product version = ruleset version)"
}
function Test-RulesetWithin([string]$target, [string]$exact) {
    # Is the exact version allowed by the feature RSV the user gave? Same ruleset name (when both name one; a bare RSV matches any name), same major, patch >= floor.
    $t = Get-RulesetParts $target; $e = Get-RulesetParts $exact
    if (-not $t -or -not $e) { return $false }
    if ($t.name -and $e.name -and $t.name -ne $e.name) { return $false }
    if ($t.major -ne $e.major) { return $false }
    if ($t.patch -and $e.patch -and [int]$e.patch -lt [int]$t.patch) { return $false }
    return $true
}
function ConvertTo-ReleaseDate([string]$s) {
    $t = ([string]$s).Trim(); $d = [DateTime]::MinValue
    foreach ($f in @('yyyy-MM-dd', 'MM/dd/yyyy', 'M/d/yyyy')) { if ([DateTime]::TryParseExact($t, $f, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { return $d.ToString('yyyy-MM-dd') } }
    throw "Bad target release date '$s'. Use yyyy-MM-dd."
}
function ConvertTo-DecisionValue([string]$key, [string]$val) {
    $t = ([string]$val).Trim()
    switch ($key) {
        'rulesetVersion' { return (ConvertTo-RulesetVersion $t) }
        'targetReleaseDate' { return (ConvertTo-ReleaseDate $t) }
        'manualSteps' { if ($t -match '^(?i)(y|yes|true|1)$') { return 'yes' }; if ($t -match '^(?i)(n|no|false|0)$') { return 'no' }; throw '-ManualSteps yes|no' }
        'productVersion' { $t = $t -replace '-', '.'; if ($t -notmatch '^\d{2}\.\d{2}\.\d{2}$') { throw "Bad product version '$val'. Use 03.50.04." }; return $t }
        'ppmNumber' { if ($t -notmatch '^\d{3,12}$') { throw "Bad PPM number '$val' (digits only, e.g. 943994)." }; return $t }
        'octaneId' { if ($t -notmatch '^[A-Za-z0-9_-]{1,20}$') { throw "Bad Octane ID '$val'." }; return $t }
        { $_ -in @('dependentProduct', 'systemDependency') } {
            if ($t -match '^(?i)no?$') { return 'No' }
            $w = ($t -replace '^(?i)yes\s*[-:,]?\s*', '').Trim()
            if (-not $w) { throw "-${key}: 'No' or 'Yes - <what it depends on>'." }
            return "Yes - $w"
        }
        default {
            if ($t -match '[<>|]') { throw "'$key' must not contain < > |." }
            $max = 80; if ($key -eq 'description') { $max = 300 }
            if ($t.Length -gt $max) { throw "'$key' is longer than $max characters." }
            return (Hide-Secrets $t)
        }
    }
}
function Write-ItemStatusFile([string]$id, $ph, $dec) {
    $d = Find-ItemDir $id; if (-not $d) { throw "No work item folder for $id." }
    $arr = @($ph.Keys | ForEach-Object { [ordered]@{ key = $_; label = $script:PhaseList[$_]; status = $ph[$_].status; updated = $ph[$_].updated; agent = $ph[$_].agent; note = $ph[$_].note } })
    $doc = [ordered]@{ id = $id; type = (Get-ItemType $id); decisions = $dec; phases = $arr }
    Write-TextFile (Join-Path $d 'status.json') (([pscustomobject]$doc) | ConvertTo-Json -Depth 6)
}
function Set-ItemDecision {
    # Records decisions the USER confirmed (-Values: decision key -> value). Journaled; remembered as the next default.
    param([string]$Id, [hashtable]$Values, [string]$Agent = '', [string]$Note = '', [switch]$UserOk)
    if (-not (Test-PhaseItem $Id)) { throw "$Id is a feature - decisions are recorded on its stories/defects." }
    $d = Find-ItemDir $Id; if (-not $d) { throw "No work item folder for $Id." }
    $new = [ordered]@{}
    foreach ($k in $script:DecisionKeys.Keys) { if ($Values -and $Values.ContainsKey($k) -and $null -ne $Values[$k] -and [string]$Values[$k] -ne '') { $new[$k] = ConvertTo-DecisionValue $k ([string]$Values[$k]) } }
    if (-not $new.Count) { throw 'Pass at least one decision: -RulesetVersion -TargetRelease -ManualSteps -ReleaseName -ProductVersion -PpmNumber -Octane -DependentProduct -SystemDependency -Developer -TestedBy -Description.' }
    $p = Join-Path $d 'status.json'
    $lk = Lock-KitFiles @($p) $(if ($Agent) { $Agent } else { 'decision' })
    try {
        $ph = Read-ItemPhases $Id; $dec = Read-ItemDecisions $Id
        # The exact ruleset version must stay inside the feature RSV (major-minor) the user gave, and the product version
        # always equals the exact ruleset version (03-56-05 -> 03.56.05).
        if ($new.Contains('rulesetVersion')) {
            $old = [string]$dec.rulesetVersion.value; $nv = [string]$new['rulesetVersion']
            if ($old -and (Get-RulesetParts $nv).patch -and -not (Test-RulesetWithin $old $nv) -and -not $UserOk) { throw "REFUSED: $nv is outside the feature RSV $old ($(Get-RulesetVersionHint $old)). Ask the user; with their OK re-run with -UserOk -Note `"user OK <time>`"." }
            $dpv = ConvertTo-ProductVersion $nv
            if ($dpv) { if ($new.Contains('productVersion') -and $new['productVersion'] -ne $dpv) { throw "REFUSED: product version $($new['productVersion']) does not match ruleset version $nv (product version = ruleset version: $dpv)." }; $new['productVersion'] = $dpv }
        }
        if ($new.Contains('productVersion') -and -not $new.Contains('rulesetVersion')) {
            $dpv = ConvertTo-ProductVersion ([string]$dec.rulesetVersion.value)
            if ($dpv -and $new['productVersion'] -ne $dpv) { throw "REFUSED: product version $($new['productVersion']) does not match ruleset version $($dec.rulesetVersion.value) (product version = ruleset version: $dpv)." }
        }
        $nt = 'confirmed by the user'; if ($Note) { $nt = Hide-Secrets $Note }
        foreach ($k in $new.Keys) { $dec[$k].value = $new[$k]; $dec[$k].updated = (Get-Date).ToString('yyyy-MM-dd HH:mm'); $dec[$k].by = $(if ($Agent) { $Agent } else { 'user' }); $dec[$k].note = $nt }
        Write-ItemStatusFile $Id $ph $dec
    } finally { Unlock-KitFiles $lk }
    try {
        $lp = Get-LastDecisionsPath; $l = [ordered]@{}
        foreach ($k in @('rulesetVersion', 'targetReleaseDate', 'releaseName', 'productVersion', 'ppmNumber')) { $l[$k] = $dec[$k].value }
        $l['item'] = $Id; $l['updated'] = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        Ensure-Dir (Split-Path -Parent $lp) | Out-Null; Write-TextFile $lp (([pscustomobject]$l) | ConvertTo-Json)
    } catch { }
    Add-ItemJournal $Id $(if ($Agent) { $Agent } else { 'user' }) 'decision' ((@($new.Keys | ForEach-Object { "$_=$($new[$_])" })) -join ', ')
    Write-ItemPhaseView $Id $ph
    return $dec
}
function Get-PpmStatus([string]$id) {
    # Ordered list of checklist rows: key, label, need ('merged'|'deployed'|'n/a'), ok, files, path
    $d = Find-ItemDir $id
    $dec = Read-ItemDecisions $id
    $ms = $dec.manualSteps.value
    $rows = @()
    foreach ($x in @(@('PPM\CodeReview', 'Human code review', 'merged'), @('PPM\TestCases', 'Test case file (QA Lead)', 'merged'), @('PPM\L6-Attestation', 'L6 test attestation', 'deployed'), @('ManualSteps', 'Manual steps doc', 'merged+deployed'))) {
        $need = $x[2]
        if ($x[0] -eq 'ManualSteps' -and $ms -ne 'yes') { $need = $(if ($ms -eq 'no') { 'n/a' } else { 'n/a (manual steps not flagged)' }) }
        $f = @(); if ($d) { $f = @(Get-PpmFiles $d $x[0]) }
        $rows += [pscustomobject]@{ key = $x[0]; label = $x[1]; need = $need; ok = ($f.Count -gt 0); files = $f.Count; path = $(if ($d) { Join-Path $d $x[0] } else { '' }) }
    }
    return $rows
}
function Get-PpmGateProblems([string]$id, [string]$phase) {
    # Missing evidence that blocks ticking merged / deployed as done.
    $out = @()
    foreach ($r in @(Get-PpmStatus $id)) {
        if ($r.ok) { continue }
        if ($r.need -like "*$phase*") { $out += "$($r.key) has no file ($($r.label))" }
    }
    return $out
}
function Get-ItemFlagLine([string]$id) {
    # One line for agents: missing decisions + PPM evidence still to come. '' when nothing is missing.
    if (-not (Test-PhaseItem $id) -or -not (Find-ItemDir $id)) { return '' }
    $m = @()
    foreach ($k in @(Get-MissingDecisions $id)) { $m += "decision $k" }
    foreach ($r in @(Get-PpmStatus $id)) { if (-not $r.ok -and $r.need -notlike 'n/a*') { $m += $r.key } }
    if (-not $m.Count) { return '' }
    return "MISSING for ${id}: " + ($m -join ', ')
}

# ---------- 1.1.9: breakpoint (pause / resume), user flow overrides, per-agent status (heartbeat) files
function Get-PipelineLine([string]$id, [string]$name) {
    # Value of a '- <name>: ...' line in <item>\pipeline.md ('' when missing or '-').
    $d = Find-ItemDir $id; if (-not $d) { return '' }
    $pf = Join-Path $d 'pipeline.md'; if (-not (Test-Path -LiteralPath $pf)) { return '' }
    $m = [regex]::Match((Read-TextFile $pf), '(?m)^- ' + [regex]::Escape($name) + ': (.*)$')
    if (-not $m.Success) { return '' }
    $v = $m.Groups[1].Value.Trim(); if ($v -eq '-') { return '' }
    return $v
}
function Get-ItemBreakpoint([string]$id) { return (Get-PipelineLine $id 'Paused') }
function Get-ItemOverrides([string]$id) {
    $v = Get-PipelineLine $id 'Overrides'; if (-not $v) { return @() }
    return @($v.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}
# Flow rules the USER may override in chat ("override: skip <rule>" / "proceed anyway"); the agent records it with
# tools\Pipeline.ps1 Override. Prod, tokens/secrets, deletes, merges, merged/deployed and sign-in are never overridable.
$script:FlowRules = [ordered]@{
    'order'         = 'stage entry criteria (a stage starts before the stages it needs are done)'
    'decisions'     = 'story version + target release date before plan / build'
    'research'      = 'Pega research evidence (pega-notes.md + rules-inventory.md) before the spec gate passes'
    'design-gaps'   = 'design plan with a closed gap checklist before development (plan gate)'
    'dev-ready'     = 'complete dev\plan.md (scope, rules, exact change per rule, task split, acceptance checks) before the Dev stage'
    'exact-version' = 'exact ruleset version before code review approval'
    'testdata'      = 'test data spec (after dev + deploy) before sign-off / QA execution'
}
$script:FlowRuleNever = @('prod', 'production', 'token', 'tokens', 'secret', 'secrets', 'paused', 'stop', 'delete', 'deletes', 'merge', 'merges', 'merged', 'deployed', 'signin', 'sign-in', '2fa', 'checkout', 'jobscheduler', 'queueprocessor')
function Test-FlowOverride([string]$id, [string]$rule) { return (@(Get-ItemOverrides $id) -contains $rule) }
function Get-FlowBlockText([string]$id, [string]$rule, [string]$why) {
    return "BLOCKED (flow rule '$rule'): $why. The user can override it: they say 'override: skip $rule' (or 'proceed anyway'), then the agent records it: tools\Pipeline.ps1 Override -Id $id -Rule $rule -UserOk -Note `"user: <their words> <time>`"."
}
function Get-AgentStatusPath([string]$id, [string]$agent) {
    $d = Find-ItemDir $id; if (-not $d) { return '' }
    return (Join-Path (Join-Path $d 'status') ($agent + '.json'))
}
function Read-AgentStatus([string]$id, [string]$agent) {
    $p = Get-AgentStatusPath $id $agent
    if (-not $p -or -not (Test-Path -LiteralPath $p)) { return $null }
    try { return ([System.IO.File]::ReadAllText($p) | ConvertFrom-Json) } catch { return $null }
}
function Get-AgentStatusAgeMin($st) {
    # minutes since the status file's last heartbeat (-1 when unknown)
    if ($null -eq $st -or -not $st.PSObject.Properties['heartbeat']) { return -1 }
    $d = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParseExact([string]$st.heartbeat, 'yyyy-MM-dd HH:mm:ss zzz', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$d)) { return [int]([DateTimeOffset]::Now - $d).TotalMinutes }
    return -1
}
function Get-AgentStatusLine([string]$id, [string]$agent) {
    # One line for Get-Context / Next: where this agent stopped and where to resume from.
    $st = Read-AgentStatus $id $agent; if ($null -eq $st) { return '' }
    $f = { param($n) if ($st.PSObject.Properties[$n] -and $st.$n) { [string]$st.$n } else { '' } }
    $age = Get-AgentStatusAgeMin $st
    $l = "$agent [$(& $f 'state')] step: $(& $f 'step')"
    if (& $f 'next') { $l += " | resume from: $(& $f 'next')" }
    if (& $f 'blockedOn') { $l += " | blocked on: $(& $f 'blockedOn')" }
    if (& $f 'lastError') { $l += " | last error: $(& $f 'lastError')" }
    if ($age -ge 0) { $l += " | heartbeat $age min ago" }
    return $l
}

# ---------- release table (one Outlook-pasteable table per release; the user sends the email - the kit never does) ----------
$script:ReleaseColumns = @('Product Name', 'Product version', 'Backlog Number', 'Octane', 'PPM Number', 'Feature Details', 'Dependent Product (Yes then Provide Dependent or No)', 'System Dependency (Yes then Provide Dependent or No)', 'Developer Name', 'TestedInL6ByPO/QA Tester/Peer Review?', 'PPM Docs', 'L6 Test Results Docs', 'Description', 'Team', 'Env', 'Manual Steps (Yes or No)')
$script:ReleaseOptional = @('Octane', 'Description')
function Get-ItemFeatureName([string]$id) {
    # Parent feature (epic) name: ac\v1-item.json parentName -> the feature folder's v1-item.json title -> its README title.
    $v = Read-ItemV1Json $id
    $n = Get-JsonText $v 'parentName'; if ($n) { return $n }
    $par = Get-JsonText $v 'parent'; if (-not $par) { return '' }
    $fv = Read-ItemV1Json $par; $n = Get-JsonText $fv 'title'; if ($n) { return $n }
    $fd = Find-ItemDir $par
    if ($fd -and (Test-Path -LiteralPath (Join-Path $fd 'README.md'))) {
        $h = @(Get-Content -LiteralPath (Join-Path $fd 'README.md') -TotalCount 5 | Where-Object { $_ -match '^#\s+' } | Select-Object -First 1)
        if ($h.Count) { return (($h[0] -replace '^#\s+', '') -replace ('^' + [regex]::Escape($par) + '\s*[-:]?\s*'), '').Trim() }
    }
    return ''
}
function Get-ItemTeamFolder([string]$id) {
    $e = @(Get-AllItemDirs | Where-Object { $_.id -eq $id -and -not $_.legacy } | Select-Object -First 1)
    if ($e.Count -and $e[0].team) { return $e[0].team }
    $t = Get-UserTeam; if ($t) { return $t.folder }
    return 'No-Team'
}
function Get-ReleaseRow([string]$id) {
    # Row for the release table + the missing fields (never invented). Returns @{ row; missing; release }.
    $dec = Read-ItemDecisions $id; $d = Find-ItemDir $id
    $tm = Get-UserTeam; $code = ''; if ($tm) { $code = $tm.code }
    $miss = @()
    $pv = $dec.productVersion.value; if (-not $pv) { $pv = ConvertTo-ProductVersion ([string]$dec.rulesetVersion.value) }
    $num = $id -replace '-', ''
    $bul = [string][char]0x2022
    $pn = ''; if ($code -and $pv) { $pn = "EBS_${code}_$num $bul $pv" } else { if (-not $code) { $miss += 'team code' } }
    $names = { param($sub) (@(Get-PpmFiles $d $sub | ForEach-Object { $_.Name }) -join '; ') }
    $ppmDocs = (@((& $names 'PPM\CodeReview'), (& $names 'PPM\TestCases')) | Where-Object { $_ }) -join '; '
    $l6 = & $names 'PPM\L6-Attestation'
    $ms = 'No'; if ((& $names 'ManualSteps')) { $ms = 'Yes' }
    $vals = [ordered]@{
        'Product Name' = $pn; 'Product version' = $pv; 'Backlog Number' = $id; 'Octane' = $dec.octaneId.value; 'PPM Number' = $dec.ppmNumber.value
        'Feature Details' = (Get-ItemFeatureName $id); 'Dependent Product (Yes then Provide Dependent or No)' = $dec.dependentProduct.value
        'System Dependency (Yes then Provide Dependent or No)' = $dec.systemDependency.value; 'Developer Name' = $dec.developerName.value
        'TestedInL6ByPO/QA Tester/Peer Review?' = $dec.testedInL6By.value; 'PPM Docs' = $ppmDocs; 'L6 Test Results Docs' = $l6
        'Description' = $dec.description.value; 'Team' = $code; 'Env' = 'L6'; 'Manual Steps (Yes or No)' = $ms
    }
    foreach ($c in $script:ReleaseColumns) { if (-not $vals[$c] -and $script:ReleaseOptional -notcontains $c -and $c -ne 'Product Name' -and $c -ne 'Team') { $miss += $c } }
    $rd = $dec.targetReleaseDate.value; $rn = $dec.releaseName.value
    if (-not $rd) { $miss += 'target release date' }; if (-not $rn) { $miss += 'release name' }
    return @{ row = $vals; missing = $miss; date = $rd; name = $rn }
}
function Get-ReleaseDirs([string]$teamFolder) {
    $r = Join-Path (Join-Path (Get-WorkRoot) $teamFolder) 'Releases'
    if (-not (Test-Path -LiteralPath $r)) { return @() }
    return @(Get-ChildItem -LiteralPath $r -Directory -ErrorAction SilentlyContinue | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'release.json') })
}
function Read-ReleaseFile([string]$dir) {
    $j = [System.IO.File]::ReadAllText((Join-Path $dir 'release.json')) | ConvertFrom-Json
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($r in @($j.rows)) { $h = [ordered]@{}; foreach ($c in $script:ReleaseColumns) { $h[$c] = ''; if ($r.PSObject.Properties[$c] -and $null -ne $r.$c) { $h[$c] = [string]$r.$c } }; $rows.Add($h) }
    return @{ release = $j.release; rows = $rows }
}
function Write-ReleaseFiles([string]$dir, $rel, $rows) {
    # release.json (source of truth) + release-table.html (Outlook-pasteable, from templates\release-table.html) + release-table.csv
    $doc = [ordered]@{ release = $rel; columns = $script:ReleaseColumns; rows = @($rows | ForEach-Object { [pscustomobject]$_ }); updated = (Get-Date).ToString('yyyy-MM-dd HH:mm') }
    Write-TextFile (Join-Path $dir 'release.json') (([pscustomobject]$doc) | ConvertTo-Json -Depth 6)
    $th = 'border:1px solid #000000;background:#D9D9D9;padding:4px;font-weight:bold;text-align:left;vertical-align:top'
    $td = 'border:1px solid #000000;padding:4px;vertical-align:top'
    $head = (@($script:ReleaseColumns | ForEach-Object { "<th style=`"$th`">$(ConvertTo-Html $_)</th>" }) -join '')
    $body = (@($rows | ForEach-Object { $r = $_; '<tr>' + (@($script:ReleaseColumns | ForEach-Object { "<td style=`"$td`">$(ConvertTo-Html $r[$_])</td>" }) -join '') + '</tr>' }) -join "`r`n")
    $tp = Join-Kit 'templates\release-table.html'
    $tpl = '<html><head><meta charset="utf-8"><title>{{TITLE}}</title></head><body><p><b>{{TITLE}}</b></p><table border="1" cellspacing="0" cellpadding="4" style="border-collapse:collapse"><tr>{{HEADER}}</tr>{{ROWS}}</table><p>{{FOOTER}}</p></body></html>'
    if (Test-Path -LiteralPath $tp) { $tpl = [System.IO.File]::ReadAllText($tp) }
    $foot = "$(@($rows).Count) item(s). Open in a browser, select all, copy and paste into the Outlook email. Rebuilt from release.json $((Get-Date).ToString('yyyy-MM-dd HH:mm'))."
    $html = $tpl.Replace('{{TITLE}}', (ConvertTo-Html $rel.title)).Replace('{{HEADER}}', $head).Replace('{{ROWS}}', $body).Replace('{{FOOTER}}', (ConvertTo-Html $foot))
    Write-TextFile (Join-Path $dir 'release-table.html') $html
    $q = { param($v) '"' + ([string]$v).Replace('"', '""') + '"' }
    $csv = @((@($script:ReleaseColumns | ForEach-Object { & $q $_ }) -join ','))
    foreach ($r in $rows) { $csv += ((@($script:ReleaseColumns | ForEach-Object { & $q $r[$_] }) -join ',')) }
    [System.IO.File]::WriteAllText((Join-Path $dir 'release-table.csv'), (($csv -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding $true))
}
function Update-ReleaseRow {
    # Add / update the item's row (idempotent by Backlog Number) in work\<Team>\Releases\<yyyy-MM-dd>_<name>\ and drop it from any
    # other release of the team. Missing fields -> one warning line (blank cells, never invented). Never sends email.
    param([string]$Id, [string]$Agent = '', [switch]$Auto)
    if (-not (Test-PhaseItem $Id)) { throw "$Id is a feature - release rows are per story/defect." }
    if (-not (Find-ItemDir $Id)) { throw "No work item folder for $Id." }
    $g = Get-ReleaseRow $Id
    if (-not $g.date -or -not $g.name) { return [pscustomobject]@{ ok = $false; dir = ''; warn = "RELEASE ROW $Id not written: needs the user's target release date + release name (tools\Pipeline.ps1 Set -Id $Id -TargetRelease yyyy-MM-dd -ReleaseName `"<name>`")"; moved = @() } }
    $tf = Get-ItemTeamFolder $Id
    $rdName = $g.date + '_' + (ConvertTo-SafeName $g.name 'Release')
    $rroot = Join-Path (Join-Path (Get-WorkRoot) $tf) 'Releases'
    $dir = Join-Path $rroot $rdName
    $dt = [DateTime]::ParseExact($g.date, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
    $title = 'List of products for ' + $dt.ToString('MMM dd yyyy', [System.Globalization.CultureInfo]::InvariantCulture) + ' - ' + $g.name
    $moved = @()
    Ensure-Dir $rroot | Out-Null
    $lk = Lock-KitFiles @((Join-Path $rroot 'releases.lock')) $(if ($Agent) { $Agent } else { 'release' })
    try {
        foreach ($od in @(Get-ReleaseDirs $tf | Where-Object { $_.FullName -ne $dir })) {
            $o = Read-ReleaseFile $od.FullName
            $keep = @($o.rows | Where-Object { $_['Backlog Number'] -ne $Id })
            if ($keep.Count -ne $o.rows.Count) { Write-ReleaseFiles $od.FullName $o.release $keep; $moved += $od.Name }
        }
        Ensure-Dir $dir | Out-Null
        $rows = New-Object System.Collections.Generic.List[object]
        if (Test-Path -LiteralPath (Join-Path $dir 'release.json')) { foreach ($r in (Read-ReleaseFile $dir).rows) { $rows.Add($r) } }
        $hit = $false
        for ($i = 0; $i -lt $rows.Count; $i++) { if ($rows[$i]['Backlog Number'] -eq $Id) { $rows[$i] = $g.row; $hit = $true } }
        if (-not $hit) { $rows.Add($g.row) }
        $rel = [ordered]@{ date = $g.date; name = $g.name; title = $title; team = $tf }
        Write-ReleaseFiles $dir $rel $rows.ToArray()
    } finally { Unlock-KitFiles $lk }
    $w = ''; if ($g.missing.Count) { $w = "RELEASE ROW ${Id}: missing $($g.missing -join ', ') - ask the user, then tools\Pipeline.ps1 Set -Id $Id ... and tools\Pipeline.ps1 ReleaseRow -Id $Id" }
    Add-ItemJournal $Id $(if ($Agent) { $Agent } else { 'tool' }) 'release' ("row $(if ($hit) { 'updated' } else { 'added' }) in Releases\$rdName$(if ($moved.Count) { '; removed from ' + ($moved -join ', ') })$(if ($g.missing.Count) { '; missing: ' + ($g.missing -join ', ') })")
    return [pscustomobject]@{ ok = $true; dir = $dir; warn = $w; moved = $moved; title = $title; updated = $hit }
}
function Test-ReleaseRowDue([string]$id) {
    # Auto trigger: Testing complete (L6) done + an L6 attestation file, or Deployed done.
    if (-not (Test-PhaseItem $id) -or -not (Find-ItemDir $id)) { return $false }
    $ph = Read-ItemPhases $id
    if ($ph['deployed'].status -eq 'done') { return $true }
    if ($ph['testcomplete'].status -ne 'done') { return $false }
    return (@(Get-PpmFiles (Find-ItemDir $id) 'PPM\L6-Attestation').Count -gt 0)
}
function Test-ReleaseRowPresent([string]$id) {
    foreach ($rd in @(Get-ReleaseDirs (Get-ItemTeamFolder $id))) { try { if (@((Read-ReleaseFile $rd.FullName).rows | Where-Object { $_['Backlog Number'] -eq $id }).Count) { return $true } } catch { } }
    return $false
}

# ---------- URL registry (shared: <memoryRoot>\shared\urls.json; name -> url, addedBy, date). Ask once, save, reuse. ----------
function Get-UrlRegistryPath { return (Join-Path (Join-Path (Get-MemoryRoot) 'shared') 'urls.json') }
function ConvertTo-UrlName([string]$n) {
    $t = ([string]$n).Trim()
    if ($t -notmatch '^[A-Za-z0-9][A-Za-z0-9 ._-]{0,40}$') { throw "Bad URL name '$n' (letters, digits, space . _ -; e.g. 'Pega L6', 'Dynatrace', 'Jenkins')." }
    return $t
}
function ConvertTo-SafeUrl([string]$u) {
    # Validates an http(s) URL and strips anything credential-like. Returns @{ url; notes }. Throws on user:pass@ or a non-URL.
    $t = ([string]$u).Trim().Trim('"', "'", '<', '>')
    $x = $null
    if (-not [Uri]::TryCreate($t, [UriKind]::Absolute, [ref]$x) -or @('http', 'https') -notcontains $x.Scheme) { throw "Not a URL: '$t'. Use https://host/path." }
    if ($x.UserInfo) { throw 'REFUSED: the URL has a user name / password in it (user:pass@host). Save the URL without credentials.' }
    $notes = @()
    if ($x.Scheme -ne 'https') { $notes += 'http (https preferred)' }
    $sec = '(?i)^(token|access_token|id_token|refresh_token|apikey|api_key|key|secret|client_secret|password|passwd|pwd|pass|auth|authorization|sig|signature|session|sessionid|jsessionid|code|ticket|sso|saml\w*|x-amz-\w+)$'
    $q = $x.Query.TrimStart('?'); $keep = @()
    if ($q) { foreach ($kv in $q.Split('&')) { if (-not $kv) { continue }; $k = [Uri]::UnescapeDataString(($kv.Split('=')[0])); if ($k -match $sec) { $notes += "query '$k' removed" } else { $keep += $kv } } }
    $frag = $x.Fragment
    if ($frag -match '(?i)(access_token|id_token|token|code|secret|password)=') { $frag = ''; $notes += 'fragment with a token removed' }
    $base = $x.GetLeftPart([UriPartial]::Path)
    $out = $base; if ($keep.Count) { $out += '?' + ($keep -join '&') }; $out += $frag
    if ((Hide-Secrets $out) -ne $out) { throw 'REFUSED: the URL still looks like it carries a secret. Save it without tokens.' }
    $path = $x.AbsolutePath; if ($path -match '(?i);jsessionid=') { throw 'REFUSED: the URL carries a session id.' }
    return @{ url = $out; notes = $notes }
}
function Read-UrlRegistry {
    # Ordered name -> @{ url; addedBy; date; note }. Seeds V1 / Octane / Dynatrace from config the first time (file missing).
    $p = Get-UrlRegistryPath
    $h = [ordered]@{}
    if (Test-Path -LiteralPath $p) {
        try { $j = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json } catch { throw "memory\shared\urls.json is not valid JSON: $($_.Exception.Message)" }
        if ($j.PSObject.Properties['urls'] -and $j.urls) { foreach ($pp in $j.urls.PSObject.Properties) { $v = $pp.Value; $h[$pp.Name] = [ordered]@{ url = (Get-JsonText $v 'url'); addedBy = (Get-JsonText $v 'addedBy'); date = (Get-JsonText $v 'date'); note = (Get-JsonText $v 'note') } } }
        return $h
    }
    $cfg = Get-KitConfig; $d = (Get-Date).ToString('yyyy-MM-dd')
    if ($cfg.v1BaseUrl) { $h['VersionOne'] = [ordered]@{ url = ([string]$cfg.v1BaseUrl).TrimEnd('/'); addedBy = 'config'; date = $d; note = 'seeded from config v1BaseUrl' } }
    if ($cfg.Contains('octane') -and $cfg.octane -and $cfg.octane.PSObject.Properties['baseUrl'] -and $cfg.octane.baseUrl) {
        $ob = ([string]$cfg.octane.baseUrl).TrimEnd('/'); $ss = Get-JsonText $cfg.octane 'sharedSpaceId'; $ws = Get-JsonText $cfg.octane 'workspaceId'
        $ou = $ob; if ($ss -and $ws) { $ou = "$ob/ui/?&p=$ss/$ws" }
        $h['Octane'] = [ordered]@{ url = $ou; addedBy = 'config'; date = $d; note = 'seeded from config octane' }
    }
    if ($cfg.dtBaseUrl) { $h['Dynatrace'] = [ordered]@{ url = ([string]$cfg.dtBaseUrl).TrimEnd('/'); addedBy = 'config'; date = $d; note = 'seeded from config dtBaseUrl' } }
    if ($h.Count) { Write-UrlRegistry $h }
    return $h
}
function Write-UrlRegistry($h) {
    $o = [ordered]@{}; foreach ($k in $h.Keys) { $o[$k] = [pscustomobject]$h[$k] }
    $doc = [ordered]@{ _about = 'Shared URL registry (name -> url). Managed by tools\Memory.ps1 Url. No credentials or tokens in URLs.'; urls = [pscustomobject]$o }
    Write-TextFile (Get-UrlRegistryPath) (([pscustomobject]$doc) | ConvertTo-Json -Depth 5)
}
function Find-RegistryUrl([string]$name) {
    $h = Read-UrlRegistry
    foreach ($k in $h.Keys) { if ($k -ieq $name.Trim()) { return @{ name = $k; entry = $h[$k] } } }
    return $null
}
function Set-RegistryUrl([string]$Name, [string]$Url, [string]$AddedBy = 'user', [string]$Note = '') {
    $n = ConvertTo-UrlName $Name
    $s = ConvertTo-SafeUrl $Url
    $cfg = Get-KitConfig; $hst = Get-UrlHost $s.url
    foreach ($p in @($cfg.prodHostPatterns)) { if ($p -and $hst -match ('(?i)(^|[^a-z])' + [regex]::Escape([string]$p) + '([^a-z]|$)')) { throw "REFUSED: '$hst' matches a Prod host pattern - the kit never stores or opens Prod URLs." } }
    $nt = ''; if ($Note) { $nt = Hide-Secrets $Note; if (@(Test-Sensitive $nt).Count) { throw 'REFUSED: the note looks like credentials or personal data.' } }
    $p = Get-UrlRegistryPath
    Ensure-Dir (Split-Path -Parent $p) | Out-Null
    $lk = Lock-KitFiles @($p) $AddedBy
    try {
        $h = Read-UrlRegistry
        $old = $null; foreach ($k in @($h.Keys)) { if ($k -ieq $n) { $old = $k } }
        if ($old -and $old -cne $n) { $h.Remove($old) }
        $h[$n] = [ordered]@{ url = $s.url; addedBy = $AddedBy; date = (Get-Date).ToString('yyyy-MM-dd'); note = $nt }
        Write-UrlRegistry $h
    } finally { Unlock-KitFiles $lk }
    return [pscustomobject]@{ name = $n; url = $s.url; notes = $s.notes; host = $hst; allowed = (Test-AllowedHost $s.url -Web) }
}
function Add-WebAllowedHost([string]$hst) {
    # 1.1.33: adds a host to local\config.json localOverrides.webAllowedHosts (per person). Only after the user confirmed.
    $h = ([string]$hst).Trim().ToLowerInvariant()
    if ($h -notmatch '^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$') { throw "Bad host '$hst'." }
    $cfg = Get-KitConfig
    if (Test-IsDeniedProdHost $h $cfg.prodHostPatterns) { throw "REFUSED: '$h' matches a Prod host pattern." }
    if (Test-HostInList $h $cfg.webAllowedHosts) { return $false }
    $lp = Join-Kit 'local\config.json'
    $j = [ordered]@{}
    if (Test-Path -LiteralPath $lp) { $o = [System.IO.File]::ReadAllText($lp) | ConvertFrom-Json; foreach ($pp in $o.PSObject.Properties) { $j[$pp.Name] = $pp.Value } }
    $ov = [ordered]@{}
    if ($j.Contains('localOverrides') -and $j['localOverrides']) { foreach ($pp in $j['localOverrides'].PSObject.Properties) { $ov[$pp.Name] = $pp.Value } }
    $list = @(); if ($ov.Contains('webAllowedHosts')) { $list = @($ov['webAllowedHosts']) }
    if (@($list | Where-Object { ([string]$_).ToLowerInvariant() -eq $h }).Count) { return $false }
    $ov['webAllowedHosts'] = @($list + $h)
    $j['localOverrides'] = [pscustomobject]$ov
    Write-TextFile $lp (([pscustomobject]$j) | ConvertTo-Json -Depth 8)
    return $true
}
function Add-KbUrl([string]$name, [string]$url) {
    # 'share it': also record it in kb\urls.md (tracked; the kit maintainer commits it with a PR). Rows live in the last section.
    $p = Join-Kit 'kb\urls.md'
    $hd = '## Shared URLs (tools\Memory.ps1 Url -Set ... -Share)'
    $lines = @('# CEBS URLs and API notes (no credentials here - ever)')
    if (Test-Path -LiteralPath $p) { $lines = @(Get-Content -LiteralPath $p) }
    if (-not @($lines | Where-Object { $_ -eq $hd }).Count) { $lines += @('', $hd, 'No credentials or tokens. Commit through a maintainer PR.', '', '| Name | URL | Added |', '|---|---|---|') }
    $row = "| $name | $url | $((Get-Date).ToString('yyyy-MM-dd')) |"
    $lines = @($lines | Where-Object { $_ -notmatch ('^\|\s*' + [regex]::Escape($name) + '\s*\|') }) + $row
    Write-TextFile $p (($lines -join "`r`n") + "`r`n")
}

# ---------- 1.1.6: V1 rich text (HTML) -> clean Markdown (wording, order and content unchanged - never summarized) ----------
function ConvertTo-MdEscaped([string]$t, [bool]$inCell) {
    $t = $t.Replace('\', '\\').Replace('*', '\*').Replace('`', '\`').Replace('<', '\<')
    if ($inCell) { $t = $t.Replace('|', '\|') }
    return $t
}
function Get-HtmlAttr([string]$attrs, [string]$name) {
    $m = [regex]::Match($attrs, '(?is)(?:^|\s)' + $name + '\s*=\s*(?:"([^"]*)"|''([^'']*)''|([^\s>]+))')
    if (-not $m.Success) { return '' }
    $v = $m.Groups[1].Value; if (-not $m.Groups[1].Success) { $v = $m.Groups[2].Value }; if (-not $m.Groups[1].Success -and -not $m.Groups[2].Success) { $v = $m.Groups[3].Value }
    return [System.Net.WebUtility]::HtmlDecode($v).Trim()
}
function ConvertFrom-HtmlToMarkdown([string]$html) {
    # Headings, bulleted / numbered lists (nested), tables, bold / italic / strike, links, line breaks, images (![alt](src)),
    # pre / code, blockquotes. Unknown tags are dropped and their text kept. Plain text (no tags) is returned as is.
    if (-not $html) { return '' }
    if ($html -notmatch '<\s*/?\s*[A-Za-z!]') { return ([System.Net.WebUtility]::HtmlDecode($html) -replace "`r`n", "`n").Trim() }
    $h = [regex]::Replace($html, '(?is)<!--.*?-->', '')
    $h = [regex]::Replace($h, '(?is)<(script|style|head|title)\b[^>]*>.*?</\1\s*>', '')
    $HS = @{ bufs = (New-Object System.Collections.Generic.List[object]); lists = (New-Object System.Collections.Generic.List[object]); tables = (New-Object System.Collections.Generic.List[object]); links = (New-Object System.Collections.Generic.List[object]); pend = ''; pre = 0; quotes = 0 }
    $HS.bufs.Add((New-Object System.Text.StringBuilder))
    $Buf = { $HS.bufs[$HS.bufs.Count - 1] }
    $inCell = { $HS.tables.Count -gt 0 -and $null -ne $HS.tables[$HS.tables.Count - 1].cell -and $HS.bufs.Count -gt 0 -and [object]::ReferenceEquals($HS.tables[$HS.tables.Count - 1].cell, (& $Buf)) }
    $indent = { if ($HS.lists.Count) { ' ' * $HS.lists[$HS.lists.Count - 1].cindent } else { '' } }
    $trimEnd = { $b = & $Buf; while ($b.Length -gt 0 -and ($b[$b.Length - 1] -eq ' ' -or $b[$b.Length - 1] -eq "`t")) { [void]$b.Remove($b.Length - 1, 1) } }
    $nl = {
        $b = & $Buf
        if ($b.Length -eq 0) { return }
        if ($b[$b.Length - 1] -ne "`n") { & $trimEnd; [void]$b.Append("`n") }
    }
    $blank = {
        $b = & $Buf
        if ($HS.lists.Count -or (& $inCell)) { & $nl; return }
        if ($b.Length -eq 0) { return }
        & $nl
        if ($b.Length -ge 2 -and $b[$b.Length - 2] -eq "`n") { return }
        if ($b.Length -eq 1) { return }
        [void]$b.Append("`n")
    }
    $emit = {
        param([string]$s, [bool]$raw)
        $b = & $Buf
        $atStart = ($b.Length -eq 0 -or $b[$b.Length - 1] -eq "`n")
        if ($atStart -and -not (& $inCell)) { [void]$b.Append((& $indent)) }
        if ($HS.pend) { [void]$b.Append($HS.pend); $HS.pend = '' }
        [void]$b.Append($s)
    }
    $text = {
        param([string]$t)
        $t = [System.Net.WebUtility]::HtmlDecode($t).Replace([string][char]0xA0, ' ')
        if ($HS.pre -gt 0) { & $emit ($t -replace "`r`n", "`n") $true; return }
        $t = $t -replace '[\s]+', ' '
        if (-not $t) { return }
        $b = & $Buf
        $lastWs = ($b.Length -eq 0 -or " `n`t".Contains([string]$b[$b.Length - 1]))
        if ($t.Trim() -eq '') { if (-not $lastWs -and -not $HS.pend) { [void]$b.Append(' ') } elseif ($HS.pend -and -not $lastWs) { [void]$b.Append(' ') }; return }
        $lead = $t.StartsWith(' '); $trail = $t.EndsWith(' '); $core = $t.Trim()
        if ($lead -and -not $lastWs) { [void]$b.Append(' ') }
        $atStart = ($b.Length -eq 0 -or $b[$b.Length - 1] -eq "`n")
        $esc = ConvertTo-MdEscaped $core (& $inCell)
        if ($atStart -and -not $HS.pend) {
            if ($esc -match '^\d+[.)](\s|$)') { $esc = [regex]::Replace($esc, '^(\d+)([.)])', '$1\$2') }
            elseif ($esc -match '^(#{1,6}(\s|$)|>|[-+](\s|$))') { $esc = '\' + $esc }
        }
        & $emit $esc $false
        if ($trail) { [void](& $Buf).Append(' ') }
    }
    $openInline = { param([string]$mk) $HS.pend += $mk }
    $closeInline = {
        param([string]$mk)
        if ($HS.pend.EndsWith($mk)) { $HS.pend = $HS.pend.Substring(0, $HS.pend.Length - $mk.Length); return }
        $b = & $Buf; $sp = 0
        while ($b.Length -gt 0 -and $b[$b.Length - 1] -eq ' ') { [void]$b.Remove($b.Length - 1, 1); $sp++ }
        [void]$b.Append($mk); if ($sp) { [void]$b.Append(' ') }
    }
    $tok = [regex]::Matches($h, '(?s)<(/?)([A-Za-z][A-Za-z0-9]*)((?:[^>"'']|"[^"]*"|''[^'']*'')*?)(/?)>|[^<]+|<')
    foreach ($m in $tok) {
        if (-not $m.Groups[2].Success) { & $text $m.Value; continue }
        $close = ($m.Groups[1].Value -eq '/'); $tag = $m.Groups[2].Value.ToLowerInvariant(); $attrs = $m.Groups[3].Value
        if ($HS.pre -gt 0 -and $tag -ne 'pre') { if ($tag -eq 'br') { & $emit "`n" $true }; continue }
        switch -Regex ($tag) {
            '^br$' { if (& $inCell) { [void](& $Buf).Append('<br>') } else { & $trimEnd; [void](& $Buf).Append("  `n") }; break }
            '^(p|div|section|article|header|footer|center|dl|dt|dd|figure|figcaption|address)$' { & $blank; break }
            '^h([1-6])$' {
                if ($close) { & $blank } else { & $blank; if (& $inCell) { & $openInline '**' } else { & $openInline (('#' * [int]$tag.Substring(1)) + ' ') } }
                if ($close -and (& $inCell)) { & $closeInline '**' }
                break
            }
            '^(strong|b)$' { if ($close) { & $closeInline '**' } else { & $openInline '**' }; break }
            '^(em|i|cite|var|dfn)$' { if ($close) { & $closeInline '*' } else { & $openInline '*' }; break }
            '^(s|strike|del)$' { if ($close) { & $closeInline '~~' } else { & $openInline '~~' }; break }
            '^(code|kbd|samp|tt)$' { if ($close) { & $closeInline '`' } else { & $openInline '`' }; break }
            '^(ul|ol|menu)$' {
                if ($close) {
                    if ($HS.lists.Count) { $HS.lists.RemoveAt($HS.lists.Count - 1) }
                    if ($HS.lists.Count) { & $nl } else { & $blank }
                } else {
                    $pi = 0; if ($HS.lists.Count) { $pi = $HS.lists[$HS.lists.Count - 1].cindent; & $nl } else { & $blank }
                    $st = 1; $sa = Get-HtmlAttr $attrs 'start'; if ($sa -match '^\d+$') { $st = [int]$sa }
                    $HS.lists.Add(@{ type = $tag; n = $st - 1; pindent = $pi; cindent = $pi + 2 })
                }
                break
            }
            '^li$' {
                if ($close) { & $nl; break }
                if (-not $HS.lists.Count) { & $blank; $HS.lists.Add(@{ type = 'ul'; n = 0; pindent = 0; cindent = 2; orphan = $true }) }
                $L = $HS.lists[$HS.lists.Count - 1]
                & $nl
                $mk = '- '; if ($L.type -eq 'ol') { $L.n++; $mk = "$($L.n). " }
                [void](& $Buf).Append((' ' * $L.pindent) + $mk); $L.cindent = $L.pindent + $mk.Length
                break
            }
            '^table$' {
                if ($close) {
                    if (-not $HS.tables.Count) { break }
                    $tb = $HS.tables[$HS.tables.Count - 1]; $HS.tables.RemoveAt($HS.tables.Count - 1)
                    if ($tb.cell) { $HS.bufs.RemoveAt($HS.bufs.Count - 1); $tb.row.Add($tb.cell.ToString()); $tb.cell = $null }
                    if ($tb.row -and $tb.row.Count) { $tb.rows.Add($tb.row) }; $tb.row = $null
                    $rows = @($tb.rows | Where-Object { $_.Count })
                    if (-not $rows.Count) { break }
                    $nc = ($rows | ForEach-Object { $_.Count } | Measure-Object -Maximum).Maximum
                    $fmt = { param($cells) $c = @($cells | ForEach-Object { (($_ -replace "\s*`n\s*", '<br>') -replace '(<br>)+$', '' -replace '^(<br>)+', '').Trim() }); while ($c.Count -lt $nc) { $c += '' }; '| ' + ($c -join ' | ') + ' |' }
                    $lines = New-Object System.Collections.Generic.List[string]
                    $lines.Add((& $fmt $rows[0])); $lines.Add('|' + ((1..$nc | ForEach-Object { '---' }) -join '|') + '|')
                    for ($ri = 1; $ri -lt $rows.Count; $ri++) { $lines.Add((& $fmt $rows[$ri])) }
                    if (& $inCell) { & $emit (($lines | Select-Object -Skip 2 | ForEach-Object { $_ }) -join ' ') $true; break }
                    & $blank
                    $ind = & $indent
                    [void](& $Buf).Append((($lines | ForEach-Object { $ind + $_ }) -join "`n"))
                    & $blank
                } else { $HS.tables.Add(@{ rows = (New-Object System.Collections.Generic.List[object]); row = $null; cell = $null }) }
                break
            }
            '^tr$' {
                if (-not $HS.tables.Count) { break }
                $tb = $HS.tables[$HS.tables.Count - 1]
                if ($tb.cell) { $HS.bufs.RemoveAt($HS.bufs.Count - 1); $tb.row.Add($tb.cell.ToString()); $tb.cell = $null }
                if ($tb.row -and $tb.row.Count) { $tb.rows.Add($tb.row) }
                $tb.row = $null; if (-not $close) { $tb.row = New-Object System.Collections.Generic.List[string] }
                break
            }
            '^(td|th)$' {
                if (-not $HS.tables.Count) { & $text ' '; break }
                $tb = $HS.tables[$HS.tables.Count - 1]
                if ($tb.cell) { & $closeInline ''; $HS.pend = ''; $HS.bufs.RemoveAt($HS.bufs.Count - 1); if (-not $tb.row) { $tb.row = New-Object System.Collections.Generic.List[string] }; $tb.row.Add($tb.cell.ToString()); $tb.cell = $null }
                if (-not $close) { if (-not $tb.row) { $tb.row = New-Object System.Collections.Generic.List[string] }; $tb.cell = New-Object System.Text.StringBuilder; $HS.bufs.Add($tb.cell) }
                break
            }
            '^a$' {
                if ($close) {
                    if (-not $HS.links.Count) { break }
                    $lk = $HS.links[$HS.links.Count - 1]; $HS.links.RemoveAt($HS.links.Count - 1)
                    if (-not $lk.href) { break }
                    if ($HS.pend.EndsWith('[')) { $HS.pend = $HS.pend.Substring(0, $HS.pend.Length - 1); $lbl = ($lk.href -split '[/\\]')[-1]; & $emit ('[' + (ConvertTo-MdEscaped $lbl $false) + '](' + $lk.href + ')') $true; break }
                    & $closeInline ('](' + $lk.href + ')')
                } else {
                    $hr = Get-HtmlAttr $attrs 'href'; if ($hr -match '^(?i)\s*(javascript|vbscript|data):') { $hr = '' }
                    $hr = $hr.Replace(' ', '%20').Replace('(', '%28').Replace(')', '%29')
                    $HS.links.Add(@{ href = $hr }); if ($hr) { & $openInline '[' }
                }
                break
            }
            '^img$' {
                $src = (Get-HtmlAttr $attrs 'src').Replace(' ', '%20').Replace('(', '%28').Replace(')', '%29'); if (-not $src -or $src -match '^(?i)(javascript|data):') { break }
                $alt = Get-HtmlAttr $attrs 'alt'; if (-not $alt) { $alt = ($src -split '[/\\?=]')[-1] }
                $alt = ($alt -replace '[\[\]\r\n]', ' ').Trim()
                & $emit ('![' + $alt + '](' + $src + ')') $true
                break
            }
            '^pre$' { if ($close) { $HS.pre = [Math]::Max(0, $HS.pre - 1); & $nl; [void](& $Buf).Append((& $indent) + '```'); & $blank } else { & $blank; [void](& $Buf).Append((& $indent) + '```' + "`n"); $HS.pre++ }; break }
            '^blockquote$' {
                if ($close) {
                    if ($HS.bufs.Count -le 1) { break }
                    $q = $HS.bufs[$HS.bufs.Count - 1].ToString().Trim(); $HS.bufs.RemoveAt($HS.bufs.Count - 1)
                    & $blank; [void](& $Buf).Append((($q -split "`n" | ForEach-Object { ('> ' + $_).TrimEnd() }) -join "`n")); & $blank
                } else { & $blank; $HS.bufs.Add((New-Object System.Text.StringBuilder)) }
                break
            }
            '^hr$' { & $blank; [void](& $Buf).Append('---'); & $blank; break }
            default { }
        }
    }
    while ($HS.bufs.Count -gt 1) { $x = $HS.bufs[$HS.bufs.Count - 1].ToString(); $HS.bufs.RemoveAt($HS.bufs.Count - 1); [void]$HS.bufs[0].Append($x) }
    $o = $HS.bufs[0].ToString()
    $o = [regex]::Replace($o, '(?m)^[ \t]+$', '')
    $o = [regex]::Replace($o, '(?m)^#{1,6}[ \t]*$\n?', '')
    $o = [regex]::Replace($o, '[ \t]+(?=\n\n|\n?$)', '')
    $o = [regex]::Replace($o, '\n{3,}', "`n`n")
    return $o.Trim("`n", ' ')
}
function Get-TextWords([string]$s) {
    # Word sequence of a text (letters / digits only) - used to prove a conversion kept every word in order.
    return @([regex]::Matches($s, '[\p{L}\p{N}]+') | ForEach-Object { $_.Value })
}

# ---------------------------------------------------------------- 1.1.9: CEBS API portal + API client credentials
function Get-ApiPortalPath {
    # config apiPortalPath (absolute, or relative to the kit), default: a sibling of the kit folder named cebs_icd_portal.
    $cfg = Get-KitConfig; $p = ''; if ($cfg.Contains('apiPortalPath')) { $p = [string]$cfg.apiPortalPath }
    if (-not $p) { return [System.IO.Path]::GetFullPath((Join-Path (Split-Path -Parent $script:KitRoot) 'cebs_icd_portal')) }
    $p = [Environment]::ExpandEnvironmentVariables($p)
    if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $script:KitRoot $p }
    return [System.IO.Path]::GetFullPath($p)
}
$script:ApiEnvNames = @('L1', 'L3', 'L4', 'L6')
function Get-ApiSecretNames {
    $o = @(); foreach ($b in @('CEBS_API_CLIENT_ID', 'CEBS_API_CLIENT_SECRET')) { $o += $b; foreach ($e in $script:ApiEnvNames) { $o += ($b + '_' + $e) } }
    return $o
}

# ---- 1.1.12: per-env API credentials in local\secrets\api.json (git-ignored; only Api-Case loads them)
function Get-ApiCredFile { return (Join-Kit 'local\secrets\api.json') }
# 1.1.16: credential stores never lose data. An agent ran Db-Query -Reset and the last env's removal wrote an empty store
#   ("{\r\n\r\n}", 6 bytes) over the user's saved connection. Now: a store that cannot be read / parsed stops the tool (no
#   silent empty store, no write after it); every write keeps local\secrets\<name>.json.bak1..bak3 (newest first) and goes
#   through a temp file; an empty store is never written over a non-empty one unless -AllowEmpty (the user's -ConfirmReset).
function Read-SecretStore([string]$p) {
    $h = [ordered]@{}
    if (-not (Test-Path -LiteralPath $p)) { return $h }
    $rel = Get-RelKit $p; $t = ''
    try { $t = [System.IO.File]::ReadAllText($p) } catch { throw "CRED STORE UNREADABLE: $rel could not be read ($($_.Exception.Message -replace '\s+', ' ')). Nothing was changed." }
    $fix = " Nothing was changed. The user restores the newest good copy ($rel.bak1 .. .bak3) or re-enters the values (-Reset -ConfirmReset, in their own terminal)."
    if (-not $t.Trim()) { throw "CRED STORE UNREADABLE: $rel is empty ($($t.Length) bytes).$fix" }
    $o = $null; try { $o = $t | ConvertFrom-Json } catch { throw "CRED STORE UNREADABLE: $rel is not valid JSON.$fix" }
    if ($null -eq $o -or $o -isnot [System.Management.Automation.PSCustomObject]) { throw "CRED STORE UNREADABLE: $rel is not a JSON object.$fix" }
    foreach ($pp in $o.PSObject.Properties) { $h[$pp.Name] = $pp.Value }
    return $h
}
function Write-SecretStore([string]$p, $st, [switch]$AllowEmpty) {
    $rel = Get-RelKit $p; $d = Split-Path $p -Parent; if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    $n = @($st.Keys).Count
    if (Test-Path -LiteralPath $p) {
        $oldN = -1; try { $oldN = @((Read-SecretStore $p).Keys).Count } catch { $oldN = -1 }
        if ($oldN -lt 0) { throw "REFUSED: $rel cannot be parsed - it is not overwritten (that would lose what it holds). The user restores $rel.bak1 or moves the file aside." }
        if ($n -eq 0 -and $oldN -gt 0 -and -not $AllowEmpty) { throw "REFUSED: an empty credential store would replace $rel ($oldN env(s)) - nothing was changed." }
        if ($oldN -gt 0) { for ($i = 2; $i -ge 1; $i--) { $a = "$p.bak$i"; if (Test-Path -LiteralPath $a) { Copy-Item -LiteralPath $a -Destination "$p.bak$($i + 1)" -Force } }; Copy-Item -LiteralPath $p -Destination "$p.bak1" -Force }
    }
    $tmp = "$p.tmp"; [System.IO.File]::WriteAllText($tmp, (([pscustomobject]$st) | ConvertTo-Json -Depth 6)); Move-Item -LiteralPath $tmp -Destination $p -Force
}
function Get-SecretStoreNote([string]$p) {
    # empty store but a backup with entries -> one line for the user (never the values)
    try { if (@((Read-SecretStore $p).Keys).Count -gt 0) { return '' } } catch { return '' }
    foreach ($i in 1..3) { $a = "$p.bak$i"; if (Test-Path -LiteralPath $a) { try { $bn = @((Read-SecretStore $a).Keys); if ($bn.Count) { return "NOTE: $(Get-RelKit $p) is empty but $(Get-RelKit $a) holds $($bn -join ', ') - the user may copy it back instead of re-entering." } } catch { } } }
    return ''
}
function Unprotect-CredValueEx([string]$v) {
    # 1.1.16: @{ ok; value } - a value that does not decrypt (DPAPI of another Windows user / PC, damaged text) is ok = $false,
    #   never '' that looks like "not set" (the popup would then overwrite a connection that is still there)
    if (-not $v) { return [pscustomobject]@{ ok = $true; value = '' } }
    try {
        if ($v.StartsWith('dpapi:')) { $s = ConvertTo-SecureString -String $v.Substring(6) -ErrorAction Stop; return [pscustomobject]@{ ok = $true; value = [System.Net.NetworkCredential]::new('', $s).Password } }
        if ($v.StartsWith('b64:')) { return [pscustomobject]@{ ok = $true; value = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($v.Substring(4))) } }
    } catch { }
    return [pscustomobject]@{ ok = $false; value = '' }
}
function Protect-CredValue([string]$v) {
    if (-not $v) { return '' }
    if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { return 'dpapi:' + (ConvertTo-SecureString -String $v -AsPlainText -Force | ConvertFrom-SecureString) }   # DPAPI, current user
    return 'b64:' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($v))
}
function Unprotect-CredValue([string]$v) {
    if (-not $v) { return '' }
    try {
        if ($v.StartsWith('dpapi:')) { $s = ConvertTo-SecureString -String $v.Substring(6); return [System.Net.NetworkCredential]::new('', $s).Password }
        if ($v.StartsWith('b64:')) { return [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($v.Substring(4))) }
    } catch { }
    return ''
}
function Read-ApiCredStore { return (Read-SecretStore (Get-ApiCredFile)) }
function Get-ApiCreds([string]$envName) {
    $st = Read-ApiCredStore; $e = $null; if ($st.Contains($envName)) { $e = $st[$envName] }
    function F($n) { if ($null -ne $e -and $e.PSObject.Properties[$n]) { return [string]$e.$n }; return '' }
    $r = @{ tokenUrl = (F 'tokenUrl'); _failed = @() }
    foreach ($k in @('clientId', 'clientSecret')) { $u = Unprotect-CredValueEx (F $k); $r[$k] = $u.value; if (-not $u.ok) { $r._failed += $k } }
    return $r
}
function Set-ApiCreds([string]$envName, [hashtable]$vals, [switch]$Reset) {
    $st = Read-ApiCredStore; $e = [ordered]@{}
    if (-not $Reset -and $st.Contains($envName)) { foreach ($pp in $st[$envName].PSObject.Properties) { $e[$pp.Name] = $pp.Value } }
    foreach ($k in @('clientId', 'clientSecret')) { if ($vals.ContainsKey($k) -and $vals[$k]) { $e[$k] = Protect-CredValue $vals[$k] } }
    if ($vals.ContainsKey('tokenUrl') -and $vals['tokenUrl']) { $e['tokenUrl'] = [string]$vals['tokenUrl'] }
    $st[$envName] = [pscustomobject]$e
    Write-SecretStore (Get-ApiCredFile) $st
}
function Clear-ApiCreds([string]$envName) { $st = Read-ApiCredStore; if ($st.Contains($envName)) { $st.Remove($envName); Write-SecretStore (Get-ApiCredFile) $st -AllowEmpty } }
function Read-ApiCredDialog([string]$envName, [string[]]$fields, [string]$tokenSuggest, [string]$Title = 'API credentials', [string]$StoreFile = 'local\secrets\api.json') {
    # One secure topmost form for exactly the missing fields; the secret box is masked. Returns a hashtable, $null if cancelled.
    # Tests (CEBS_TEST_ROOT set) answer from CEBS_TEST_CRED_ANSWERS (JSON) instead of a window.
    if ($env:CEBS_TEST_ROOT -and $env:CEBS_TEST_CRED_ANSWERS) { $a = $env:CEBS_TEST_CRED_ANSWERS | ConvertFrom-Json; $r = @{}; foreach ($f in $fields) { if ($a.PSObject.Properties[$f]) { $r[$f] = [string]$a.$f } }; return $r }
    if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) { return $null }
    try { Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop; if (-not [System.Windows.Forms.SystemInformation]::UserInteractive) { return $null } } catch { return $null }
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $lab = @{ clientId = 'Client ID'; clientSecret = 'Client secret'; tokenUrl = 'Token URL'; dbConnect = 'Connect string'; dbUser = 'DB user'; dbPassword = 'DB password' }
    $f = New-Object System.Windows.Forms.Form; $f.Text = "CEBS Agent Kit - $Title ($envName)"; $f.TopMost = $true; $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $h = New-Object System.Windows.Forms.Label; $h.Text = "Saved for $envName in $StoreFile (secret protected for your Windows user; never shown to agents or the chat). Need credentials? Contact Marshal Packard (marshal.packard@fedex.com)."; $h.SetBounds(14, 10, 470, 40)
    $f.Controls.Add($h); $y = 52; $boxes = @{}
    foreach ($k in $fields) {
        $l = New-Object System.Windows.Forms.Label; $l.Text = $lab[$k]; $l.SetBounds(14, $y + 3, 100, 20)
        $t = New-Object System.Windows.Forms.TextBox; $t.SetBounds(118, $y, 366, 24); if ($k -notin @('tokenUrl', 'dbConnect', 'dbUser')) { $t.UseSystemPasswordChar = $true } elseif ($tokenSuggest) { $t.Text = $tokenSuggest }
        $f.Controls.AddRange(@($l, $t)); $boxes[$k] = $t; $y += 34
        if ($k -eq 'dbConnect') { $hl = New-Object System.Windows.Forms.Label; $hl.Text = "Accepted: $script:DbConnectForms"; $hl.SetBounds(118, $y - 6, 366, 58); $f.Controls.Add($hl); $y += 56 }
    }
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = 'Save'; $ok.SetBounds(308, $y + 6, 84, 30); $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $cn = New-Object System.Windows.Forms.Button; $cn.Text = 'Cancel'; $cn.SetBounds(400, $y + 6, 84, 30); $cn.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $f.Controls.AddRange(@($ok, $cn)); $f.AcceptButton = $ok; $f.CancelButton = $cn; $f.ClientSize = New-Object System.Drawing.Size(500, ($y + 48))
    try {
        if ($f.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
        $r = @{}; foreach ($k in $fields) { $r[$k] = $boxes[$k].Text.Trim() }; return $r
    } finally { foreach ($b in $boxes.Values) { $b.Text = '' }; $f.Dispose() }
}

# ---- 1.1.14: shared UI gotchas (small recurring traps, e.g. "click the radio input, not its label") ----------------------
# local\gotchas.json (git-ignored, all agents on this PC) -> auto-loaded in the memory brief (capped) and mirrored to
# local\learn-outbox\gotchas.md so the user can share them (Share-Learnings -Approve merges into kb\howto\gotchas.md,
# which every kit then loads as team gotchas).
$script:GotchaMax = 60; $script:GotchaChars = 1500
function Get-GotchaFile { return (Join-Kit 'local\gotchas.json') }
function ConvertTo-GotchaKey([string]$t) { return ((($t.ToLowerInvariant()) -replace '[^a-z0-9]+', ' ').Trim()) }
function Read-Gotchas {
    $f = Get-GotchaFile; if (-not (Test-Path -LiteralPath $f)) { return @() }
    try { $j = [System.IO.File]::ReadAllText($f) | ConvertFrom-Json } catch { return @() }
    return @(@($j) | Where-Object { $_ -and $_.text })
}
function Write-Gotchas($list) {
    $l = @(@($list) | Sort-Object @{ e = { [int]$_.count }; Descending = $true }, @{ e = 'last'; Descending = $true } | Select-Object -First $script:GotchaMax)
    Write-TextFile (Get-GotchaFile) (ConvertTo-Json -InputObject @($l) -Depth 4)
}
function Get-TeamGotchas {
    $f = Join-Kit 'kb\howto\gotchas.md'; if (-not (Test-Path -LiteralPath $f)) { return @() }
    return @(((Read-TextFile $f) -split "`r?`n") | Where-Object { $_ -match '^\s*-\s+\S' } | ForEach-Object { ($_ -replace '^\s*-\s+', '').Trim() })
}
function Update-GotchaOutbox {
    $g = @(Read-Gotchas); $f = Join-Kit 'local\learn-outbox\gotchas.md'
    if (-not $g.Count) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force }; return }
    $t = "# Shared UI gotchas (CEBS agents)`nOne line each: the trap and what to do instead. Merged into kb\howto\gotchas.md when shared.`n`n" + ((@($g | ForEach-Object { "- [$($_.tag)] $($_.text)" })) -join "`n") + "`n"
    Write-TextFile $f $t
}
function Get-GotchaSection([int]$maxChars) {
    $lines = New-Object System.Collections.Generic.List[string]; $keys = @{}
    foreach ($x in @(Read-Gotchas | Sort-Object @{ e = { [int]$_.count }; Descending = $true }, @{ e = 'last'; Descending = $true })) { $k = ConvertTo-GotchaKey $x.text; if (-not $keys.ContainsKey($k)) { $keys[$k] = 1; $lines.Add("- [$($x.tag)] $($x.text)") } }
    foreach ($x in @(Get-TeamGotchas)) { $k = ConvertTo-GotchaKey ($x -replace '^\[[^\]]*\]\s*', ''); if (-not $keys.ContainsKey($k)) { $keys[$k] = 1; $lines.Add("- $x") } }
    if (-not $lines.Count) { return '' }
    $h = "Shared gotchas (all agents; apply them; hit a new one? tools\Memory.ps1 Gotcha -Agent <key> -Text `"<trap -> do this>`" at once):`n"
    $out = $h; $n = 0
    foreach ($l in $lines) { if (($out.Length + $l.Length + 1) -gt $maxChars) { break }; $out += $l + "`n"; $n++ }
    if ($n -lt $lines.Count) { $out += "- (+$($lines.Count - $n) more: tools\Memory.ps1 Gotcha)`n" }
    return $out
}

# ---- agent memory brief ------------------------------------------------------------------------------
# memory\agents\<role>\brief.json holds the agent's recent actions (high resolution) plus a rolled-up line per older action.
# Update-AgentBrief regenerates local\instructions\agent-memory.instructions.md (generated, git-ignored via local/*); the agent reads it on demand.
# Each role has its own section; an agent reads only its own. Caps keep it small (fast chat start).
$script:BriefMaxActions = 12; $script:BriefMaxRolled = 8; $script:BriefRoleChars = 3000; $script:BriefTotalChars = 12000
function Get-BriefPath([string]$k) { return (Join-Path (Join-Path (Get-AgentMemoryRoot) $k) 'brief.json') }
function Get-BriefFile { return (Join-Kit 'local\instructions\agent-memory.instructions.md') }
# 1.1.15: each role's section lives in its own file (local\memory-brief\<role>.md), linked from that role's agent file, so a
# session carries only its own role's memory (1.1.14 auto-loaded all 8 roles, up to 12000 chars, into every request).
function Get-RoleBriefFile([string]$k) { return (Join-Kit "local\memory-brief\$k.md") }
function Read-AgentBrief([string]$k) {
    $o = [ordered]@{ actions = @(); rolled = @() }
    $p = Get-BriefPath $k
    if (Test-Path -LiteralPath $p) {
        try { $j = (Read-TextFile $p) | ConvertFrom-Json } catch { $j = $null }
        if ($null -ne $j) {
            if ($j.PSObject.Properties['actions']) { $o.actions = @($j.actions | Where-Object { $_ }) }
            if ($j.PSObject.Properties['rolled']) { $o.rolled = @($j.rolled | Where-Object { $_ }) }
        }
    }
    return $o
}
function Format-BriefAction($a, [bool]$short) {
    function BF($o, [string]$n) { if ($null -ne $o -and $o.PSObject.Properties[$n] -and $o.$n) { return ([string]$o.$n -replace '\s+', ' ').Trim() }; return '' }
    $at = BF $a 'at'; $it = BF $a 'item'; $did = BF $a 'did'; $tg = BF $a 'target'; $rs = BF $a 'result'; $nx = BF $a 'next'; $st = BF $a 'step'
    if ($short) {
        $s = "$($at.Substring(0, [Math]::Min(16, $at.Length))) $(if ($it) { $it + ' ' })$(if ($did) { $did } else { $st })$(if ($rs) { ' -> ' + $rs })"
        if ($s.Length -gt 140) { $s = $s.Substring(0, 137) + '...' }
        return $s
    }
    $parts = @("$at"); if ($it) { $parts += "item $it" }; if ($st) { $parts += "step: $st" }; if ($did) { $parts += "did: $did" }
    if ($tg) { $parts += "on: $tg" }; if ($rs) { $parts += "result: $rs" }; if ($nx) { $parts += "next: $nx" }
    $s = ($parts -join ' | '); if ($s.Length -gt 300) { $s = $s.Substring(0, 297) + '...' }
    return $s
}
function Add-AgentAction([string]$k, [hashtable]$a) {
    # Append one action to the agent's brief (newest last); older ones roll up into one short line each.
    if (-not $k) { return }
    foreach ($n in @($a.Keys)) { $a[$n] = ((Hide-Secrets ([string]$a[$n])) -replace "`r", '' -replace '\s+', ' ').Trim() }
    $bad = $false; foreach ($v in @($a.Values)) { if ($v) { $t = Test-Sensitive $v; if ($t.Count) { $bad = $true } } }
    if ($bad) { return }
    if (-not $a.Contains('at') -or -not $a['at']) { $a['at'] = Get-NowStamp }
    $b = Read-AgentBrief $k
    $list = New-Object System.Collections.Generic.List[object]; foreach ($x in $b.actions) { $list.Add($x) }
    $list.Add([pscustomobject]$a)
    $rolled = New-Object System.Collections.Generic.List[string]; foreach ($x in $b.rolled) { $rolled.Add([string]$x) }
    while ($list.Count -gt $script:BriefMaxActions) { $rolled.Add((Format-BriefAction $list[0] $true)); $list.RemoveAt(0) }
    while ($rolled.Count -gt $script:BriefMaxRolled) { $rolled.RemoveAt(0) }
    $p = Get-BriefPath $k; Ensure-Dir (Split-Path $p -Parent) | Out-Null
    $ja = [object[]]$list.ToArray(); $jr = [string[]]$rolled.ToArray()
    $jo = New-Object psobject; $jo | Add-Member -NotePropertyName actions -NotePropertyValue $ja; $jo | Add-Member -NotePropertyName rolled -NotePropertyValue $jr
    Write-TextFile $p ($jo | ConvertTo-Json -Depth 4)
    Update-AgentBrief
}
$script:StateMaxChars = 900
function Get-AgentStateFile([string]$k) { return (Join-Path (Join-Path (Get-AgentMemoryRoot) $k) 'state.json') }
function Read-AgentState([string]$k) {
    $p = Get-AgentStateFile $k; if (-not (Test-Path -LiteralPath $p)) { return $null }
    try { return ([System.IO.File]::ReadAllText($p) | ConvertFrom-Json) } catch { return $null }
}
function Set-AgentState([string]$k, [string]$item, [string]$text) {
    # Returns '' when saved, else the reason it was refused. Secrets still redacted via Hide-Secrets.
    $t = Hide-Secrets (($text -replace '\s+', ' ').Trim())
    $ts = Test-Sensitive $t; if ($null -ne $ts -and $ts.Count -gt 0) { return 'the note looks like it holds a token or personal data - leave that out' }
    if ($t.Length -gt $script:StateMaxChars) { $t = $t.Substring(0, $script:StateMaxChars - 3) + '...' }
    $o = [pscustomobject]@{ updated = (Get-NowStamp); item = [string]$item; text = $t }
    $p = Get-AgentStateFile $k; Ensure-Dir (Split-Path $p -Parent) | Out-Null
    Write-TextFile $p ($o | ConvertTo-Json -Depth 3); return ''
}
function Get-AgentBriefSection([string]$k, [int]$maxChars) {
    $b = Read-AgentBrief $k
    $stt = Read-AgentState $k
    $mem = Read-TextFile (Join-Path (Join-Path (Get-AgentMemoryRoot) $k) 'memory.md')
    $bul = @(($mem -split "`r?`n") | Where-Object { $_ -match '^- ' })
    if (-not $bul.Count -and -not $b.actions.Count -and -not $b.rolled.Count -and -not $stt) { return '' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append("## $(Get-AgentLabel $k) ($k)`n`n")
    if ($stt) { [void]$sb.Append("### Current state (resume here; updated $($stt.updated))`n- " + $(if ($stt.item) { "$($stt.item): " } else { '' }) + [string]$stt.text + "`n`n") }
    [void]$sb.Append("### Summary (durable memory: lasting rules, facts, preferences; newest last)`n")
    $sum = New-Object System.Collections.Generic.List[string]; $used = 0
    for ($i = $bul.Count - 1; $i -ge 0; $i--) { $l = $bul[$i]; if ($l.Length -gt 220) { $l = $l.Substring(0, 217) + '...' }; if ($used + $l.Length -gt [int]($maxChars * 0.4)) { break }; $sum.Insert(0, $l); $used += $l.Length + 1 }
    if ($sum.Count) { [void]$sb.Append(($sum -join "`n") + "`n") } else { [void]$sb.Append("- (none yet)`n") }
    if ($bul.Count -gt $sum.Count) { [void]$sb.Append("- ($($bul.Count - $sum.Count) older bullets: Memory.ps1 Search-Memory)`n") }
    if ($b.rolled.Count) { [void]$sb.Append("- Earlier actions (rolled up): " + (@($b.rolled) -join '; ') + "`n") }
    [void]$sb.Append("`n### Recent actions (newest last)`n")
    $acts = @($b.actions | ForEach-Object { '- ' + (Format-BriefAction $_ $false) })
    $txt = $sb.ToString()
    $keep = New-Object System.Collections.Generic.List[string]; $len = $txt.Length
    for ($i = $acts.Count - 1; $i -ge 0; $i--) { if ($len + $acts[$i].Length + 1 -gt $maxChars -and $keep.Count) { break }; $keep.Insert(0, $acts[$i]); $len += $acts[$i].Length + 1 }
    if ($keep.Count) { $txt += ($keep -join "`n") + "`n" } else { $txt += "- (none yet)`n" }
    if ($txt.Length -gt $maxChars) { $txt = $txt.Substring(0, $maxChars) + "`n" }
    return $txt + "`n"
}
function Update-AgentBrief {
    # Regenerate the auto-loaded brief from every role's memory.md + brief.json. Never throws (a brief must not break a tool).
    try {
        $f = Get-BriefFile; $rd = Join-Kit 'local\memory-brief'; Ensure-Dir $rd | Out-Null; $have = @()
        foreach ($k in @($script:CebsAgents.Keys)) {
            $s = Get-AgentBriefSection $k $script:BriefRoleChars; $rf = Get-RoleBriefFile $k
            if ($s) { Write-TextFile $rf ("# Memory brief: $(Get-AgentLabel $k) (local, generated - do not edit; tools\Memory.ps1 and tools\Memory.ps1 rewrite it)`n`n" + $s); $have += $k }
            elseif (Test-Path -LiteralPath $rf) { Remove-Item -LiteralPath $rf -Force }
        }
        $hdr = "---`napplyTo: '**'`ndescription: 'CEBS shared memory brief (local, generated): Pega URLs, shared gotchas, where each role''s own memory is.'`n---`n" +
            "# Agent memory brief (local, auto-loaded - do not edit; tools\Memory.ps1 and tools\Memory.ps1 rewrite it)`n`n" +
            "Shared part only. Your OWN role's memory (local/memory-brief/<your role key>.md) is read on demand: open that one file once.`n" +
            " Never read other roles' files. Search full memory (Memory.ps1 Search-Memory /`n" +
            "Get-Context) only when your brief lacks what you need.`n`n"
        try {
            $c = Get-KitConfig; $u = @(); $seenU = @()
            if ($c.pegaUrls) { foreach ($pp in @($c.pegaUrls.PSObject.Properties | Sort-Object Name)) { $seenU += [string]$pp.Value; $u += ('- Pega ' + $pp.Name + ': ' + (Hide-Secrets ([string]$pp.Value)) + $(if ($pp.Name -eq $c.pegaEnv) { ' (default)' } else { '' })) } }
            foreach ($n in @('devStudioUrl', 'pegaPortalUrl')) { if ($c.Contains($n) -and [string]$c[$n] -and $seenU -notcontains [string]$c[$n]) { $u += ('- ' + $n + ': ' + (Hide-Secrets ([string]$c[$n]))) } }
            if ($u.Count) { $hdr += "Pega environment URLs (saved per env; browse first with browser_navigate; an env not listed = ask the user once: tools\Memory.ps1 Pega-Url -Env <L1-L6>):`n" + ($u -join "`n") + "`n`n" }
            else { $hdr += "Pega environment URLs: none saved yet. Ask the user which env (L1-L6), then tools\Memory.ps1 Pega-Url -Env <L?> (popup; saved once, reused). Never guess a host.`n`n" }
        } catch { }
        try { $gs = Get-GotchaSection $script:GotchaChars; if ($gs) { $hdr += $gs + "`n" } } catch { }
        $body = $(if ($have.Count) { "Role memory files: " + (($have | ForEach-Object { "local/memory-brief/$_.md" }) -join ', ') + "`n" } else { "(no agent memory yet)`n" })
        $all = $hdr + $body; if ($all.Length -gt $script:BriefTotalChars) { $all = $all.Substring(0, $script:BriefTotalChars) + "`n[brief truncated]`n" }
        Ensure-Dir (Split-Path $f -Parent) | Out-Null
        Write-TextFile $f $all
    } catch { [Console]::Error.WriteLine("[Brief] not updated: $($_.Exception.Message)") }
}

# ---- 1.1.13: read-only Oracle SQL (tools\Db-Query.ps1) ------------------------------------------------------------------
# Credentials per env in local\secrets\db.json (git-ignored; DPAPI on Windows; only Db-Query loads them).
# ---- local config.json (copy of config.example.json, gitignored) + optional leftover credentials.json + Pega login store
function Get-KitUserConfigFile {
    foreach ($rel in @('config.json', 'local\config.json')) {
        $p = Join-Kit $rel
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return ''
}
function Get-LegacyCredentialFile {
    foreach ($rel in @('credentials.json', 'local\credentials.json')) {
        $p = Join-Kit $rel
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return ''
}
function Get-KitCredentialFile {
    # Backward-compatible name: the user's local config, else a leftover credentials.json.
    $p = Get-KitUserConfigFile
    if ($p) { return $p }
    return (Get-LegacyCredentialFile)
}
function Test-CredPlaceholder([string]$v) {
    if ($null -eq $v) { return $true }
    $s = ([string]$v).Trim()
    if ($s -eq '') { return $true }
    if ($s -match '(?i)^(your[_-]|changeme|todo\b|tbd\b|placeholder|<[^>]*>|x{3,}|PASTE )') { return $true }
    return $false
}
function Read-JsonObjectFile([string]$p) {
    if (-not $p -or -not (Test-Path -LiteralPath $p)) { return $null }
    $rel = Get-RelKit $p; $t = ''
    try { $t = [System.IO.File]::ReadAllText($p) } catch { throw "CONFIG UNREADABLE: $rel could not be read ($($_.Exception.Message -replace '\s+', ' ')). Nothing was changed." }
    $o = $null; try { $o = $t | ConvertFrom-Json } catch { throw "CONFIG UNREADABLE: $rel is not valid JSON. Fix the file (a trailing comma is a common cause)." }
    return $o
}
function Add-ObjectProp($o, [string]$name, $val) {
    if ($null -eq $o) { $o = [pscustomobject]@{} }
    $o | Add-Member -NotePropertyName $name -NotePropertyValue $val -Force
    return $o
}
function Read-KitCredentials {
    # Unified view of secret-bearing sections from merged kit config, with leftover credentials.json as fallback.
    $cfg = $null; try { $cfg = Get-KitConfig } catch { $cfg = $null }
    $legacyPath = Get-LegacyCredentialFile
    $legacy = $null
    if ($legacyPath) { $legacy = Read-JsonObjectFile $legacyPath }
    $key = ''
    $cfPath = Get-KitUserConfigFile
    if ($cfPath) { $key += $cfPath + ':' + (Get-Item -LiteralPath $cfPath).LastWriteTimeUtc.Ticks }
    if ($legacyPath) { $key += '|' + $legacyPath + ':' + (Get-Item -LiteralPath $legacyPath).LastWriteTimeUtc.Ticks }
    if ($key -and $script:KitCredPath -eq $key -and $null -ne $script:KitCredCache) { return $script:KitCredCache }
    $o = [pscustomobject]@{}
    foreach ($sec in @('environments', 'pegaLogin', 'dynatrace', 'versionOne', 'octane', 'cebsApi', 'db')) {
        $val = $null
        if ($null -ne $cfg -and $cfg.Contains($sec) -and $null -ne $cfg[$sec]) { $val = $cfg[$sec] }
        elseif ($null -ne $legacy -and $legacy.PSObject.Properties[$sec]) { $val = $legacy.$sec }
        if ($null -ne $val) { $o = Add-ObjectProp $o $sec $val }
    }
    # If environments exist, prefer them; still keep a synthesized db object for older readers.
    if ($o.PSObject.Properties['environments'] -and $null -ne $o.environments) {
        $db = $null
        if ($o.PSObject.Properties['db'] -and $null -ne $o.db) { $db = $o.db }
        else { $db = [pscustomobject]@{} }
        foreach ($en in @('L1', 'L2', 'L3', 'L4', 'L5', 'L6')) {
            if (-not $o.environments.PSObject.Properties[$en] -or $null -eq $o.environments.$en) { continue }
            $ev = $o.environments.$en
            if ($ev.PSObject.Properties['db'] -and $null -ne $ev.db) { $db = Add-ObjectProp $db $en $ev.db }
        }
        $o = Add-ObjectProp $o 'db' $db
    }
    # Overlay leftover credentials.json values only when the config field is empty (cheap backward compat).
    if ($null -ne $legacy) {
        foreach ($sec in @('dynatrace', 'versionOne', 'octane', 'cebsApi', 'pegaLogin', 'db')) {
            if (-not $legacy.PSObject.Properties[$sec] -or $null -eq $legacy.$sec) { continue }
            if (-not $o.PSObject.Properties[$sec] -or $null -eq $o.$sec) { $o = Add-ObjectProp $o $sec $legacy.$sec; continue }
        }
    }
    $script:KitCredPath = $key
    $script:KitCredCache = $o
    return $o
}
function Get-CredProp($obj, [string]$name) {
    if ($null -eq $obj) { return '' }
    $pp = $obj.PSObject.Properties[$name]
    if (-not $pp -or $null -eq $pp.Value) { return '' }
    $v = [string]$pp.Value
    if (Test-CredPlaceholder $v) { return '' }
    return $v.Trim()
}
function Get-UserSecretFromFile([string]$n) {
    $cf = $null; try { $cf = Read-KitCredentials } catch { return '' }
    if ($null -eq $cf) { return '' }
    switch -Regex ($n) {
        '^V1_TOKEN$' { return (Get-CredProp $cf.versionOne 'token') }
        '^DT_TOKEN$' { return (Get-CredProp $cf.dynatrace 'classicToken') }
        '^DT_PLATFORM_TOKEN$' { return (Get-CredProp $cf.dynatrace 'platformToken') }
        '^DT_CLIENT_ID$' { return (Get-CredProp $cf.dynatrace 'oauthClientId') }
        '^DT_CLIENT_SECRET$' { return (Get-CredProp $cf.dynatrace 'oauthClientSecret') }
        '^OCTANE_CLIENT_ID$' { return (Get-CredProp $cf.octane 'clientId') }
        '^OCTANE_CLIENT_SECRET$' { return (Get-CredProp $cf.octane 'clientSecret') }
        '^CEBS_API_CLIENT_ID_([A-Z0-9]+)$' {
            $e = $Matches[1]; $sec = $null
            if ($cf.cebsApi -and $cf.cebsApi.PSObject.Properties[$e]) { $sec = $cf.cebsApi.$e }
            return (Get-CredProp $sec 'clientId')
        }
        '^CEBS_API_CLIENT_SECRET_([A-Z0-9]+)$' {
            $e = $Matches[1]; $sec = $null
            if ($cf.cebsApi -and $cf.cebsApi.PSObject.Properties[$e]) { $sec = $cf.cebsApi.$e }
            return (Get-CredProp $sec 'clientSecret')
        }
        '^CEBS_API_CLIENT_ID$' { return (Get-CredProp $cf.cebsApi 'clientId') }
        '^CEBS_API_CLIENT_SECRET$' { return (Get-CredProp $cf.cebsApi 'clientSecret') }
    }
    return ''
}
function Get-V1TokenFile { return (Join-Kit 'local\secrets\v1.json') }
function Get-V1TokenStored {
    $r = @{ token = ''; _failed = @() }
    $p = Get-V1TokenFile
    if (-not (Test-Path -LiteralPath $p)) { return $r }
    try {
        $st = Read-SecretStore $p
        $raw = ''
        if ($st.Contains('token')) { $raw = [string]$st['token'] }
        if ($raw) {
            $u = Unprotect-CredValueEx $raw
            $r.token = $u.value
            if (-not $u.ok) { $r._failed += 'token' }
        }
    } catch { throw }
    return $r
}
function Set-V1TokenStored([string]$token) {
    $st = @{}; if (Test-Path -LiteralPath (Get-V1TokenFile)) { try { $st = Read-SecretStore (Get-V1TokenFile) } catch { $st = [ordered]@{} } }
    if ($st -isnot [System.Collections.IDictionary]) { $h = [ordered]@{}; if ($st.PSObject) { foreach ($pp in $st.PSObject.Properties) { $h[$pp.Name] = $pp.Value } }; $st = $h }
    $st['token'] = Protect-CredValue $token
    Write-SecretStore (Get-V1TokenFile) $st
}
function Clear-V1TokenStored {
    $p = Get-V1TokenFile
    if (Test-Path -LiteralPath $p) {
        $st = [ordered]@{}
        Write-SecretStore $p $st -AllowEmpty
    }
}
function Get-UserSecret([string]$n) {
    # config.json first (placeholders count as unset). Silent read-only fallback: env, then DPAPI store.
    try {
        $v = Get-UserSecretFromFile $n
        if ($v) { return $v }
    } catch { }
    foreach ($sc in @('Process', 'User')) {
        $v = $null; try { $v = [Environment]::GetEnvironmentVariable($n, $sc) } catch { }
        if ($v) { return $v }
    }
    if ($n -eq 'V1_TOKEN') {
        try {
            $s = Get-V1TokenStored
            if (@($s._failed).Count) { return '' }
            if ($s.token) { return $s.token }
        } catch { }
    }
    return ''
}
function Get-DbEnvDefaults {
    # Non-secret L1/L3/L4/L6 read-only connect strings and user. Password is never defaulted.
    $r = @{
        user = 'CASEEBS_DEV_RO_APP'
        connect = @{
            L1 = 'jdbc:oracle:thin:@ldap://eusoud.prod.fedex.com/CEBS_SB_56_S1,cn=OracleContext'
            L3 = 'jdbc:oracle:thin:@ldap://eusoud.prod.fedex.com/CASEEBS_SB_01,cn=OracleContext'
            L4 = 'jdbc:oracle:thin:@ldap://eusoud.prod.fedex.com/CEBS_PERM_01_ATL_S1,cn=OracleContext'
            L6 = 'jdbc:oracle:thin:@ldap://eusoud.prod.fedex.com/cebs_dev_26_s1,cn=OracleContext'
        }
    }
    $cfg = $null; try { $cfg = Get-KitConfig } catch { return $r }
    if ($null -ne $cfg -and $cfg.Contains('dbDefaults') -and $null -ne $cfg.dbDefaults) {
        $d = $cfg.dbDefaults
        $u = Get-CredProp $d 'user'; if ($u) { $r.user = $u }
        foreach ($e in @('L1', 'L3', 'L4', 'L6')) {
            if ($d.PSObject.Properties[$e] -and $d.$e) {
                $c = Get-CredProp $d.$e 'connect'
                if ($c) { $r.connect[$e] = $c }
            }
        }
    }
    if ($null -ne $cfg -and $cfg.Contains('environments') -and $null -ne $cfg.environments) {
        foreach ($e in @('L1', 'L2', 'L3', 'L4', 'L5', 'L6')) {
            if (-not $cfg.environments.PSObject.Properties[$e] -or $null -eq $cfg.environments.$e) { continue }
            $ev = $cfg.environments.$e
            if (-not $ev.PSObject.Properties['db'] -or $null -eq $ev.db) { continue }
            $u = Get-CredProp $ev.db 'user'; if ($u) { $r.user = $u }
            $c = Get-CredProp $ev.db 'connect'; if ($c) { $r.connect[$e] = $c }
        }
    }
    return $r
}
function Get-CredFileDb([string]$envName) {
    $dfl = Get-DbEnvDefaults
    $r = @{ dbConnect = ''; dbUser = ''; dbPassword = ''; driverPath = ''; driverVersion = '' }
    if ($envName -and $dfl.connect.Contains($envName) -and $dfl.connect[$envName]) { $r.dbConnect = [string]$dfl.connect[$envName] }
    if ($envName -and $r.dbConnect -and $dfl.user) { $r.dbUser = [string]$dfl.user }
    $cf = $null; try { $cf = Read-KitCredentials } catch { return $r }
    if ($null -eq $cf -or -not $cf.PSObject.Properties['db'] -or $null -eq $cf.db) { return $r }
    $db = $cf.db
    $dp = Get-CredProp $db 'driverPath'; if ($dp) { $r.driverPath = $dp }
    $dv = Get-CredProp $db 'driverVersion'; if ($dv) { $r.driverVersion = $dv }
    $e = $null; if ($envName -and $db.PSObject.Properties[$envName]) { $e = $db.$envName }
    if ($null -eq $e) { return $r }
    $u = Get-CredProp $e 'user'; if ($u) { $r.dbUser = $u }
    $r.dbPassword = Get-CredProp $e 'password'
    $cs = Get-CredProp $e 'connect'
    if (-not $cs) {
        $h = Get-CredProp $e 'host'
        $port = Get-CredProp $e 'port'; if (-not $port) { $port = '1521' }
        $sid = Get-CredProp $e 'sid'
        $svc = Get-CredProp $e 'service'
        if ($h -and $sid) { $cs = ($h + ':' + $port + ':' + $sid) }
        elseif ($h -and $svc) { $cs = ($h + ':' + $port + '/' + $svc) }
    }
    if ($cs) { $r.dbConnect = $cs }
    return $r
}
function Get-DtSegmentDefaults {
    # Non-secret NPE pcf-fedex-eai segment. Used when config.json leaves the fields blank.
    $cfg = Get-KitConfig
    function Pick([string]$cfgName, [string]$fallback) {
        if ($cfg.Contains($cfgName) -and [string]$cfg[$cfgName]) { return [string]$cfg[$cfgName] }
        return $fallback
    }
    return @{
        tenantUrl = (Pick 'dtBaseUrl' 'https://luh09093.apps.dynatrace.com')
        environmentName = (Pick 'dtEnvironmentName' 'NPE-FEC-FullStack')
        segmentName = (Pick 'dtSegmentName' 'pcf-fedex-eai')
        segmentId = (Pick 'dtSegmentId' 'lwSJGCYMwZt')
        segmentVariable = (Pick 'dtSegmentVariable' 'label')
        segmentValue = (Pick 'dtSegmentValue' '3534799')
    }
}
function Get-CredFileDynatrace {
    $dfl = Get-DtSegmentDefaults
    $r = @{
        tenantUrl = $dfl.tenantUrl
        environmentName = $dfl.environmentName
        accountUuid = ''
        segmentName = $dfl.segmentName
        segmentId = $dfl.segmentId
        segmentVariable = $dfl.segmentVariable
        segmentValue = $dfl.segmentValue
        hosts = @{}
    }
    $cf = $null; try { $cf = Read-KitCredentials } catch { return $r }
    if ($null -eq $cf -or -not $cf.PSObject.Properties['dynatrace'] -or $null -eq $cf.dynatrace) { return $r }
    $d = $cf.dynatrace
    foreach ($k in @('tenantUrl', 'environmentName', 'accountUuid', 'segmentName', 'segmentId', 'segmentVariable', 'segmentValue')) {
        $v = Get-CredProp $d $k
        if ($v) { $r[$k] = $v }
    }
    if ($d.PSObject.Properties['hosts'] -and $d.hosts) {
        foreach ($pp in $d.hosts.PSObject.Properties) { $v = Get-CredProp $d.hosts $pp.Name; if ($v) { $r.hosts[$pp.Name] = $v } }
    }
    return $r
}
function Get-DtFilterSegmentsJson($seg) {
    # Raw JSON array for query:execute filterSegments. Built by hand so PS 5.1 ConvertTo-Json cannot flatten single-element arrays.
    if ($null -eq $seg -or -not $seg.segmentId) { return '' }
    function J([string]$s) { if ($null -eq $s) { return '' }; return (($s -replace '\\', '\\\\') -replace '"', '\"') }
    $o = '{"id":"' + (J $seg.segmentId) + '"'
    if ($seg.segmentVariable -and $seg.segmentValue) {
        $o += ',"variables":[{"name":"' + (J $seg.segmentVariable) + '","values":["' + (J $seg.segmentValue) + '"]}]'
    }
    $o += '}'
    return ('[' + $o + ']')
}
function Add-JsonProperty([string]$json, [string]$name, [string]$valueJson) {
    if (-not $json -or -not $valueJson) { return $json }
    $t = $json.Trim()
    if (-not $t.EndsWith('}')) { return $json }
    return ($t.Substring(0, $t.Length - 1) + ',"' + $name + '":' + $valueJson + '}')
}
function Get-PegaCredFile { return (Join-Kit 'local\secrets\pega.json') }
function Read-PegaCredStore { return (Read-SecretStore (Get-PegaCredFile)) }
function Get-PegaLoginFromConfig {
    $r = @{ user = ''; password = '' }
    $cf = $null; try { $cf = Read-KitCredentials } catch { return $r }
    if ($null -eq $cf) { return $r }
    $sec = $null
    if ($cf.PSObject.Properties['pegaLogin'] -and $null -ne $cf.pegaLogin) { $sec = $cf.pegaLogin }
    if ($null -eq $sec) { return $r }
    $u = Get-CredProp $sec 'username'; if (-not $u) { $u = Get-CredProp $sec 'user' }
    $r.user = $u
    $r.password = Get-CredProp $sec 'password'
    return $r
}
function Get-PegaCreds {
    param([string]$envName = '', [switch]$Exact)
    $r = @{ user = ''; password = ''; _failed = @() }
    # config.json pegaLogin is primary. Silent read-only fallback: existing DPAPI store (no writes, no prompts).
    if (-not $Exact) {
        try {
            $f = Get-PegaLoginFromConfig
            if ($f.user) { $r.user = $f.user }
            if ($f.password) { $r.password = $f.password }
        } catch { }
    }
    if ($r.user -and $r.password) { return $r }
    $st = $null
    try { $st = Read-PegaCredStore } catch { $st = $null }
    function Unlock-Pega($src, $into) {
        if ($null -eq $src) { return }
        foreach ($k in @('user', 'password')) {
            if ($into[$k]) { continue }
            $raw = ''
            if ($src -is [hashtable] -and $src.Contains($k)) { $raw = [string]$src[$k] }
            elseif ($src.PSObject.Properties[$k]) { $raw = [string]$src.$k }
            if ($raw) {
                $u = Unprotect-CredValueEx $raw
                $into[$k] = $u.value
                if (-not $u.ok) { $into._failed += $k }
            }
        }
    }
    if ($null -ne $st) {
        if ($envName -and $st.Contains($envName)) { Unlock-Pega $st[$envName] $r }
        elseif (-not $Exact) { Unlock-Pega $st $r }
    }
    return $r
}
function Set-PegaCreds([string]$envName, [hashtable]$vals, [switch]$Reset) {
    $st = Read-PegaCredStore
    if ($envName) {
        $e = [ordered]@{}
        if (-not $Reset -and $st.Contains($envName) -and $null -ne $st[$envName]) {
            foreach ($pp in $st[$envName].PSObject.Properties) { $e[$pp.Name] = $pp.Value }
        }
        foreach ($k in @('user', 'password')) { if ($vals.ContainsKey($k) -and $vals[$k]) { $e[$k] = Protect-CredValue $vals[$k] } }
        $st[$envName] = [pscustomobject]$e
    } else {
        foreach ($k in @('user', 'password')) { if ($vals.ContainsKey($k) -and $vals[$k]) { $st[$k] = Protect-CredValue $vals[$k] } }
    }
    Write-SecretStore (Get-PegaCredFile) $st
}
function Clear-PegaCreds([string]$envName) {
    $st = Read-PegaCredStore
    if ($envName) { if ($st.Contains($envName)) { $st.Remove($envName) } }
    else { foreach ($k in @('user', 'password')) { if ($st.Contains($k)) { $st.Remove($k) } } }
    Write-SecretStore (Get-PegaCredFile) $st -AllowEmpty
}

$script:DbEnvNames = @('L1', 'L2', 'L3', 'L4', 'L5', 'L6')
function Get-DbCredFile { return (Join-Kit 'local\secrets\db.json') }
function Read-DbCredStore { return (Read-SecretStore (Get-DbCredFile)) }
function Get-DbCreds([string]$envName) {
    $r = @{ dbConnect = ''; dbUser = ''; dbPassword = ''; _failed = @() }
    $storeErr = $null
    try {
        $st = Read-DbCredStore; $e = $null; if ($st.Contains($envName)) { $e = $st[$envName] }
        foreach ($k in @('dbConnect', 'dbUser', 'dbPassword')) {
            $v = ''
            if ($null -ne $e -and $e.PSObject.Properties[$k]) { $u = Unprotect-CredValueEx ([string]$e.$k); $v = $u.value; if (-not $u.ok) { $r._failed += $k } }
            $r[$k] = $v
        }
    } catch { $storeErr = $_.Exception.Message }
    try {
        $f = Get-CredFileDb $envName
        if ($f) {
            foreach ($k in @('dbConnect', 'dbUser', 'dbPassword')) {
                if ($f[$k]) { $r[$k] = $f[$k]; $r._failed = @($r._failed | Where-Object { $_ -ne $k }) }
            }
        }
    } catch { }
    if ($storeErr -and -not ($r.dbConnect -and $r.dbUser -and $r.dbPassword)) { throw $storeErr }
    return $r
}
function Set-DbCreds([string]$envName, [hashtable]$vals, [switch]$Reset) {
    $st = Read-DbCredStore; $e = [ordered]@{}
    if (-not $Reset -and $st.Contains($envName)) { foreach ($pp in $st[$envName].PSObject.Properties) { $e[$pp.Name] = $pp.Value } }
    foreach ($k in @('dbConnect', 'dbUser', 'dbPassword')) { if ($vals.ContainsKey($k) -and $vals[$k]) { $e[$k] = Protect-CredValue $vals[$k] } }   # all three protected
    $st[$envName] = [pscustomobject]$e
    Write-SecretStore (Get-DbCredFile) $st
}
function Clear-DbCreds([string]$envName) { $st = Read-DbCredStore; if ($st.Contains($envName)) { $st.Remove($envName); Write-SecretStore (Get-DbCredFile) $st -AllowEmpty } }
# 1.1.16: connect string forms. The user pasted SQL Developer's form on the laptop and ODP.NET answered ORA-12550 ("Connect
#   address parsing syntax error"): CEBS connections resolve through LDAP (ldap://<directory>/<service>,cn=OracleContext).
$script:DbConnectForms = 'host:port/service | //host:port/service | host:port:SID | jdbc:oracle:thin:@<any of these> | (DESCRIPTION=...) TNS descriptor | ldap://<directory host>[:389]/<service>,cn=OracleContext[,dc=...] (as in SQL Developer) | a TNS alias'
function Get-DescriptorTargets([string]$d) {
    return [pscustomobject]@{ hosts = @([regex]::Matches($d, '(?i)\(\s*HOST\s*=\s*([^)\s]+)') | ForEach-Object { $_.Groups[1].Value }); services = @([regex]::Matches($d, '(?i)\(\s*(SERVICE_NAME|SID)\s*=\s*([^)\s]+)') | ForEach-Object { $_.Groups[2].Value }) }
}
function ConvertTo-OracleDataSource([string]$cs) {
    # -> ok, kind (the detected form - safe to print; never the value), ds (ODP.NET Data Source), hosts, services, ldap, why
    $o = [ordered]@{ ok = $false; kind = ''; ds = ''; hosts = @(); services = @(); ldap = $null; why = '' }
    $s = ([string]$cs).Trim().Trim('"').Trim()
    if (-not $s) { $o.kind = 'empty'; $o.why = 'no connect string'; return [pscustomobject]$o }
    $pre = ''
    if ($s -match '^(?i)jdbc:oracle:(thin|oci):') { $pre = 'jdbc '; $s = ($s -replace '^(?i)jdbc:oracle:(thin|oci):', '').Trim().TrimStart('@').Trim() }
    elseif ($s.StartsWith('@')) { $s = $s.Substring(1).Trim() }
    if ($s -match '^(?i)ldaps?://') {
        $first = ($s -split '\s+')[0]
        $m = [regex]::Match($first, '^(?i)(ldaps?)://([A-Za-z0-9.-]+)(?::(\d{1,5}))?/([^,/\s]+)((?:,[A-Za-z]+=[^,\s]+)*)/?$')
        if (-not $m.Success) { $o.kind = $pre + 'LDAP URL (not parsed)'; $o.why = 'expected ldap://<directory host>[:port]/<service>,cn=OracleContext[,dc=...]'; return [pscustomobject]$o }
        $svc = $m.Groups[4].Value -replace '^(?i)cn=', ''; $base = $m.Groups[5].Value.TrimStart(','); if (-not $base) { $base = 'cn=OracleContext' }
        if ($svc -notmatch '^[A-Za-z0-9_.$#-]+$') { $o.kind = $pre + 'LDAP URL'; $o.why = 'the service name has characters an LDAP lookup cannot take'; return [pscustomobject]$o }
        $ssl = ($m.Groups[1].Value -ieq 'ldaps'); $port = $(if ($m.Groups[3].Success) { [int]$m.Groups[3].Value } elseif ($ssl) { 636 } else { 389 })
        $o.kind = $pre + 'LDAP URL'; $o.ok = $true; $o.services = @($svc)
        $o.ldap = [pscustomobject]@{ host = $m.Groups[2].Value; port = $port; ssl = $ssl; base = $base; service = $svc }
        return [pscustomobject]$o
    }
    if ($s.StartsWith('(')) {
        $dep = 0; $bad = $false; foreach ($ch in $s.ToCharArray()) { if ($ch -eq '(') { $dep++ } elseif ($ch -eq ')') { $dep--; if ($dep -lt 0) { $bad = $true } } }
        if ($bad -or $dep -ne 0) { $o.kind = $pre + 'TNS descriptor (unbalanced parentheses)'; $o.why = 'parentheses do not match'; return [pscustomobject]$o }
        if ($s -notmatch '(?i)\(\s*DESCRIPTION(_LIST)?\s*=') { $o.kind = $pre + 'parenthesised text without DESCRIPTION'; $o.why = 'not a TNS descriptor'; return [pscustomobject]$o }
        $tg = Get-DescriptorTargets $s; $o.kind = $pre + 'TNS descriptor'; $o.ok = $true; $o.ds = $s; $o.hosts = $tg.hosts; $o.services = $tg.services
        return [pscustomobject]$o
    }
    $s2 = $s -replace '^//', ''
    $m = [regex]::Match($s2, '^([A-Za-z0-9.-]+)(?::(\d{1,5}))?/([A-Za-z0-9_.$#-]+)(:[A-Za-z]+)?(/[A-Za-z0-9_.$#-]+)?$')
    if ($m.Success) { $o.kind = $pre + 'host:port/service'; $o.ok = $true; $o.ds = $s2; $o.hosts = @($m.Groups[1].Value); $o.services = @($m.Groups[3].Value); return [pscustomobject]$o }
    $m = [regex]::Match($s2, '^([A-Za-z0-9.-]+):(\d{1,5}):([A-Za-z0-9_.$#-]+)$')
    if ($m.Success) { $o.kind = $pre + 'host:port:SID'; $o.ok = $true; $o.ds = "(DESCRIPTION=(ADDRESS=(PROTOCOL=TCP)(HOST=$($m.Groups[1].Value))(PORT=$($m.Groups[2].Value)))(CONNECT_DATA=(SID=$($m.Groups[3].Value))))"; $o.hosts = @($m.Groups[1].Value); $o.services = @($m.Groups[3].Value); return [pscustomobject]$o }
    if (-not $pre -and $s2 -match '^[A-Za-z][A-Za-z0-9_.$#-]*$') { $o.kind = 'TNS alias (needs tnsnames.ora / TNS_ADMIN)'; $o.ok = $true; $o.ds = $s2; $o.services = @($s2); return [pscustomobject]$o }
    $k = 'unrecognised text'
    if ($s -match '^(?i)([a-z][a-z0-9+.-]*)://') { $k = "URL with scheme '$($Matches[1].ToLowerInvariant())'" }
    elseif ($s -match '(?i)^(user id|password|data source)\s*=|;') { $k = 'connection-string key=value text' }
    elseif ($s -match '\s') { $k = 'text with spaces' }
    elseif ($s -match '^[^/]+:\d+$') { $k = 'host:port without a service' }
    $o.kind = $pre + $k; $o.why = 'not an accepted form'
    return [pscustomobject]$o
}
function Resolve-OracleLdap($l) {
    # read-only, as SQL Developer does: anonymous bind, base <cn=OracleContext[,dc=..]>, filter (cn=<service>), attribute
    #   orclNetDescString -> the TNS descriptor. $null = System.DirectoryServices.Protocols not available (caller: ldap.ora).
    if ($env:CEBS_TEST_ROOT -and $env:CEBS_TEST_LDAP_MOCK) {
        if ($env:CEBS_TEST_LDAP_LOG) { [System.IO.File]::WriteAllText($env:CEBS_TEST_LDAP_LOG, "bind=anonymous host=$($l.host) port=$($l.port) base=$($l.base) filter=(cn=$($l.service)) attr=orclNetDescString") }
        $mk = [System.IO.File]::ReadAllText($env:CEBS_TEST_LDAP_MOCK) | ConvertFrom-Json; $pp = $mk.PSObject.Properties[$l.service.ToUpperInvariant()]
        if ($pp) { return [string]$pp.Value }; throw "no orclNetDescString for (cn=<service>) under $($l.base)"
    }
    try { Add-Type -AssemblyName System.DirectoryServices.Protocols -ErrorAction Stop } catch { return $null }
    $c = New-Object System.DirectoryServices.Protocols.LdapConnection((New-Object System.DirectoryServices.Protocols.LdapDirectoryIdentifier($l.host, [int]$l.port)))
    try {
        $c.AuthType = [System.DirectoryServices.Protocols.AuthType]::Anonymous; $c.SessionOptions.ProtocolVersion = 3; if ($l.ssl) { $c.SessionOptions.SecureSocketLayer = $true }
        $c.Timeout = [TimeSpan]::FromSeconds(15); $c.Bind()
        $rq = New-Object System.DirectoryServices.Protocols.SearchRequest($l.base, "(cn=$($l.service))", [System.DirectoryServices.Protocols.SearchScope]::Subtree, [string[]]@('orclNetDescString'))
        $rs = [System.DirectoryServices.Protocols.SearchResponse]$c.SendRequest($rq)
        foreach ($e in $rs.Entries) { foreach ($an in $e.Attributes.AttributeNames) { if ([string]$an -ieq 'orclNetDescString') { $v = $e.Attributes[[string]$an][0]; if ($v -is [byte[]]) { $v = [Text.Encoding]::UTF8.GetString($v) }; return [string]$v } } }
        throw "no orclNetDescString for (cn=<service>) under $($l.base)"
    } finally { $c.Dispose() }
}
function Get-SqlCore([string]$sql) {
    # Removes comments, string literals (incl. q'[...]') and quoted identifiers so keywords are checked on code only.
    $s = [string]$sql
    $s = [regex]::Replace($s, "(?is)\bn?q'(\[.*?\]|\{.*?\}|\(.*?\)|<.*?>|(.).*?\2)'", "''")
    $s = [regex]::Replace($s, "(?s)/\*.*?\*/", ' ')
    $s = [regex]::Replace($s, "(?m)--[^\r\n]*", ' ')
    $s = [regex]::Replace($s, "'(?:[^']|'')*'", "''")
    $s = [regex]::Replace($s, '"(?:[^"]|"")*"', '"x"')
    return $s
}
function Test-ReadOnlySql([string]$sql) {
    # @{ ok; kind (select|explain|describe); sql; why }. The parser rule of the read-only DB tool.
    # Anything not clearly a single query is refused.
    $r = @{ ok = $false; kind = ''; sql = ''; why = '' }
    if (-not $sql -or -not $sql.Trim()) { $r.why = 'empty SQL'; return $r }
    $t = [regex]::Replace($sql.Trim(), '(?s)[\s;/]+$', '')
    $c = (Get-SqlCore $t).Trim()
    if ($c -match ';') { $r.why = 'one statement per call (no ; inside)'; return $r }
    if ($c -match '(?m)^\s*/\s*$') { $r.why = 'one statement per call (no / line)'; return $r }
    if ($c -match '(?i)^\s*(desc|describe)\s+([a-z0-9_$#.]+)\s*$') { $r.ok = $true; $r.kind = 'describe'; $r.sql = $Matches[2]; return $r }
    $kind = ''
    if ($c -match '(?is)^\s*explain\s+plan\s+(set\s+statement_id\s*=\s*''''\s+)?for\s+(?<q>.+)$') { $kind = 'explain'; $c = $Matches['q'] }
    elseif ($c -match '(?i)^\s*(\(\s*)*(select|with)\b') { $kind = 'select' }
    else { $r.why = 'only SELECT / WITH / EXPLAIN PLAN FOR / DESCRIBE are allowed'; return $r }
    if ($kind -eq 'explain' -and $c -notmatch '(?i)^\s*(\(\s*)*(select|with)\b') { $r.why = 'EXPLAIN PLAN only for a SELECT / WITH query'; return $r }
    $bad = '(?i)\b(insert|update|delete|merge|upsert|create|alter|drop|truncate|rename|grant|revoke|commit|rollback|savepoint|begin|declare|exec|execute|call|lock|comment|purge|flashback|analyze|audit|noaudit|associate|disassociate|shutdown|startup|administer|set\s+role|set\s+transaction)\b'
    $m = [regex]::Match($c, $bad)
    if ($m.Success) { $r.why = "write / DDL / PL/SQL keyword '$($m.Value.ToUpperInvariant())' is not allowed (read-only)"; return $r }
    if ($c -match '(?i)\bwith\s+(function|procedure)\b') { $r.why = 'inline PL/SQL (WITH FUNCTION) is not allowed'; return $r }
    if ($c -match '(?i)\b(dbms_\w+|utl_\w+|owa_\w+|htp|htf|ctx_ddl|apex_\w+)\s*\.') { $r.why = 'calling DBMS_ / UTL_ / OWA / APEX packages is not allowed'; return $r }
    if ($c -match '@\s*[A-Za-z]') { $r.why = 'database links (@dblink) are not allowed'; return $r }
    if ($c -match '(?i)\binto\b') { $r.why = 'SELECT ... INTO is PL/SQL (not allowed)'; return $r }
    $r.ok = $true; $r.kind = $kind; $r.sql = $t
    if ($kind -eq 'explain') { $r.sql = [regex]::Replace($t, '(?is)^\s*explain\s+plan\s+(set\s+statement_id\s*=\s*''[^'']*''\s+)?for\s+', '') }
    return $r
}
function Get-LoaderErrors($ex) {
    # 1.1.15: "Unable to load one or more of the requested types" hides the real cause in LoaderExceptions (a missing
    # dependency such as System.Text.Json, a wrong-framework build, a blocked file). Walks the inner exceptions; distinct, max 8.
    $out = New-Object System.Collections.Generic.List[string]; $e = $ex; $n = 0
    while ($e -and $n -lt 10) {
        if ($e -is [System.Reflection.ReflectionTypeLoadException]) { foreach ($l in @($e.LoaderExceptions)) { if ($l) { $m = ($l.Message -replace '\s+', ' ').Trim(); if ($l -is [System.IO.FileNotFoundException] -and $l.FileName -and $m -notmatch [regex]::Escape([string]$l.FileName)) { $m += " ($($l.FileName))" }; if (-not $out.Contains($m)) { $out.Add($m) } } } }
        $e = $e.InnerException; $n++
    }
    return @($out | Select-Object -First 8)
}

function Find-OracleDriver {
    # Oracle.ManagedDataAccess.dll (ODP.NET Managed: free, no Oracle client install): config.json db.driverPath, then dbDriverPath, else local\drivers\.
    $cfg = Get-KitConfig; $c = @()
    try { $f = Get-CredFileDb ''; if ($f -and $f.driverPath) { $c += [Environment]::ExpandEnvironmentVariables([string]$f.driverPath) } } catch { }
    if ($cfg.Contains('dbDriverPath') -and $cfg.dbDriverPath) { $c += [Environment]::ExpandEnvironmentVariables([string]$cfg.dbDriverPath) }
    $c += (Join-Kit 'local\drivers\Oracle.ManagedDataAccess.dll')
    foreach ($p in $c) { if ($p -and (Test-Path -LiteralPath $p)) { return (Resolve-Path -LiteralPath $p).Path } }
    return ''
}

# ---- 1.1.46: rule lookups (latest version only by default; batched; small result sets) ---------------------------------
# Default rule-lookup rule: return only the LATEST version of each rule (highest pyRuleSetVersion per rule type + class +
# rule name + ruleset). Pull older versions or branch copies only when the task needs them (-AllVersions).
# Look up several rules in ONE batched query (IN list / OR terms), never one query per rule.
$script:RuleLookupCols = 'pxobjclass, pyclassname, pyrulename, pxinsname, pyruleset, pyrulesetversion'
$script:RuleLookupChunk = 200

function ConvertTo-SqlLit([string]$s) { if ($null -eq $s) { return '' }; return ($s -replace "'", "''") }

function Get-RuleLookupSql {
    # Wraps a WHERE clause on the rule view so that only the latest version per
    # (pxobjclass, pyclassname, pyrulename, pyruleset) comes back. -AllVersions returns every version.
    param([string]$View, [string]$Where, [switch]$AllVersions, [string]$OrderBy = 'pyclassname, pyrulename, pyruleset')
    if (-not $View) { $View = 'pr4_rule_vw' }
    if ($View -notmatch '^[A-Za-z0-9_$#]+(\.[A-Za-z0-9_$#]+)?$') { throw "Rule view '$View' is not a table / view name." }
    if (-not $Where) { throw 'Get-RuleLookupSql: a WHERE clause is required (no unfiltered rule scans).' }
    $c = $script:RuleLookupCols
    if ($AllVersions) { return "select $c from $View where $Where order by $OrderBy, pyrulesetversion desc" }
    return ("select $c from (select $c, row_number() over (partition by pxobjclass, pyclassname, pyrulename, pyruleset " +
        "order by pyrulesetversion desc) cebs_rn from $View where $Where) where cebs_rn = 1 order by $OrderBy")
}

function Split-IntoChunks {
    # Split a list into chunks of -Size (default 200, a safe size for Oracle IN lists / OR terms). Returns an array of arrays.
    param([object[]]$Items, [int]$Size = 200)
    if ($Size -lt 1) { $Size = 200 }
    # Each chunk is written as ONE pipeline object, so @(Split-IntoChunks ...) is always an array of arrays.
    $all = @($Items)
    for ($i = 0; $i -lt $all.Count; $i += $Size) {
        $n = [Math]::Min($Size, $all.Count - $i)
        , @($all[$i..($i + $n - 1)])
    }
}

function ConvertFrom-RuleLookupTsv([string[]]$Lines) {
    # Parse Db-Query -Tsv output of a rule lookup (the six $script:RuleLookupCols columns) into objects, one per row
    # on the pipeline (callers wrap with @()).
    foreach ($l in @($Lines)) {
        $c = ([string]$l).Split("`t"); if ($c.Count -lt 6 -or $c[0] -notmatch '^Rule-') { continue }
        [pscustomobject]@{ oc = $c[0].Trim(); cls = $c[1].Trim(); rn = $c[2].Trim(); ins = $c[3].Trim(); rs = $c[4].Trim(); ver = $c[5].Trim() }
    }
}

function Test-SqlSelfLimited([string]$sql) {
    # 1.1.46: $true when a SELECT already limits its rows (ROWNUM, FETCH FIRST / NEXT) or is an aggregate (COUNT/SUM/AVG/
    # MIN/MAX, GROUP BY). Db-Query then skips its default 20-row search cap.
    $s = [string]$sql
    if ($s -match '(?i)\brownum\b|\bfetch\s+(first|next)\b') { return $true }
    if ($s -match '(?i)\b(count|sum|avg|min|max)\s*\(|\bgroup\s+by\b') { return $true }
    return $false
}
