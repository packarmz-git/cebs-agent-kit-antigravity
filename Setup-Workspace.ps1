<#
.SYNOPSIS
  One-time (and re-runnable) setup of the CEBS Agent Kit workspace for Antigravity. No admin needed. Never deletes anything.
.DESCRIPTION
  Run it once from the kit folder after you open the folder in Antigravity (or any time later; it is idempotent):
    - checks that config.json exists (it never creates it; the dev gets config.json from Marshal Packard) and creates the runtime folders (local, memory, work, tmp; all gitignored)
    - builds the application primer (local\instructions, gitignored) and checks the kit index; it never modifies tracked repo files
    - installs the pinned Oracle driver for tools\Db-Query.ps1 (skip with -NoDriver)
    - clones / updates the CEBS API (Swagger) portal next to the kit (skip with -NoApiPortal)
    - checks Node.js for the Playwright MCP server and prints what is left to do
  Every step only warns on failure.
  Every run also writes local\daily-kit-update.automation.md (from the template) and checks for an
  existing Antigravity Automation (marker CEBS-KIT-DAILY-UPDATE). If none is found, it prints
  AGENT: CREATE-DAILY-UPDATE-AUTOMATION. If the automation exists but is still paused, it prints
  AGENT: PROMPT-ENABLE-AUTOMATION so the agent tells the dev to turn it on, run a test, and
  approve permissions. It does not invent or enable one in the Automations UI.
  Every run also checks the local OneDrive path for the optional top-level
  Enterprise Case Documents library sync (local\enterprise-case-documents-sync.json; older
  local\team-sync.json files are still read). If it is missing, it prints
  AGENT: SETUP-SHAREPOINT-SYNC (sync the TOP-LEVEL Documents library of the
  Enterprise Case SharePoint site, not a team folder or subfolder; never ask for
  credentials). Team instructions stay in team\<CODE>\SCOPE.md; the reminder does
  not block work when sync is not set up.
  Every run also checks the TEAM SharePoint folder where PPM documents are filed (local\team-ppm-folder.json,
  recorded with tools\Show-TeamPpmFolder.ps1 -Path). If it is missing, it prints AGENT: SETUP-TEAM-PPM-FOLDER
  (sync your team's SharePoint library with OneDrive and give the agent the local folder that contains
  "PPM - TC + CR"). This is separate from the kit-wide Enterprise Case Documents sync and never blocks work.
  -RegisterDailyUpdate is an optional Windows Task Scheduler fallback only.
  -UnregisterDailyUpdate removes that Windows task.
.EXAMPLE
  .\Setup-Workspace.ps1
  .\Setup-Workspace.ps1 -NoDriver -NoApiPortal
  .\Setup-Workspace.ps1 -RegisterDailyUpdate
#>
param([switch]$NoDriver, [switch]$NoApiPortal, [switch]$RegisterDailyUpdate, [switch]$UnregisterDailyUpdate)
$ErrorActionPreference = 'Stop'
$kit = $PSScriptRoot
. (Join-Path $kit 'tools\_DailyAutomation.ps1')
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

function Install-DailyKitUpdateAutomation {
    # Idempotent: refresh local\daily-kit-update.automation.md from the template, then print
    # CREATE or PROMPT-ENABLE-AUTOMATION (when the sidecar exists but is still paused).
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
    Show-DailyKitUpdateAutomationStatus | ForEach-Object { Write-Host $_ }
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
    Write-Host 'WARNING: config.json is missing. Get your config.json from Marshal Packard and save it in the kit folder (next to Setup-Workspace.ps1). Do not create or fill it yourself. Then run .\tools\Kit-Health.ps1 -Config.'
}
$gem = Join-Path $kit 'GEMINI.md'
$gex = Join-Path $kit 'GEMINI.example.md'
if ((-not (Test-Path -LiteralPath $gem)) -and (Test-Path -LiteralPath $gex)) {
    Copy-Item -LiteralPath $gex -Destination $gem
    Write-Host 'Created GEMINI.md from GEMINI.example.md (your personal memory, auto-loaded into every chat; gitignored).'
}
if (Test-Path -LiteralPath (Join-Path $kit 'credentials.json')) {
    Write-Host 'Note: a leftover credentials.json is still present. Tools read it as a fallback; get an updated config.json from Marshal Packard that includes those values.'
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
Write-Host '  2. Save the config.json you got from Marshal Packard in this folder (do not create or fill it yourself). Check with .\tools\Kit-Health.ps1 -Config; send any missing field it names to Marshal Packard for an updated file.'
Write-Host '  3. In Antigravity, File > Open Folder on this directory; start a new conversation and describe the task (type / for workflows).'
Step 'tools\Kit-Health.ps1' @()
Write-Host ''
if (Test-Path -LiteralPath (Join-Path $kit '.git')) {
    Write-Host 'Updates: this is a git clone. Later, run tools\Update-Kit.ps1 (or /update-kit) to pull the latest skills, KB and team memory.'
} else {
    Write-Host 'Updates: this folder is not a git clone. To receive updates, clone https://github.com/marshal-packard_fedex/cebs-agent-kit-antigravity.git (private: FedEx GitHub account via SSO, collaborator access from Marshal Packard) and Open Folder on that clone.'
}
Write-Host ''
Install-DailyKitUpdateAutomation
$sync = Join-Path $kit 'tools\Show-TeamSync.ps1'
if (Test-Path -LiteralPath $sync) {
    try { & $sync 2>&1 | ForEach-Object { Write-Host $_ } }
    catch { Write-Host ("WARNING: Show-TeamSync.ps1 skipped: " + $_.Exception.Message) }
}
$ppmf = Join-Path $kit 'tools\Show-TeamPpmFolder.ps1'
if (Test-Path -LiteralPath $ppmf) {
    try { & $ppmf 2>&1 | ForEach-Object { Write-Host $_ } }
    catch { Write-Host ("WARNING: Show-TeamPpmFolder.ps1 skipped: " + $_.Exception.Message) }
}
if ($UnregisterDailyUpdate) { Unregister-DailyKitUpdate }
elseif ($RegisterDailyUpdate) { Register-DailyKitUpdate }
$global:LASTEXITCODE = 0
exit 0
