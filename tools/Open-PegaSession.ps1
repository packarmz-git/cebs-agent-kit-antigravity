<#
.SYNOPSIS
  How to open Pega for the agents. Default: prints the env URL and the Playwright MCP steps.
.DESCRIPTION
  Default (Playwright MCP browser, the way agents browse Pega):
    1. Once: the playwright server in Antigravity's MCP settings (see README: Playwright MCP; tools\Enable-PlaywrightMcp.ps1 -Check).
    2. The agent opens the URL with browser_navigate (the server starts with Antigravity; if the browser tools are missing,
       refresh the server in the MCP settings).
    3. The agent signs in with config.json pegaLogin (the xxxxx_Bot operator) on the non-LDAP /prweb/ URL.
       Use the LDAP /prweb/PRWebLDAP1/ form only if needed, then hand the window to the user to log in
       (same stop-and-wait as Dynatrace / Octane).
  -External: open Microsoft Edge with the agent's own profile folder (.sessions\<agent>) instead (1.1.8 behaviour);
    -InPrivate for a throw-away window, -PrintOnly prints the Edge command line.
  URL (1.1.33): -Env L1..L6 = that env's Pega URL from config\environments.json (shared). If it is missing, exit 3 + an ASK line
  (the kit owner adds it to the shared file, or a personal test uses tools\Memory.ps1 Pega-Url -Env <L?> -Url .. / localOverrides).
  No -Env = the default env (pegaEnv). No host is hardcoded in the kit.
  Production hosts (config.prodHostPatterns) and hosts outside the allowlist are refused in every mode.
  This script prints the URL only; it never asks for or stores credentials. The agent signs in in Playwright with config.json pegaLogin (Get-ConfigValue.ps1) on the non-LDAP /prweb/ URL when a sign-in page appears. If a resolved URL contains /PRWebLDAP1/, it is rewritten to /prweb/ first.
.EXAMPLE
  .\tools\Open-PegaSession.ps1
  .\tools\Open-PegaSession.ps1 -Url portal
  .\tools\Open-PegaSession.ps1 -Env L3   # that env's URL from config\environments.json
  .\tools\Open-PegaSession.ps1 -Agent pegadev -External
  .\tools\Open-PegaSession.ps1 -Agent qa -External -InPrivate
  .\tools\Open-PegaSession.ps1 -List
#>
param([string]$Agent = 'pegadev', [string]$Url = 'devstudio', [ValidateSet('', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')][string]$Env = '', [switch]$InPrivate, [switch]$List, [switch]$PrintOnly, [switch]$External)
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig
$sd = [string]$cfg.sessionsDir; if (-not $sd) { $sd = '.sessions' }
if (-not [System.IO.Path]::IsPathRooted($sd)) { $sd = Join-Kit $sd }
if ($List) {
    if (-not (Test-Path -LiteralPath $sd)) { Write-Output 'No sessions yet.'; exit 0 }
    Get-ChildItem -LiteralPath $sd -Directory | ForEach-Object { Write-Output ("{0,-14} last used {1}" -f $_.Name, $_.LastWriteTime.ToString('yyyy-MM-dd HH:mm')) }
    exit 0
}
$key = Resolve-AgentKey $Agent
if (-not $key) { Write-Error "Unknown agent '$Agent'. Known: $($script:CebsAgents.Keys -join ', ')"; exit 1 }
# 1.1.33: no hardcoded host - the env's Pega URL from config\environments.json (localOverrides for a personal test)
switch ($Url.ToLower()) {
    'devstudio' { $Url = $(if ($Env) { Resolve-PegaEnvUrl $Env } else { [string]$cfg.devStudioUrl }) }
    'portal' { $Url = $(if ($Env) { Resolve-PegaEnvUrl $Env } else { [string]$cfg.pegaPortalUrl }) }
}
if (-not $Url -and -not $Env -and [string]$cfg.pegaHost) { $Url = 'https://' + [string]$cfg.pegaHost + '/prweb/' + $(if ([string]$cfg.pegaApp) { 'app/' + [string]$cfg.pegaApp + '/' } else { '' }) }
if (-not $Url) { $Url = Resolve-PegaEnvUrl $Env }
if (-not $Url) { Write-Output (Get-PegaUrlAsk $Env); exit 3 }
$rawUrl = $Url
$Url = Convert-ToPegaNonLdapUrl $Url
if ($Url -cne $rawUrl) { Write-Output '[Open-PegaSession] using non-LDAP /prweb/ form for bot login (rewritten from /PRWebLDAP1/).' }
Assert-NotProd $Url
Assert-NotPaused
if (-not $External) {
    Write-Output "Pega for the agents - Playwright MCP browser (its own Edge window):"
    Write-Output "  1. Once: the playwright server must be listed and running in Antigravity's MCP settings (tools\Enable-PlaywrightMcp.ps1 -Check)."
    Write-Output "  2. Ask the agent to open Pega (browser_navigate)."
    Write-Output "  3. If the browser tools are missing, refresh the playwright server in Antigravity's MCP settings, then say continue."
    Write-Output "  4. The agent opens: $Url  (browser_navigate, non-LDAP /prweb/ form). Sign in with config.json pegaLogin (xxxxx_Bot). LDAP / SSO: hand the window to the user and wait."
    Write-Output "  External Edge profile instead: tools\Open-PegaSession.ps1 -Agent $key -External"
    exit 0
}
$edge = [string]$cfg.edgePath
if (-not $edge) {
    foreach ($c in @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe", "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe")) {
        if ($c -and (Test-Path -LiteralPath $c)) { $edge = $c; break }
    }
}
if (-not $edge) { $edge = 'msedge' }
$prof = Join-Path $sd $key
$argList = @()
if ($InPrivate) { $argList += '-inprivate' }
else { [void](Ensure-Dir $prof); $argList += ('--user-data-dir="' + $prof + '"'); $argList += '--no-first-run'; $argList += '--no-default-browser-check' }
$argList += ('"' + $Url + '"')
Write-Host "Agent $key -> $(if ($InPrivate) { 'InPrivate window' } else { "profile $prof" })"
Write-Host "URL: $Url"
Write-Host 'The agent signs in with config.json pegaLogin on the non-LDAP /prweb/ URL. LDAP / SSO: hand the window to the user and wait.'
if ($PrintOnly) { Write-Output ($edge + ' ' + ($argList -join ' ')); exit 0 }
Start-Process -FilePath $edge -ArgumentList $argList | Out-Null
Write-Output $prof
