<#
.SYNOPSIS
  One-time (and re-runnable) setup of the CEBS Agent Kit workspace for Antigravity. No admin needed. Never deletes anything.
.DESCRIPTION
  Run it once from the kit folder after you open the folder in Antigravity (or any time later; it is idempotent):
    - checks that config.json exists (it never creates it; copy config.template.json yourself) and creates the runtime folders (local, memory, work, tmp; all gitignored)
    - builds the application primer (local\instructions, gitignored) and checks the kit index; it never modifies tracked repo files
    - installs the pinned Oracle driver for tools\Db-Query.ps1 (skip with -NoDriver)
    - clones / updates the CEBS API (Swagger) portal next to the kit (skip with -NoApiPortal)
    - checks Node.js for the Playwright MCP server and prints what is left to do
  Every step only warns on failure.
  Every run also writes local\daily-kit-update.automation.md (from the template) and checks for an
  existing Antigravity Automation (marker CEBS-KIT-DAILY-UPDATE). If none is found, it prints steps
  for the agent or the dev to create a daily 07:00 automation; it does not invent one in the
  Automations UI. -RegisterDailyUpdate is an optional Windows Task Scheduler fallback only.
  -UnregisterDailyUpdate removes that Windows task.
.EXAMPLE
  .\Setup-Workspace.ps1
  .\Setup-Workspace.ps1 -NoDriver -NoApiPortal
  .\Setup-Workspace.ps1 -RegisterDailyUpdate
