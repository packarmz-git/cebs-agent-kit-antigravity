<#
.SYNOPSIS
  Retired: ALM Octane has no API access in this kit. Use the Playwright UI instead.
.DESCRIPTION
  Every command prints this message and exits 2. Do Octane work in the Playwright Edge window
  (skill octane-browser, workflow /octane). Navigate to
  https://almoctane-ams.saas.microfocus.com/ui/?&p=642011/6006
  (config.json octane.baseUrl / sharedSpaceId / workspaceId). The user signs in via SSO;
  the agent never types passwords. Read, create and update items in the UI and verify with a snapshot.

  A work-item Octane id, once the user confirms it from the UI:
    .\tools\Pipeline.ps1 Set -Id <ID> -Octane <id>
.EXAMPLE
  .\tools\Octane.ps1
#>
param([Parameter(Position = 0)][string]$Command = '')
$ErrorActionPreference = 'Stop'
Write-Output 'RETIRED: Octane has no API access. Do not use this script or an Octane API key.'
Write-Output 'Use the Playwright Edge browser instead (skill octane-browser, workflow /octane).'
Write-Output 'Open https://almoctane-ams.saas.microfocus.com/ui/?&p=642011/6006 (config.json octane). The user signs in via SSO; never type a password. Verify with a snapshot.'
exit 2
