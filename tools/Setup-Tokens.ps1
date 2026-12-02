<#
.SYNOPSIS
  Store YOUR personal API tokens (VersionOne V1_TOKEN, Dynatrace DT_TOKEN, ALM Octane OCTANE_CLIENT_ID + OCTANE_CLIENT_SECRET) as user environment variables - safely.
.DESCRIPTION
  The agent may run this for you (it is auto-approved with exactly -Name V1 / -Name DT / -Check). A secure, topmost
  Windows dialog pops up with a masked password box labelled with the token name and where to create it. You paste the
  token there - never into chat. The value is never shown, never printed, never written to a file, memory, journal or
  log, and never passed on a command line. It is saved to your Windows user environment and to this process, then checked
  against V1 (or Dynatrace). Output is only "V1_TOKEN saved and verified (ends ...xxxx)" or the error.
  Each team member uses their OWN personal token - never a shared one. Restart Antigravity afterwards so every terminal sees it.

  Where to create the tokens:
    V1_TOKEN : VersionOne > click your avatar (top right) > Applications > create a Personal Access Token.
    DT_TOKEN : Dynatrace > Access tokens > Generate new token, read scopes only: entities.read, problems.read, logs.read,
               events.read (tools\Dynatrace.ps1 Check after a test run; 1.1.21).
    DTPLATFORM: Dynatrace platform token (Grail DQL; 1.1.22) -> DT_PLATFORM_TOKEN; scopes storage:logs:read storage:events:read storage:buckets:read.
    DTOAUTH  : Dynatrace OAuth client (client credentials; admin-issued) -> DT_CLIENT_ID + DT_CLIENT_SECRET, same storage:* scopes.
               Saved, not verified. Without any Dynatrace credential Dynatrace.ps1 prints a browser fallback.
    OCTANE   : ALM Octane API key (client ID + secret, two popups) - optional; needed for the release table Octane column and test links.
    API      : CEBS case API OAuth2 client (CEBS_API_CLIENT_ID + CEBS_API_CLIENT_SECRET, two popups) - optional, for
               tools\Api-Case.ps1. -ApiEnv L1|L3|L4|L6 saves an env-specific pair (_L3 suffix); Api-Case falls back to the
               unsuffixed pair. Saved, not verified (the token URL is per env; Api-Case reports a failed token request).

  -Check   : report whether each token is set and accepted (lightweight authenticated call). Never prints a token.
  -Console : hidden Read-Host prompt instead of the dialog (your own terminal; also used where WinForms is unavailable).
  -Remove  : delete the user variable (e.g. when the token is rotated).
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Setup-Tokens.ps1 -Name V1
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Setup-Tokens.ps1 -Name DT
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Setup-Tokens.ps1 -Name OCTANE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Setup-Tokens.ps1 -Name API -ApiEnv L3
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Setup-Tokens.ps1 -Check
#>
param([ValidateSet('V1', 'DT', 'DTPLATFORM', 'DTOAUTH', 'OCTANE', 'API', 'All')][string]$Name = 'All', [ValidateSet('', 'L1', 'L3', 'L4', 'L6')][string]$ApiEnv = '', [switch]$Check, [switch]$Remove, [switch]$Console)
. "$PSScriptRoot\_Common.ps1"
$sfx = ''; if ($ApiEnv) { $sfx = '_' + $ApiEnv }
$vars = @{ 'V1' = @('V1_TOKEN'); 'DT' = @('DT_TOKEN'); 'DTPLATFORM' = @('DT_PLATFORM_TOKEN'); 'DTOAUTH' = @('DT_CLIENT_ID', 'DT_CLIENT_SECRET'); 'OCTANE' = @('OCTANE_CLIENT_ID', 'OCTANE_CLIENT_SECRET'); 'API' = @("CEBS_API_CLIENT_ID$sfx", "CEBS_API_CLIENT_SECRET$sfx") }
$names = @('V1', 'DT', 'OCTANE'); if ($Name -ne 'All') { $names = @($Name) }
function Test-Octane {
    # Sign-in check through tools\Octane.ps1 (UNTESTED until live Octane access exists).
    if (-not (Get-Tok 'OCTANE_CLIENT_ID') -or -not (Get-Tok 'OCTANE_CLIENT_SECRET')) { return @('missing', 'OCTANE_CLIENT_ID / OCTANE_CLIENT_SECRET not set. Optional: run tools\Setup-Tokens.ps1 -Name OCTANE (secure popup, two fields) when you have Octane access.') }
    try { $o = & (Join-Path $PSScriptRoot 'Octane.ps1') Test-Auth 2>&1 | Out-String; if ($LASTEXITCODE -eq 0) { return @('ok', 'Octane sign-in works.') }; return @('invalid', ($o.Trim() -split "`n")[0]) } catch { return @('error', "Octane check failed: $($_.Exception.Message)") }
}