#>
param([switch]$NoDriver, [switch]$NoApiPortal, [switch]$RegisterDailyUpdate, [switch]$UnregisterDailyUpdate)
$ErrorActionPreference = 'Stop'
$kit = $PSScriptRoot
$taskName = 'CEBS-Agent-Kit-Update'
function Register-DailyKitUpdate {
    if ($env:OS -ne 'Windows_NT') { Write-Host 'Daily update task: skipped (Windows only).'; return }
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $ps)) { $ps = 'powershell.exe' }
    $tr = $ps + ' -Command "Set-Location -LiteralPath ''' + $kit + '''; .\tools\Update-Kit.ps1"'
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

function Find-DailyKitUpdateAutomation {
    foreach ($root in @(Get-GeminiSidecarRoots)) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $root -Filter 'sidecar.json' -Recurse -File -ErrorAction SilentlyContinue)) {
            try { $raw = [System.IO.File]::ReadAllText($f.FullName) } catch { continue }
            if ($raw -notmatch 'CEBS-KIT-DAILY-UPDATE') { continue }
            $name = $f.Directory.Name
            try {
                $j = $raw | ConvertFrom-Json
                if ($j.PSObject.Properties['display_name'] -and $j.display_name) { $name = [string]$j.display_name }
            } catch { }
            [pscustomobject]@{ name = $name; path = $f.FullName }
        }
    }
}

function Install-DailyKitUpdateAutomation {
    # Idempotent: refresh local\daily-kit-update.automation.md from the template, skip creating
    # anything if an Antigravity Automation with marker CEBS-KIT-DAILY-UPDATE already exists,
    # otherwise print create steps for the agent or the dev.
    $src = Join-Path $kit 'templates\daily-kit-update.automation.md'
    $dst = Join-Path $kit 'local\daily-kit-update.automation.md'
    if (Test-Path -LiteralPath $src) {
        $dir = Split-Path -Parent $dst
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Copy-Item -LiteralPath $src -Destination $dst -Force
        Write-Host "Daily kit-update automation prompt written to local\daily-kit-update.automation.md"
    } else {
        Write-Host 'WARNING: templates\daily-kit-update.automation.md is missing; cannot write the daily automation prompt.'
    }
    $hits = @(Find-DailyKitUpdateAutomation)
    if ($hits.Count) {
        foreach ($h in $hits) { Write-Host ("Daily kit-update automation: already present (" + $h.name + ").") }
        return
    }
    Write-Host 'Daily kit-update automation: not found in Antigravity Automations (~/.gemini/config/sidecars).'
    Write-Host 'AGENT: CREATE-DAILY-UPDATE-AUTOMATION'
    Write-Host 'Create a Daily 07:00 automation (computer timezone) with /automation, using the prompt in templates\daily-kit-update.automation.md (also copied to local\daily-kit-update.automation.md). New automations start Paused; ask the dev to review permissions, turn it on, and optionally run a test so unattended runs can execute tools\Update-Kit.ps1 and tools\Apply-KitActions.ps1.'
    Write-Host 'If /automation is not available in this surface, ask the dev to follow docs\SETUP.md (Daily kit update automation).'
}

if ($UnregisterDailyUpdate -and -not $RegisterDailyUpdate) { Unregister-DailyKitUpdate; exit 0 }
function Step([string]$rel, [object[]]$argv, [string]$prefix = '') {
    $p = Join-Path $kit $rel; if (-not (Test-Path -LiteralPath $p)) { return }
    try {
        & $p @argv 2>&1 | ForEach-Object { Write-Host ($prefix + $_) }
    } catch { Write-Host "WARNING: step $rel skipped: $($_.Exception.Message)" }
    $global:LASTEXITCODE = 0
}
$cfg = Join-Path $kit 'config.json'
if (-not (Test-Path -LiteralPath $cfg)) {
    Write-Host 'WARNING: config.json is missing. Copy config.template.json to config.json in the kit folder and replace the <CAPS> placeholders with your own values (the kit never creates this file for you). Then run .\tools\Kit-Health.ps1 -Config.'
}
$gem = Join-Path $kit 'GEMINI.md'
$gex = Join-Path $kit 'GEMINI.example.md'
if ((-not (Test-Path -LiteralPath $gem)) -and (Test-Path -LiteralPath $gex)) {
    Copy-Item -LiteralPath $gex -Destination $gem
    Write-Host 'Created GEMINI.md from GEMINI.example.md (your personal memory, auto-loaded into every chat; gitignored).'
}
if (Test-Path -LiteralPath (Join-Path $kit 'credentials.json')) {
    Write-Host 'Note: a leftover credentials.json is still present. Tools read it as a fallback; prefer moving those values into config.json.'
}
foreach ($d in @('local', 'memory\shared', 'memory\archive', 'work', 'work\_shared', 'tmp')) {
    $p = Join-Path $kit $d; if (-not (Test-Path -LiteralPath $p)) { New-Item -ItemType Directory -Path $p -Force | Out-Null }
}
Step 'tools\V1.ps1' @('Repair-Config')
Step 'tools\Build-AppPrimer.ps1' @()
Step 'tools\Build-KitIndex.ps1' @('-Check')
Step 'tools\Audit-Skills.ps1' @('-Check')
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
Write-Host '  2. Open config.json and fill the placeholders (Pega login, VersionOne token, Oracle passwords, Dynatrace tokens). Check with .\tools\Kit-Health.ps1 -Config.'
Write-Host '  3. In Antigravity, File > Open Folder on this directory; start a new conversation and describe the task (type / for workflows).'
Step 'tools\Kit-Health.ps1' @()
Write-Host ''
if (Test-Path -LiteralPath (Join-Path $kit '.git')) {
    Write-Host 'Updates: this is a git clone. Later, run tools\Update-Kit.ps1 (or /update-kit) to pull the latest skills, KB and team memory.'
} else {
    Write-Host 'Updates: this folder is not a git clone. To receive updates, clone https://github.com/packarmz-git/cebs-agent-kit-antigravity.git and Open Folder on that clone.'
}
Write-Host ''
Install-DailyKitUpdateAutomation
if ($UnregisterDailyUpdate) { Unregister-DailyKitUpdate }
elseif ($RegisterDailyUpdate) { Register-DailyKitUpdate }
$global:LASTEXITCODE = 0
exit 0
