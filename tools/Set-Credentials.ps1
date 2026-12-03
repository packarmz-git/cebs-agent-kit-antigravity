<#
.SYNOPSIS
  Save your Pega login and VersionOne personal access token for this Windows user.
.DESCRIPTION
  The primary place for Pega login, Oracle, Dynatrace and other values is your local config.json
  (gitignored; copy config.template.json to config.json yourself if it is missing). This script is optional
  for Pega (it can still write an encrypted copy) and is the usual way to save the VersionOne token.

  Prompts for:
    - Pega username (Read-Host, current value as the default) and password (Read-Host -AsSecureString;
      Enter keeps a password that is already saved in the DPAPI store or in config.json pegaLogin).
      Optional encrypted store: local\secrets\pega.json, DPAPI, this Windows user. config.json
      pegaLogin is the primary place and is read first by the tools.
    - VersionOne personal access token (Read-Host -AsSecureString; Enter keeps a token that is already
      saved). Stored in local\secrets\v1.json, DPAPI, this Windows user - the same store the V1 tools
      read first. config.json versionOne.token is an optional fallback.

  Database and Dynatrace values are not entered here. Oracle connect strings and the read-only user
  for L1/L3/L4/L6 are kit defaults; fill only the passwords in config.json environments.<env>.db.password.
  Dynatrace tokens also go in that file (dynatrace.platformToken).

  Run this in your own terminal. Agents may run -List or -Test; they must not collect or type a
  password or token (sign-in / SSO / 2FA in the Playwright Edge window stay yours).

  -Environment <L?>  save a Pega login for one env only (also -Env). The V1 token is not per-env.
  -List              show what is saved, masked (no password or token).
  -Test              decrypt and report whether the saved Pega login and V1 token are readable
                     (does not sign in to Pega or call V1).
  -Reset -ConfirmReset  clear the saved Pega login (default, or one env) and, when no -Environment,
                     the saved V1 token. Only the user, in their own terminal.
.EXAMPLE
  .\tools\Set-Credentials.ps1
  .\tools\Set-Credentials.ps1 -Environment L3
  .\tools\Set-Credentials.ps1 -List
  .\tools\Set-Credentials.ps1 -Test