function Get-Tok([string]$var) {
    $t = [Environment]::GetEnvironmentVariable($var)
    if (-not $t) { $t = [Environment]::GetEnvironmentVariable($var, 'User') }
    return $t
}
function Test-DT {
    $cfg = Get-KitConfig
    $tok = Get-Tok 'DT_TOKEN'
    if (-not $tok) { return @('missing', 'DT_TOKEN is not set. Run tools\Setup-Tokens.ps1 -Name DT (a secure popup asks for it; never paste a token into chat).') }
    $base = [string]$cfg.dtBaseUrl -replace '(?i)^https://([a-z0-9-]+)\.apps\.dynatrace\.com/?$', 'https://$1.live.dynatrace.com'   # 1.1.22: classic API host
    if (-not $base) { return @('unchecked', 'DT_TOKEN is set; config.json dtBaseUrl is empty so it was not tested.') }
    try {
        Invoke-WebRequest -Uri ($base.TrimEnd('/') + '/api/v1/time') -UseBasicParsing -TimeoutSec 20 -Headers @{ Authorization = ('Api-Token ' + $tok) } | Out-Null
        return @('ok', 'DT_TOKEN works.')
    } catch {
        $m = $_.Exception.Message -replace '(?i)api-token\s+\S+', 'Api-Token ***'
        if ($m -match '\b40[13]\b') { return @('invalid', "Dynatrace rejected DT_TOKEN ($m). Generate a new personal token and run tools\Setup-Tokens.ps1 -Name DT.") }
        return @('error', "Dynatrace not reachable: $m")
    }
}

if ($Check) {
    $bad = 0
    foreach ($n in $names) {
        if ($n -eq 'V1') {
            Import-Module (Join-Path $PSScriptRoot 'V1.psm1') -Force -DisableNameChecking
            $r = Test-V1Auth; Write-Output ("V1_TOKEN: {0} - {1}" -f $r.status, $r.detail); if ($r.status -ne 'ok') { $bad++ }
        } elseif ($n -eq 'OCTANE') {
            $r = Test-Octane; Write-Output ("OCTANE (optional): {0} - {1}" -f $r[0], $r[1])
        } elseif ($n -eq 'API') {
            foreach ($v in (Get-ApiSecretNames)) { if (Get-Tok $v) { Write-Output "${v}: set (not verified - tools\Api-Case.ps1 reports a failed token request)" } }
            if (-not (Get-Tok 'CEBS_API_CLIENT_ID') -and -not @((Get-ApiSecretNames) | Where-Object { Get-Tok $_ }).Count) { Write-Output 'CEBS_API_CLIENT_ID / _SECRET (optional): not set - tools\Setup-Tokens.ps1 -Name API [-ApiEnv L3]' }
        } else {
            $r = Test-DT; Write-Output ("DT_TOKEN: {0} - {1}" -f $r[0], $r[1]); if ($r[0] -ne 'ok' -and $r[0] -ne 'unchecked') { $bad++ }
            foreach ($v in @('DT_PLATFORM_TOKEN', 'DT_CLIENT_ID', 'DT_CLIENT_SECRET')) { Write-Output ("{0}: {1}" -f $v, $(if (Get-Tok $v) { 'set (not verified)' } else { 'not set' })) }
        }
    }
    if ($bad) { exit 4 }
    exit 0
}

