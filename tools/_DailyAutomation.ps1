# _DailyAutomation.ps1 - detect the CEBS daily kit-update Antigravity Automation.
# Dot-source only:  . "$PSScriptRoot\_DailyAutomation.ps1"
# PowerShell 5.1 compatible, plain ASCII. Does not change ErrorActionPreference.

$script:DailyKitUpdateMarker = 'CEBS-KIT-DAILY-UPDATE'

function Get-JsonProperty($obj, [string]$name) {
    if ($null -eq $obj) { return $null }
    $p = $obj.PSObject.Properties[$name]
    if ($null -eq $p) { return $null }
    return $p.Value
}

function ConvertTo-MaybeBool($v) {
    if ($null -eq $v) { return $null }
    if ($v -is [bool]) { return [bool]$v }
    $s = ([string]$v).Trim()
    if ($s -eq 'True' -or $s -eq 'true' -or $s -eq '1' -or $s -eq 'yes') { return $true }
    if ($s -eq 'False' -or $s -eq 'false' -or $s -eq '0' -or $s -eq 'no') { return $false }
    return $null
}

function Test-PausedToken([string]$s) {
    if (-not $s) { return $false }
    $t = $s.Trim().ToLowerInvariant()
    return ($t -eq 'paused' -or $t -eq 'disabled' -or $t -eq 'off' -or $t -eq 'inactive' -or $t -eq 'stopped')
}

function Get-SidecarJsonPauseReason($j) {
    # sidecar.json does not officially store the Automations tab on/off switch, but some
    # builds may write enabled / paused / disabled / status. Honor those when present.
    if ($null -eq $j) { return '' }
    $en = ConvertTo-MaybeBool (Get-JsonProperty $j 'enabled')
    if ($en -eq $false) { return 'sidecar.json enabled=false' }
    $dis = ConvertTo-MaybeBool (Get-JsonProperty $j 'disabled')
    if ($dis -eq $true) { return 'sidecar.json disabled=true' }
    $paused = ConvertTo-MaybeBool (Get-JsonProperty $j 'paused')
    if ($paused -eq $true) { return 'sidecar.json paused=true' }
    foreach ($key in @('status', 'state', 'lifecycle')) {
        $sv = Get-JsonProperty $j $key
        if ($sv -and (Test-PausedToken ([string]$sv))) {
            return ("sidecar.json $key=" + $sv)
        }
    }
    return ''
}

function Get-ConfigSidecarEnabled([string]$configPath, [string]$id) {
    # Official on/off flag: ~/.gemini/config/config.json -> sidecars.<id>.enabled
    # (new automations are disabled until the user turns them on in the Automations tab).
    if (-not $configPath -or -not (Test-Path -LiteralPath $configPath)) { return $null }
    try { $j = [System.IO.File]::ReadAllText($configPath) | ConvertFrom-Json } catch { return $null }
    $sidecars = Get-JsonProperty $j 'sidecars'
    if ($null -eq $sidecars) { return $null }
    $entry = Get-JsonProperty $sidecars $id
    if ($null -eq $entry) { return $null }
    return (ConvertTo-MaybeBool (Get-JsonProperty $entry 'enabled'))
}

function Get-GeminiSidecarRoots {
    $seen = @{}
    foreach ($base in @($env:USERPROFILE, $env:HOME)) {
        if (-not $base) { continue }
        $r = Join-Path $base '.gemini\config\sidecars'
        if ($seen.ContainsKey($r)) { continue }
        $seen[$r] = $true
        $r
    }
}

function Get-DailyKitUpdateEnableSteps {
    @(
        '1. Open the Automations tab in Antigravity App.',
        '2. Turn the CEBS Agent Kit daily update automation on (it is listed under Paused until you do).',
        '3. Run a test (Run Now) so the permissions the unattended run needs get recorded.',
        '4. Approve those permissions.'
    )
}

