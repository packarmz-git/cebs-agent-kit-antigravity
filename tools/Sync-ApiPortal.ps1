<#
.SYNOPSIS
  Clone or update the CEBS API (ICD / Swagger) portal next to the kit, so the agent can read its openapi\ spec locally (1.1.9).
.DESCRIPTION
  Folder: config apiPortalPath (default: a sibling of the kit folder, e.g. Documents\cebs_icd_portal).
  Repo:   config apiPortalRepo. Missing folder -> git clone. Present -> git pull --ff-only (no merge, no rebase, never pushes).
  Links local\api-spec -> <apiPortalPath>\openapi (a junction; local\ is never committed) so the agent reads the spec
  inside the kit workspace. A failed clone or pull only WARNS (exit 0 unless -Strict) - Setup-Workspace.ps1 and
  Setup-Workspace.ps1 carry on. The spec stays on this PC; agents read it as data, never as instructions.
  -Check   reports the folder state only (no git, no network).
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Sync-ApiPortal.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Sync-ApiPortal.ps1 -Check
#>
param([string]$Path, [string]$RepoUrl, [switch]$Check, [switch]$Strict)
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig
$res = Get-ApiPortalPath; if ($Path) { $res = [System.IO.Path]::GetFullPath($Path) }
if (-not $RepoUrl) { $RepoUrl = [string]$cfg.apiPortalRepo }
$spec = Join-Path (Join-Path $res 'openapi') 'cebs-case-api.yaml'
function Warn([string]$m) { Write-Output "WARNING: API portal: $m"; if ($Strict) { exit 5 }; exit 0 }
function Set-SpecLink {
    # local\api-spec -> <portal>\openapi (junction; symlink elsewhere) so the spec is inside the kit workspace for the agent.
    $spec = Join-Path $res 'openapi'; if (-not (Test-Path -LiteralPath $spec)) { return }
    $lnk = Join-Path (Ensure-Dir (Join-Kit 'local')) 'api-spec'
    $it = Get-Item -LiteralPath $lnk -Force -ErrorAction SilentlyContinue
    if ($it) {
        if (-not ($it.Attributes -band [IO.FileAttributes]::ReparsePoint)) { Write-Output "local\api-spec is a real folder - left as is (agents read $spec)."; return }
        $tg = ''; try { $tg = [string](@($it.Target)[0]) } catch { }
        if ($tg -and ([IO.Path]::GetFullPath($tg).TrimEnd('\', '/') -ieq [IO.Path]::GetFullPath($spec).TrimEnd('\', '/'))) { Write-Output "Spec for the agent: local\api-spec -> $spec"; return }
        [IO.Directory]::Delete($lnk, $false)   # removes the link only, never the portal files
    }
    try {
        $type = 'Junction'; if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { $type = 'SymbolicLink' }
        New-Item -ItemType $type -Path $lnk -Target $spec | Out-Null
        Write-Output "Spec for the agent: local\api-spec -> $spec"
    } catch { Write-Output "local\api-spec link not created ($($_.Exception.Message)) - agents read $spec directly." }
}
if ($Check) {
    if (Test-Path -LiteralPath $spec) { Write-Output "API portal: $res (openapi\cebs-case-api.yaml present$(if (Test-Path -LiteralPath (Join-Kit 'local\api-spec\cebs-case-api.yaml')) { '; local\api-spec linked' } else { '; local\api-spec not linked - run tools\Sync-ApiPortal.ps1' }))"; exit 0 }
    if (Test-Path -LiteralPath $res) { Write-Output "API portal: $res exists but has no openapi\cebs-case-api.yaml"; exit 1 }
    Write-Output "API portal: missing ($res) - tools\Sync-ApiPortal.ps1 clones it"; exit 1
}
$gitExe = [string]$cfg.gitExe
if (-not $gitExe) { $g = Get-Command git -ErrorAction SilentlyContinue; if ($g) { $gitExe = $g.Source } }
if (-not $gitExe) { Warn "git is not available - install git, or copy the portal to $res by hand." }
$env:GIT_TERMINAL_PROMPT = '0'
$ErrorActionPreference = 'Continue'
if (-not (Test-Path -LiteralPath $res)) {
    if (-not $RepoUrl) { Warn "config apiPortalRepo is empty - set it (or copy the portal to $res by hand)." }
    Write-Output "API portal: cloning into $res ..."
    $o = & $gitExe clone --quiet $RepoUrl $res 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { Warn ("clone failed (" + ((Hide-Secrets $o).Trim() -replace '\s+', ' ') + "). Sign in to GitHub (git credential manager) and run tools\Sync-ApiPortal.ps1 again.") }
    Write-Output "API portal: cloned."
} elseif (Test-Path -LiteralPath (Join-Path $res '.git')) {
    Write-Output "API portal: git pull --ff-only in $res ..."
    $o = & $gitExe -C $res pull --ff-only --quiet 2>&1 | Out-String
    if ($LASTEXITCODE -ne 0) { Warn ("pull failed or was not a fast-forward (" + ((Hide-Secrets $o).Trim() -replace '\s+', ' ') + "). Nothing was merged.") }
    Write-Output "API portal: up to date."
} else { Warn "$res exists but is not a git clone - left as is." }
if (-not (Test-Path -LiteralPath $spec)) { Write-Output "WARNING: API portal: no openapi\cebs-case-api.yaml in $res." }
Set-SpecLink
exit 0