$hints = @{
    'V1' = 'Create it in VersionOne: click your avatar (top right) > Applications > new Personal Access Token. Copy it and paste it here.'
    'DT' = 'Create it in Dynatrace: Access tokens > Generate new token with read scopes entities.read, problems.read, logs.read, events.read. Copy it and paste it here.'
    'DT_PLATFORM_TOKEN' = 'Dynatrace platform token (Grail; scopes storage:logs:read storage:events:read storage:buckets:read). Paste it here.'
    'DT_CLIENT_ID' = 'Dynatrace OAuth client ID (dt0s02...; client credentials, storage:* read scopes - from your Dynatrace admin). Paste it here.'
    'DT_CLIENT_SECRET' = 'Paste the CLIENT SECRET of the same Dynatrace OAuth client here.'
    'OCTANE_CLIENT_ID' = 'ALM Octane API access: Settings > Spaces > API Access (or ask your Octane admin) - paste the CLIENT ID here.'
    'OCTANE_CLIENT_SECRET' = 'Paste the CLIENT SECRET of the same Octane API key here (shown once when the key is created).'
    "CEBS_API_CLIENT_ID$sfx" = "CEBS case API OAuth2 client$(if ($ApiEnv) { " for $ApiEnv" }) (from the API onboarding / APIM team) - paste the CLIENT ID here."
    "CEBS_API_CLIENT_SECRET$sfx" = 'Paste the CLIENT SECRET of the same API client here.'
}
function Read-TokenDialog([string]$var, [string]$hint) {
    # Secure topmost WinForms dialog with a masked box. Returns a SecureString, or $null when cancelled.
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $f = New-Object System.Windows.Forms.Form
    $f.Text = "CEBS Agent Kit - $var"; $f.TopMost = $true; $f.StartPosition = 'CenterScreen'; $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.ShowInTaskbar = $true; $f.ClientSize = New-Object System.Drawing.Size(460, 190)
    $l = New-Object System.Windows.Forms.Label; $l.Text = "Paste your PERSONAL $var"; $l.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold); $l.SetBounds(14, 12, 430, 22)
    $h = New-Object System.Windows.Forms.Label; $h.Text = $hint + ' It is saved only to your Windows user environment - never to a file or the chat.'; $h.SetBounds(14, 38, 430, 54)
    $t = New-Object System.Windows.Forms.TextBox; $t.UseSystemPasswordChar = $true; $t.SetBounds(14, 98, 430, 24); $t.ShortcutsEnabled = $true
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = 'Save'; $ok.SetBounds(268, 140, 84, 30); $ok.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $cn = New-Object System.Windows.Forms.Button; $cn.Text = 'Cancel'; $cn.SetBounds(360, 140, 84, 30); $cn.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $f.Controls.AddRange(@($l, $h, $t, $ok, $cn)); $f.AcceptButton = $ok; $f.CancelButton = $cn
    $f.Add_Shown({ $f.Activate(); $t.Focus() })
    try {
        $res = $f.ShowDialog()
        if ($res -ne [System.Windows.Forms.DialogResult]::OK -or -not $t.Text.Trim()) { return $null }
        $sec = New-Object System.Security.SecureString
        foreach ($c in $t.Text.Trim().ToCharArray()) { $sec.AppendChar($c) }
        $sec.MakeReadOnly(); return $sec
    } finally { $t.Text = ''; $f.Dispose() }
}
function Test-CanPopup {
    if ($Console) { return $false }
    if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) { return $false }
    try { Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop; return [System.Windows.Forms.SystemInformation]::UserInteractive } catch { return $false }
}

$failed = 0
foreach ($n in $names) {
    $cancel = $false; $tails = @()
    foreach ($var in $vars[$n]) {
        if ($Remove) { [Environment]::SetEnvironmentVariable($var, $null, 'User'); [Environment]::SetEnvironmentVariable($var, $null, 'Process'); Write-Output "$var removed from your user environment."; continue }
        $hint = $hints[$n]; if ($hints.ContainsKey($var)) { $hint = $hints[$var] }
        if (Test-CanPopup) { Write-Output "A secure window '$var' is open (it may be behind Antigravity - check the taskbar). Paste the value there."; $sec = Read-TokenDialog $var $hint }
        else { Write-Host $hint; $sec = Read-Host -AsSecureString "Paste $var (input is hidden; Enter on empty = skip)" }
        if ($null -eq $sec -or $sec.Length -eq 0) { Write-Output "$var not changed (cancelled)."; $failed++; $cancel = $true; break }
        $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
        try {
            $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr).Trim()
            if ($plain -match '\s') { Write-Output "$var not saved: the pasted text has spaces or line breaks (copy only the value)."; $failed++; $plain = $null; $cancel = $true; break }
            [Environment]::SetEnvironmentVariable($var, $plain, 'User')
            [Environment]::SetEnvironmentVariable($var, $plain, 'Process')
            if ($n -eq 'API') { $tails += "$var ****" }
            elseif ($plain.Length -ge 12) { $tails += "$var ends ...$($plain.Substring($plain.Length - 4))" } else { $tails += "$var ****" }
            $plain = $null
        } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr); $sec.Dispose() }
    }
    if ($Remove -or $cancel) { continue }
    if ($n -eq 'V1') {
        Import-Module (Join-Path $PSScriptRoot 'V1.psm1') -Force -DisableNameChecking
        $r = Test-V1Auth; $st = $r.status; $dt = $r.detail
    } elseif ($n -eq 'OCTANE') { $x = Test-Octane; $st = $x[0]; $dt = $x[1] }
    elseif ($n -eq 'DTPLATFORM' -or $n -eq 'DTOAUTH') { $st = 'unchecked'; $dt = 'tools\Dynatrace.ps1 Check uses it automatically (Grail DQL) and reports a rejected credential.' }
    elseif ($n -eq 'API') { $st = 'unchecked'; $dt = "the token URL is per env and read from the spec (tools\Get-ApiTokenUrl.ps1 -Env <env>) - tools\Api-Case.ps1 -Env <env> -DryRun shows which pair and URL it uses." }
    else { $x = Test-DT; $st = $x[0]; $dt = $x[1] }
    $tl = $tails -join ', '
    if ($st -eq 'ok') { Write-Output "$n saved and verified ($tl)." }
    elseif ($st -eq 'unchecked') { Write-Output "$n saved ($tl); not verified: $dt" }
    else { Write-Output "$n saved ($tl) but NOT verified: $dt"; $failed++ }
}
if (-not $Remove) { Write-Output 'Restart Antigravity later so new terminals see the variable (this session already has it).' }
if ($failed) { exit 4 }
exit 0