function Get-DailyKitUpdateAutomation {
    # One object per matching sidecar: Id, Name, Path, ConfigPath, Enabled, Reason.
    foreach ($root in @(Get-GeminiSidecarRoots)) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $root -Filter 'sidecar.json' -Recurse -File -ErrorAction SilentlyContinue)) {
            try { $raw = [System.IO.File]::ReadAllText($f.FullName) } catch { continue }
            if ($raw -notmatch 'CEBS-KIT-DAILY-UPDATE') { continue }
            $id = $f.Directory.Name
            $name = $id
            $j = $null
            try { $j = $raw | ConvertFrom-Json } catch { }
            if ($j) {
                $dn = Get-JsonProperty $j 'display_name'
                if ($dn) { $name = [string]$dn }
            }
            $configPath = ''
            try {
                # sidecar path: ~/.gemini/config/sidecars/<id>/sidecar.json -> ~/.gemini/config/config.json
                $configPath = Join-Path $f.Directory.Parent.Parent.FullName 'config.json'
            } catch { }
            $jsonPause = Get-SidecarJsonPauseReason $j
            $cfgEnabled = Get-ConfigSidecarEnabled $configPath $id
            $reasons = New-Object System.Collections.Generic.List[string]
            if ($jsonPause) { $reasons.Add($jsonPause) }
            if ($cfgEnabled -eq $true) { }
            elseif ($cfgEnabled -eq $false) { $reasons.Add('config.json sidecars.' + $id + '.enabled=false') }
            else { $reasons.Add('not enabled in config.json (sidecars.' + $id + '.enabled is missing; new automations start Paused)') }
            $enabled = (($cfgEnabled -eq $true) -and (-not $jsonPause))
            $reason = ''
            if (-not $enabled) { $reason = ($reasons -join '; ') }
            [pscustomobject]@{
                Id         = $id
                Name       = $name
                Path       = $f.FullName
                ConfigPath = $configPath
                Enabled    = $enabled
                Reason     = $reason
            }
        }
    }
}

function Write-DailyKitUpdateEnablePrompt {
    Write-Output 'Prompt the dev now, in these plain steps (do not skip this):'
    foreach ($s in @(Get-DailyKitUpdateEnableSteps)) { Write-Output $s }
    Write-Output 'Remind the dev again on later chats and update checks until the automation is enabled. Do not edit sidecar.json or config.json to force-enable it.'
}

function Show-DailyKitUpdateAutomationStatus {
    # Prints CREATE or PROMPT-ENABLE lines. Does not change files. Safe to run often.
    $hits = @(Get-DailyKitUpdateAutomation)
    if ($hits.Count -eq 0) {
        Write-Output 'Daily kit-update automation: not found in Antigravity Automations (~/.gemini/config/sidecars).'
        Write-Output 'AGENT: CREATE-DAILY-UPDATE-AUTOMATION'
        Write-Output 'Create a Daily 07:00 automation (computer timezone) with /automation, using the prompt in templates\daily-kit-update.automation.md (also copied to local\daily-kit-update.automation.md).'
        Write-Output 'If /automation is not available in this surface, ask the dev to follow docs\SETUP.md (Daily kit update automation).'
        Write-Output 'Right after the automation is created it starts Paused. Then:'
        Write-DailyKitUpdateEnablePrompt
        return
    }
    foreach ($h in $hits) {
        if ($h.Enabled) {
            Write-Output ("Daily kit-update automation: already present and enabled (" + $h.Name + ").")
            continue
        }
        $who = $h.Name
        if ($h.Reason) { $who = $who + '; ' + $h.Reason }
        Write-Output ("Daily kit-update automation: present but paused (" + $who + ").")
        Write-Output 'AGENT: PROMPT-ENABLE-AUTOMATION'
        Write-Output 'The daily kit-update automation exists but is not turned on.'
        Write-DailyKitUpdateEnablePrompt
    }
}
