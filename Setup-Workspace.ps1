<#
.SYNOPSIS
  One-time (and re-runnable) setup of the CEBS Agent Kit workspace for Antigravity. No admin needed. Never deletes anything.
.DESCRIPTION
  Run it once from the kit folder after you open the folder in Antigravity (or any time later; it is idempotent):
    - unblocks the PowerShell scripts (downloaded zip)
    - creates config.json from config.example.json (if missing) and the runtime folders (local, memory, work)
    - builds the application primer and the kit index (docs\kit-index.md)
    - installs the pinned Oracle driver for tools\Db-Query.ps1 (skip with -NoDriver)
    - clones / updates the CEBS API (Swagger) portal next to the kit (skip with -NoApiPortal)
    - checks Node.js for the Playwright MCP server and prints what is left to do
  Every step only warns on failure.
  -RegisterDailyUpdate   optional: register a per-user Windows scheduled task that runs tools\Update-Kit.ps1
                         once a day at 07:00 (this PC only; no admin needed). -UnregisterDailyUpdate removes it.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1 -NoDriver -NoApiPortal
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1 -RegisterDailyUpdate
#>
param([switch]$NoDriver, [switch]$NoApiPortal, [switch]$RegisterDailyUpdate, [switch]$UnregisterDailyUpdate)
$ErrorActionPreference = 'Stop'
$kit = $PSScriptRoot
$taskName = 'CEBS-Agent-Kit-Update'
function Register-DailyKitUpdate {
    if ($env:OS -ne 'Windows_NT') { Write-Host 'Daily update task: skipped (Windows only).'; return }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $ps)) { $ps = 'powershell.exe' }
    $script = Join-Path $kit 'tools\Update-Kit.ps1'
    $tr = '"' + $ps + '" -NoProfile -ExecutionPolicy Bypass -File "' + $script + '"'
    $arg = @('/Create', '/F', '/TN', $taskName, '/TR', $tr, '/SC', 'DAILY', '/ST', '07:00', '/RL', 'LIMITED')
    $o = & schtasks.exe @arg 2>&1
    if ($LASTEXITCODE -eq 0) { Write-Host "Registered daily kit update (07:00, this user): scheduled task '$taskName'." }
    else { Write-Host ("WARNING: could not register the daily update task: " + ($o -join ' ')) }
}
function Unregister-DailyKitUpdate {
    if ($env:OS -ne 'Windows_NT') { Write-Host 'Daily update task: skipped (Windows only).'; return }
    $o = & schtasks.exe /Delete /F /TN $taskName 2>&1
    if ($LASTEXITCODE -eq 0) { Write-Host "Removed scheduled task '$taskName'." }
    else { Write-Host ("No daily update task to remove (or it could not be deleted): " + ($o -join ' ')) }
}
if ($UnregisterDailyUpdate -and -not $RegisterDailyUpdate) { Unregister-DailyKitUpdate; exit 0 }
function Step([string]$rel, [object[]]$argv, [string]$prefix = '') {
    $p = Join-Path $kit $rel; if (-not (Test-Path -LiteralPath $p)) { return }
    try {
        & powershell -NoProfile -ExecutionPolicy Bypass -File $p @argv 2>&1 | ForEach-Object { Write-Host ($prefix + $_) }
    } catch { Write-Host "WARNING: step $rel skipped: $($_.Exception.Message)" }
    $global:LASTEXITCODE = 0
}
Get-ChildItem -LiteralPath $kit -Recurse -File | Where-Object { @('.ps1', '.psm1') -contains $_.Extension.ToLower() } | ForEach-Object { try { Unblock-File -LiteralPath $_.FullName } catch { } }
$cfg = Join-Path $kit 'config.json'
if (-not (Test-Path -LiteralPath $cfg)) {
    Copy-Item -LiteralPath (Join-Path $kit 'config.example.json') -Destination $cfg
    Write-Host 'Created config.json from config.example.json (your Pega URLs are asked once per environment by the agent).'
}
$gem = Join-Path $kit 'GEMINI.md'
$gex = Join-Path $kit 'GEMINI.example.md'
if ((-not (Test-Path -LiteralPath $gem)) -and (Test-Path -LiteralPath $gex)) {
    Copy-Item -LiteralPath $gex -Destination $gem
    Write-Host 'Created GEMINI.md from GEMINI.example.md (your personal memory, auto-loaded into every chat; gitignored).'
}
foreach ($d in @('local', 'memory\shared', 'memory\archive', 'work', 'work\_shared')) {
    $p = Join-Path $kit $d; if (-not (Test-Path -LiteralPath $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null }
}
Step 'tools\V1.ps1' @('Repair-Config')
Step 'tools\Build-AppPrimer.ps1' @()
Step 'tools\Build-KitIndex.ps1' @()
Step 'tools\Audit-Skills.ps1' @('-Write')
if (-not $NoDriver) { Step 'tools\Db-Query.ps1' @('-InstallDriver') '  [driver] ' }
if (-not $NoApiPortal) { Step 'tools\Sync-ApiPortal.ps1' @() }
Step 'tools\Register-ApiUrls.ps1' @()
Step 'tools\Update-Dashboard.ps1' @('-Action', 'Render')
Write-Host ''
Write-Host 'Playwright MCP (the agents browse Pega with it):'
Step 'tools\Enable-PlaywrightMcp.ps1' @('-Check') '  '
Write-Host ''
Write-Host 'Next steps (see README.md):'
Write-Host '  1. Add the playwright server in Antigravity: Agent panel > ... > MCP Servers > Manage MCP Servers > View raw config (paste playwright\mcp_config.json).'
Write-Host '  2. Your personal tokens: ask the agent "check my tokens" (workflow /setup-tokens) - a secure window opens for each; nothing is stored in files.'
Write-Host '  3. In Antigravity, File > Open Folder on this directory; start a new conversation and describe the task (type / for workflows).'
Step 'tools\Kit-Health.ps1' @()
Write-Host ''
if (Test-Path -LiteralPath (Join-Path $kit '.git')) {
    Write-Host 'Updates: this is a git clone. Later, run tools\Update-Kit.ps1 (or /update-kit) to pull the latest skills, KB and team memory.'
} else {
    Write-Host 'Updates: this folder is not a git clone. To receive updates, clone https://github.com/packarmz-git/cebs-agent-kit-antigravity.git and Open Folder on that clone.'
}
if ($UnregisterDailyUpdate) { Unregister-DailyKitUpdate }
elseif ($RegisterDailyUpdate) { Register-DailyKitUpdate }
$global:LASTEXITCODE = 0
exit 0
