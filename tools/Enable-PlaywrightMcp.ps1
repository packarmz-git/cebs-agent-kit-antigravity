<#
.SYNOPSIS
  Playwright MCP (@playwright/mcp, Apache-2.0, run with npx) for Antigravity: checks Node.js, writes a config with this
  kit's absolute profile and download folders, and optionally merges it into your Antigravity MCP config.
.DESCRIPTION
  The agents browse Pega (Dev Studio, the CEBS portal) through the Playwright MCP server named 'playwright'. It opens its own
  Edge window with a persistent profile, so you sign in to Pega once there (again when the session expires).
  Needs Node.js 18+ (node and npx on PATH).
  -Check     report node/npx, the server entries found in the Antigravity MCP config files, and the kit config (changes nothing)
  -Write     write playwright\mcp_config.local.json (absolute --user-data-dir .sessions\playwright and --output-dir .playwright-mcp)
             and print it, ready to paste into Antigravity: Agent panel > ... > MCP Servers > Manage MCP Servers > View raw config
  -Install   merge the 'playwright' entry (and with -PerRole the role entries) into the Antigravity MCP config file that exists
             (a backup <name>.bak-<stamp> is written first; other servers are kept). No file found: nothing is changed.
  -PerRole   also add playwright-<role> servers (one browser profile per role, DISABLED by default: enable one in the MCP
             settings when you run two roles in parallel; the whole workspace should stay under 100 MCP tools).
  -Browser   msedge (default) or chrome
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Enable-PlaywrightMcp.ps1 -Check
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Enable-PlaywrightMcp.ps1 -Write
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Enable-PlaywrightMcp.ps1 -Install
#>
param([switch]$Check, [switch]$Write, [switch]$Install, [switch]$PerRole, [ValidateSet('msedge', 'chrome')][string]$Browser = 'msedge')
. "$PSScriptRoot\_Common.ps1"
$Pin = '0.0.84'
try { $pv = [string](Get-KitConfig)['playwrightMcpVersion']; if ($pv -match '^\d+\.\d+\.\d+([-.][\w.]+)?$') { $Pin = $pv } } catch { }
$Roles = @('pegadevlead', 'pegadev', 'architect', 'qa', 'defects')
$kit = (Get-KitRoot).TrimEnd('\', '/')
$outDir = Join-Path $kit '.playwright-mcp'

function New-Entry([string]$profileName, [bool]$disabled) {
    $a = @('-y', ('@playwright/mcp@' + $Pin), '--caps=vision', '--snapshot-boxes', '--browser', $Browser, '--user-data-dir', (Join-Path $kit ('.sessions\' + $profileName)), '--output-dir', $outDir)
    $e = [ordered]@{ command = 'npx'; args = $a }
    if ($disabled) { $e['disabled'] = $true }
    return $e
}
function Get-Servers {
    $s = [ordered]@{}
    $s['playwright'] = New-Entry 'playwright' $false
    if ($PerRole) { foreach ($r in $Roles) { $s['playwright-' + $r] = New-Entry ('playwright-' + $r) $true } }
    return $s
}
function Get-ConfigCandidates {
    $h = $env:USERPROFILE; if (-not $h) { $h = $HOME }
    $l = @()
    if ($h) {
        $l += (Join-Path $h '.gemini\antigravity\mcp_config.json')
        $l += (Join-Path $h '.gemini\config\mcp_config.json')
    }
    $l += (Join-Path $kit '.agent\mcp_config.json')
    $l += (Join-Path $kit '.agents\mcp_config.json')
    return $l
}
function Read-JsonFile([string]$p) {
    $t = [System.IO.File]::ReadAllText($p)
    if (-not $t.Trim()) { return $null }
    return ($t | ConvertFrom-Json)
}
function Save-Json([string]$p, $obj) {
    $d = Split-Path $p -Parent; if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    $json = $obj | ConvertTo-Json -Depth 12
    [System.IO.File]::WriteAllText($p, $json, (New-Object System.Text.UTF8Encoding $false))
}

$node = Get-Command node -ErrorAction SilentlyContinue; $npx = Get-Command npx -ErrorAction SilentlyContinue
if ($Check -or (-not $Write -and -not $Install)) {
    $nv = ''; if ($node) { try { $nv = (& node --version 2>$null | Out-String).Trim() } catch { } }
    Write-Output ('Node.js: ' + $(if ($node) { "found $nv" } else { 'NOT found (install Node.js 18+ first: https://nodejs.org)' }) + '; npx: ' + $(if ($npx) { 'found' } else { 'NOT found' }))
    foreach ($c in (Get-ConfigCandidates)) {
        if (-not (Test-Path -LiteralPath $c)) { Write-Output ("  not present: $c"); continue }
        $st = 'no playwright server entry'
        try { $j = Read-JsonFile $c; if ($j -and $j.PSObject.Properties['mcpServers'] -and $j.mcpServers.PSObject.Properties['playwright']) { $st = 'playwright server entry present' } } catch { $st = 'not valid JSON' }
        Write-Output ("  $c : $st")
    }
    Write-Output 'Add the server once: Antigravity > Agent panel > ... > MCP Servers > Manage MCP Servers > View raw config, paste playwright\mcp_config.json (or the output of -Write), save, then refresh.'
    exit 0
}
$servers = Get-Servers
if ($Write) {
    $o = [ordered]@{ mcpServers = $servers }
    $lp = Join-Kit 'playwright\mcp_config.local.json'
    Save-Json $lp $o
    Write-Output ("Written: playwright\mcp_config.local.json (browser $Browser, @playwright/mcp@$Pin, profile $kit\.sessions\playwright).")
    Write-Output 'Paste its content into Antigravity: Agent panel > ... > MCP Servers > Manage MCP Servers > View raw config (merge it with any servers already there), save, refresh.'
    Write-Output ([System.IO.File]::ReadAllText($lp))
    exit 0
}
if ($Install) {
    if (-not $node -or -not $npx) { Write-Output 'NOT INSTALLED: Node.js 18+ with npx is needed on PATH (https://nodejs.org). Nothing changed.'; exit 1 }
    $done = 0
    foreach ($c in (Get-ConfigCandidates)) {
        if (-not (Test-Path -LiteralPath $c)) { continue }
        if ($c -like "$kit*") { continue }
        try {
            $j = Read-JsonFile $c
            $bak = $c + '.bak-' + (Get-Date -Format 'yyyyMMdd-HHmmss'); Copy-Item -LiteralPath $c -Destination $bak -Force
            $m = [ordered]@{}
            if ($j -and $j.PSObject.Properties['mcpServers']) { foreach ($pp in $j.mcpServers.PSObject.Properties) { $m[$pp.Name] = $pp.Value } }
            foreach ($k in $servers.Keys) { $m[$k] = $servers[$k] }
            $root = [ordered]@{}
            if ($j) { foreach ($pp in $j.PSObject.Properties) { if ($pp.Name -ne 'mcpServers') { $root[$pp.Name] = $pp.Value } } }
            $root['mcpServers'] = $m
            Save-Json $c $root
            Write-Output "Merged the playwright server into $c (backup: $bak). Refresh the MCP servers in Antigravity."
            $done++
        } catch { Write-Output "Could not merge into ${c}: $($_.Exception.Message)" }
    }
    if (-not $done) { Write-Output 'No Antigravity MCP config file found (open Antigravity once, or use -Write and paste). Nothing changed.' }
    exit 0
}