#>
param(
    [Alias('Env')][ValidateSet('', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')][string]$Environment = '',
    [switch]$List,
    [switch]$Test,
    [switch]$Reset,
    [switch]$ConfirmReset
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"

function Mask-User([string]$u) {
    if (-not $u) { return '(not set)' }
    if ($u.Length -le 2) { return '***' }
    return ($u.Substring(0, 1) + '***' + $u.Substring($u.Length - 1, 1))
}
function Mask-Token([string]$t) {
    if (-not $t) { return 'not set' }
    if ($t.Length -le 4) { return 'set (ends ****)' }
    return ('set (ends ...' + $t.Substring($t.Length - 4, 4) + ')')
}

function Show-List {
    $code = 0
    $sn = Get-SecretStoreNote (Get-PegaCredFile)
    if ($sn) { Write-Output $sn }
    try { $null = Read-PegaCredStore } catch { Write-Output $_.Exception.Message; $code = 3 }
    $def = Get-PegaCreds ''
    if (@($def._failed).Count) {
        Write-Output ("Default Pega login: DECRYPT FAILED ({0}) - saved, but not readable by this Windows user." -f (@($def._failed) -join ', '))
        $code = 3
    } elseif ($def.user -or $def.password) {
        Write-Output ("Default Pega login: {0} | password {1}" -f (Mask-User $def.user), $(if ($def.password) { 'set' } else { 'not set' }))
    } else {
        Write-Output 'Default Pega login: not set'
    }
    foreach ($e in $script:DbEnvNames) {
        $c = Get-PegaCreds $e -Exact
        if (@($c._failed).Count) {
            Write-Output ("{0}: DECRYPT FAILED ({1})" -f $e, (@($c._failed) -join ', '))
            $code = 3
        } elseif ($c.user -or $c.password) {
            Write-Output ("{0}: {1} | password {2}" -f $e, (Mask-User $c.user), $(if ($c.password) { 'set' } else { 'not set' }))
        } else {
            Write-Output ("{0}: (uses the default login)" -f $e)
        }
    }
    $sn2 = Get-SecretStoreNote (Get-V1TokenFile)
    if ($sn2) { Write-Output $sn2 }
    try {
        $v1 = Get-V1TokenStored
        if (@($v1._failed).Count) {
            Write-Output 'VersionOne token: DECRYPT FAILED - saved, but not readable by this Windows user.'
            $code = 3
        } elseif ($v1.token) {
            Write-Output ("VersionOne token: {0} (local\\secrets\\v1.json, DPAPI)" -f (Mask-Token $v1.token))
        } else {
            $fb = ''
            try { $fb = Get-UserSecretFromFile 'V1_TOKEN' } catch { }
            if ($fb) { Write-Output 'VersionOne token: set in config.json versionOne.token (optional fallback); prefer .\tools\Set-Credentials.ps1' }
            elseif (Get-UserSecret 'V1_TOKEN') { Write-Output 'VersionOne token: set in the Windows user environment' }
            else { Write-Output 'VersionOne token: not set' }
        }
    } catch { Write-Output $_.Exception.Message; $code = 3 }
    return $code
}

function Test-Store {
    $code = Show-List
    $c = Get-PegaCreds $Environment
    if (@($c._failed).Count) {
        Write-Output 'TEST: FAILED - the saved Pega login cannot be decrypted by this Windows user.'
        return 3
    }
    if (-not $c.user -or -not $c.password) {
        Write-Output 'TEST: Pega login is not set. Run .\tools\Set-Credentials.ps1 in your own terminal.'
        if ($code -eq 0) { $code = 3 }
    } else {
        Write-Output 'TEST: Pega login is readable by this Windows user (not signed in; SSO / 2FA stay yours).'
    }
    try {
        $v1 = Get-V1TokenStored
        if (@($v1._failed).Count) {
            Write-Output 'TEST: FAILED - the saved VersionOne token cannot be decrypted by this Windows user.'
            return 3
        }
        $tok = $v1.token
        if (-not $tok) { try { $tok = Get-UserSecret 'V1_TOKEN' } catch { } }
        if (-not $tok) {
            Write-Output 'TEST: VersionOne token is not set. Run .\tools\Set-Credentials.ps1 in your own terminal.'
            if ($code -eq 0) { $code = 3 }
        } else {
            Write-Output 'TEST: VersionOne token is readable (not sent to V1).'
        }
    } catch { Write-Output $_.Exception.Message; return 3 }
    if ($code -eq 0) { Write-Output 'TEST: OK' }
    return $code
}

if ($Reset -and -not $ConfirmReset) {
    $target = $(if ($Environment) { "Pega login for $Environment" } else { 'default Pega login and VersionOne token' })
    Write-Output "REFUSED: -Reset deletes the saved $target. Only the user resets it, in their own terminal: .\tools\Set-Credentials.ps1$(if ($Environment) { " -Environment $Environment" } else { '' }) -Reset -ConfirmReset (a copy stays in local\secrets\*.bak1). Agents never run it."
    exit 2
}
if ($Reset) {
    try { Clear-PegaCreds $Environment; Write-Output ("Saved Pega login {0} cleared (previous store kept as local\secrets\pega.json.bak1)." -f $(if ($Environment) { $Environment } else { '(default)' })) }
    catch { Write-Output $_.Exception.Message; exit 3 }
    if (-not $Environment) {
        try { Clear-V1TokenStored; Write-Output 'Saved VersionOne token cleared (previous store kept as local\secrets\v1.json.bak1 if it existed).' }
        catch { Write-Output $_.Exception.Message; exit 3 }
    }
    exit 0
}

if ($List -and -not $Test) { exit (Show-List) }
if ($Test) { exit (Test-Store) }

Write-Output 'CEBS Agent Kit - Pega login and VersionOne token (this Windows user only).'
Write-Output 'Oracle passwords and Dynatrace tokens belong in config.json (copy config.template.json if needed; connect strings and the read-only DB user are already defaulted). Pega login can also live in config.json pegaLogin (primary) or in this encrypted store.'
Write-Output 'Values are not printed. Sign-in / SSO / 2FA in the Playwright Edge window stay yours.'

$label = $(if ($Environment) { "Pega username ($Environment)" } else { 'Pega username (default for every env)' })
$cur = $null
try { $cur = Get-PegaCreds $(if ($Environment) { $Environment } else { '' }) -Exact:$([bool]$Environment) } catch { Write-Output $_.Exception.Message; exit 3 }
if (@($cur._failed).Count) {
    Write-Output ("WARNING: the saved Pega login did not decrypt ({0}). Enter new values to replace it (the old store is kept as local\secrets\pega.json.bak1)." -f (@($cur._failed) -join ', '))
    $cur = @{ user = ''; password = ''; _failed = @() }
}

$hint = $(if ($cur.user) { " [$($cur.user)]" } else { '' })
$userIn = Read-Host ($label + $hint)
if ($null -eq $userIn -or $userIn -eq '') { $userIn = $cur.user } else { $userIn = $userIn.Trim() }

$extra = $(if ($cur.password) { ' (Enter keeps the saved password)' } else { '' })
$sec = Read-Host ("Pega password$extra") -AsSecureString
$pwd = $null
if ($sec) { $pwd = [System.Net.NetworkCredential]::new('', $sec).Password }
if (-not $pwd) { $pwd = $null }

$sv = @{}
if ($userIn) { $sv['user'] = $userIn }
if ($pwd) { $sv['password'] = $pwd }
if (-not $sv['user'] -and -not $cur.user) { Write-Output 'Not saved: a Pega username is required.'; exit 2 }
if (-not $pwd -and -not $cur.password) { Write-Output 'Not saved: a Pega password is required.'; exit 2 }
if ($sv.Count) {
    try { Set-PegaCreds $Environment $sv } catch { Write-Output $_.Exception.Message; exit 3 }
    Write-Output ("Saved Pega login in local\secrets\pega.json: {0} (values not shown; DPAPI, this Windows user)." -f (@($sv.Keys) -join ', '))
} else {
    Write-Output 'No Pega login changes.'
}

# V1 token (not per-env)
$v1cur = $null
try { $v1cur = Get-V1TokenStored } catch { Write-Output $_.Exception.Message; exit 3 }
if (@($v1cur._failed).Count) {
    Write-Output 'WARNING: the saved VersionOne token did not decrypt. Enter a new one (the old store is kept as local\secrets\v1.json.bak1).'
    $v1cur = @{ token = ''; _failed = @() }
}
$v1extra = $(if ($v1cur.token) { ' (Enter keeps the saved token)' } else { '' })
$v1sec = Read-Host ("VersionOne personal access token$v1extra") -AsSecureString
$v1tok = $null
if ($v1sec) { $v1tok = [System.Net.NetworkCredential]::new('', $v1sec).Password }
if (-not $v1tok) { $v1tok = $null }
if ($v1tok) {
    try { Set-V1TokenStored $v1tok } catch { Write-Output $_.Exception.Message; exit 3 }
    Write-Output 'Saved VersionOne token in local\secrets\v1.json (value not shown; DPAPI, this Windows user).'
} elseif ($v1cur.token) {
    Write-Output 'Kept the saved VersionOne token.'
} else {
    $fb = ''
    try { $fb = Get-UserSecret 'V1_TOKEN' } catch { }
    if ($fb) { Write-Output 'No new token entered; a VersionOne token is already set in config.json or the environment.' }
    else { Write-Output 'Not saved: a VersionOne personal access token is required (run this script, or set config.json versionOne.token).'; exit 2 }
}
exit 0
