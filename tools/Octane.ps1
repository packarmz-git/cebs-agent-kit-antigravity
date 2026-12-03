<#
.SYNOPSIS
  Retired: ALM Octane has no API access in this kit. Use the Playwright UI instead.
.DESCRIPTION
  Not the path to use. Every command prints this message and exits 2. Do Octane work in the Playwright Edge window
  (skill octane-browser, workflow /octane). Navigate to
  https://almoctane-ams.saas.microfocus.com/ui/?&p=642011/6006
  (config.json octane.baseUrl / sharedSpaceId / workspaceId). Hand off sign-in: stop on the
  sign-in page, ask the user to log in, and wait until they say they are done. Never type
  credentials. Then look up, comment, create or update items in the UI and verify with a snapshot.

  A work-item Octane id, once the user confirms it from the UI:
    .\tools\Pipeline.ps1 Set -Id <ID> -Octane <id>
.EXAMPLE
  .\tools\Octane.ps1
#>
param([Parameter(Position = 0)][string]$Command = '')
$ErrorActionPreference = 'Stop'
Write-Output 'Not the path to use. RETIRED: Octane has no API access. Do not use this script or an Octane API key.'
Write-Output 'Use the Playwright UI flow (skill octane-browser, workflow /octane).'
Write-Output 'Open https://almoctane-ams.saas.microfocus.com/ui/?&p=642011/6006 (config.json octane) in the kit Playwright browser, hand off sign-in to the user, then look up, comment or update items in the UI.'
exit 2
