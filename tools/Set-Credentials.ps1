<#
.SYNOPSIS
  Save your Pega login (username + password) for this Windows user. Not for database or Dynatrace credentials.
.DESCRIPTION
  Prompts only for the Pega username (Read-Host, current value as the default) and password (Read-Host
  -AsSecureString; Enter keeps a password that is already saved). The values are stored in
  local\secrets\pega.json, encrypted with DPAPI for the current Windows user (same Protect-CredValue path
  as the other kit secret stores). Never printed. Gitignored.

  Database, Dynatrace, VersionOne, Octane and CEBS API credentials are not entered here. Copy
  credentials.example.json to credentials.json (gitignored) and fill that file by hand; the tools read it.

  Run this in your own terminal. Agents may run -List or -Test; they must not collect or type the password
  (sign-in / SSO / 2FA in the Playwright Edge window stay yours).

  -Environment <L?>  save a login for one Pega env only (also -Env). With no -Environment, the default login
                     is used for every env that does not have its own.
  -List              show what is saved, masked (no password).
  -Test              decrypt and report whether the saved login is readable (does not sign in to Pega).
  -Reset -ConfirmReset  clear the saved login (default, or one env). Only the user, in their own terminal.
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

function Show-List {
    $sn = Get-SecretStoreNote (Get-PegaCredFile)
    if ($sn) { Write-Output $sn }
    try { $null = Read-PegaCredStore } catch { Write-Output $_.Exception.Message; return 3 }
    $def = Get-PegaCreds ''
    if (@($def._failed).Count) {
        Write-Output ("Default Pega login: DECRYPT FAILED ({0}) - saved, but not readable by this Windows user." -f (@($def._failed) -join ', '))
    } elseif ($def.user -or $def.password) {
        Write-Output ("Default Pega login: {0} | password {1}" -f (Mask-User $def.user), $(if ($def.password) { 'set' } else { 'not set' }))
    } else {
        Write-Output 'Default Pega login: not set'
    }
    foreach ($e in $script:DbEnvNames) {
        $c = Get-PegaCreds $e -Exact
        if (@($c._failed).Count) {
            Write-Output ("{0}: DECRYPT FAILED ({1})" -f $e, (@($c._failed) -join ', '))
        } elseif ($c.user -or $c.password) {
            Write-Output ("{0}: {1} | password {2}" -f $e, (Mask-User $c.user), $(if ($c.password) { 'set' } else { 'not set' }))
        } else {
            Write-Output ("{0}: (uses the default login)" -f $e)
        }
    }
    return 0
}

function Test-Store {
    $code = Show-List
    $c = Get-PegaCreds $Environment
    if (@($c._failed).Count) {
        Write-Output 'TEST: FAILED - the saved login cannot be decrypted by this Windows user.'
        return 3
    }
    if (-not $c.user -or -not $c.password) {
        Write-Output 'TEST: not set. Run .\tools\Set-Credentials.ps1 in your own terminal to save a Pega login.'
        return 3
    }
    Write-Output 'TEST: OK - the saved Pega login is readable by this Windows user (not signed in; SSO / 2FA stay yours).'
    return $code
}

if ($Reset -and -not $ConfirmReset) {
    $target = $(if ($Environment) { $Environment } else { 'default' })
    Write-Output "REFUSED: -Reset deletes the saved $target Pega login. Only the user resets it, in their own terminal: .\tools\Set-Credentials.ps1$(if ($Environment) { " -Environment $Environment" } else { '' }) -Reset -ConfirmReset (a copy stays in local\secrets\pega.json.bak1). Agents never run it."
    exit 2
}
if ($Reset) {
    try { Clear-PegaCreds $Environment; Write-Output ("Saved Pega login {0} cleared (previous store kept as local\secrets\pega.json.bak1)." -f $(if ($Environment) { $Environment } else { '(default)' })) }
    catch { Write-Output $_.Exception.Message; exit 3 }
    exit 0
}

if ($List -and -not $Test) { exit (Show-List) }
if ($Test) { exit (Test-Store) }

Write-Output 'CEBS Agent Kit - Pega login (this Windows user only).'
Write-Output 'Database, Dynatrace and other tokens belong in credentials.json (copy credentials.example.json and fill it in).'
Write-Output 'The password is not printed. Sign-in / SSO / 2FA in the Playwright Edge window stay yours.'

$label = $(if ($Environment) { "Pega username ($Environment)" } else { 'Pega username (default for every env)' })
$cur = $null
try { $cur = Get-PegaCreds $(if ($Environment) { $Environment } else { '' }) -Exact:$([bool]$Environment) } catch { Write-Output $_.Exception.Message; exit 3 }
if (@($cur._failed).Count) {
    Write-Output ("WARNING: the saved login did not decrypt ({0}). Enter new values to replace it (the old store is kept as local\secrets\pega.json.bak1)." -f (@($cur._failed) -join ', '))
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
if (-not $sv['user'] -and -not $cur.user) { Write-Output 'Not saved: a username is required.'; exit 2 }
if (-not $pwd -and -not $cur.password) { Write-Output 'Not saved: a password is required.'; exit 2 }
if ($sv.Count) {
    try { Set-PegaCreds $Environment $sv } catch { Write-Output $_.Exception.Message; exit 3 }
    Write-Output ("Saved in local\secrets\pega.json: {0} (values not shown; DPAPI, this Windows user)." -f (@($sv.Keys) -join ', '))
} else {
    Write-Output 'No changes.'
}
exit 0
