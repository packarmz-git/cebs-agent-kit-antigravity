<#
.SYNOPSIS
  Export Pega rules as XML (ExportRuleXMLBatch URL printed for Playwright; -WaitOnly watches Downloads / tmp\downloads), extract to work\<ID>\exports\.
.DESCRIPTION
  Builds  <origin>/prweb/app/<app>/?pyActivity=%40baseclass.ExportRuleXMLBatch&RuleList=<URL-encoded list>
  1.1.15: the saved env URL may be any shape (https://host:port, .../prweb, .../prweb/app/<App>/..., .../PRServlet,
  .../PRAuth/..., with a query): only its origin, context root and app alias are used (Get-PegaExportUrl in _Common), so path
  segments are never doubled. <app> = -App, else the alias in the env URL, else config pegaApp. config exportUrlForm
  'servlet' = <origin>/prweb/PRServlet?pyActivity=... instead. The exact URL is printed as EXPORT: URL (and 'Export URL: ...').
  Host (1.1.33): -Env L1..L6 = that env's Pega URL from config\environments.json, else -PegaHost,
  else the default env (pegaEnv). None known -> exit 3 + an ASK line (ask the user which env / its URL once).
  RuleList = one rule per line:  Class|RuleName|RuleClass[|RuleSet[|Version]]   (no spaces; exact Applies-To class; * = INVALID ENTRY)
  How the URL is opened:
    Default (Antigravity): print the export URL and exit (same as -UrlOnly). The agent opens it with
                   browser_navigate in the Playwright Edge window (the only signed-in browser), then runs -WaitOnly.
    -UrlOnly       same as the default: print the URL, do not wait, do not open a browser.
    -WaitOnly      waits for a NEW export zip (newer than -SinceMinutes) after the agent opened the URL.
    -OpenDefaultBrowser  Start-Process the URL in the Windows default browser and wait (manual use only; that
                   browser is usually not signed in, so exports often TIMEOUT).
  Watches Downloads, <kit>\tmp\downloads (Playwright output/downloads dir), <kit>\.playwright-mcp\, %TEMP%\.playwright-mcp\, and %TEMP%\playwright*\; accepts RuleExports[-_]*.zip and any new file whose first bytes are PK\x03\x04 (GUID / no extension, including in Downloads); skips partial .crdownload/.tmp/.partial/.download; checks
  every -PollSec (config exportPollSec, 2 s, max 10), returns as soon as the zip is complete (same size on two checks and
  opens as a zip), prints a progress line about every 10 s, and stops with EXPORT: TIMEOUT after -NoStartSec (config
  exportNoStartSec, 45 s; 0 = off) when no download has started at all. -TimeoutSec (180) stays the hard limit.
  EXPORT: NEEDS-SIGNIN only when Pega sent its sign-in page instead of the zip (evidence), never for a mere timeout.
    -Agent <name> -External  opens it in that agent's external Edge profile (.sessions\<agent>, Open-PegaSession.ps1 -External).
  Playwright may save the download elsewhere: if the tool result names a saved file, or no zip arrives in Downloads, run
  -ZipPath <file> (ask the user where it went when unsure).
    (default)      print the URL for Playwright (do not launch the Windows default browser).
  Rules marked 'new' in <item>\architecture\rules-inventory.md are skipped with a warning until the journal shows they were
  created or saved (Log-Change) - there is nothing to export yet. A feature RSV (03-59) or major-only version fills the ruleset
  name only; the exact version is resolved at code review.
  Result (1.1.14, machine-readable last lines): EXPORT: OK <folder> (exit 0) | EXPORT: NEEDS-SIGNIN env=<env> signin=<url>
  (exit 4: Pega sent its sign-in page) | EXPORT: TIMEOUT env=<env> url=<export URL> (1.1.15, exit 5: no zip - NOT a sign-in;
  never run -SignIn for it) | EXPORT: NEEDS-URL env=<env> (exit 3) | EXPORT: NEEDS-APP (exit 3: config.json pegaApp is not set; get an updated config.json from Marshal Packard).
  -SignIn prints the env URL for the Playwright window (use -OpenDefaultBrowser only to Start-Process it). If a Pega login
  appears, the agent fills config.json pegaLogin with Get-ConfigValue.ps1, then browser_navigate the export URL again.
  This script never sees, asks for, or stores credentials. It polls Downloads / tmp\downloads / .playwright-mcp / %TEMP%\playwright* for a NEW
  RuleExports[-_]*.zip or a PK\x03\x04 blob (GUID names, any watched folder), normalizes to RuleExports_<stamp>.zip, extracts to
  work\<ID>\exports\<zipname>\ (-NoItem = work\_shared\exports\), writes _last_export.txt, logs the journal and prints _summary.txt.
  Rules default to work\<ID>\dev\rule-list.txt (written by Pega Dev Lead / Pega Dev at handoff).
  Only hosts on config.allowedHosts (Pega dev/test) are used; anything else is refused.
  1.1.16 rule names pass through as given (1.1.15 forced a leading period on Declare Expressions; on L1 every such key came
  back NOT FOUND). How ExportRuleXMLBatch finds a rule (its Java, 2026-10-19 copy): one SQL per line on the rule type's table,
  pxObjClass = <RuleClass> exactly and UPPER(pxInsName) LIKE '<CLASS>!<NAME>' | '<CLASS>!<NAME>-%' | '<CLASS>!<NAME>(%'
  (class * or - adds '%!<NAME>' and '<NAME>'); '_' is literal, ':' is any one character. Never pyRuleName, pzInsKey or
  pyPurpose - so the NAME must be what pxInsName holds after the '!' (for a Declare Expression that can differ from the
  target property as written in Dev Studio).
  NOT FOUND fallback: -Resolve [-DbEnv L?] takes the NOT FOUND lines of the last export (or -Rules), finds the real
  pxObjClass / pyClassName / pxInsName with ONE batched read-only Db-Query for all names (1.1.46; chunks of 200 names; LIKE
  on pxInsName and pyRuleName in config ruleLookupView, default pr4_rule_vw), LATEST version of each rule only unless
  -AllVersions (version history / branch copies), and runs the export again with Class|<name from pxInsName>|<pxObjClass>. -DbEnv given
  to a normal export = the fallback runs by itself when the zip lists NOT FOUND. DB env: -DbEnv, else -Env, else the env whose
  saved Pega URL has the export host; none -> EXPORT: NEEDS-DBENV + an ASK line (exit 3).
.EXAMPLE
  .\tools\Export-Rules.ps1 -Rules "FedEx-FW-EBSFW-Work|RunAutoAssignQueued|Rule-Obj-Activity","*|SetCreateStageData|Rule-Obj-Model"
  .\tools\Export-Rules.ps1 -RulesFile work\_shared\rules-to-export.txt
  .\tools\Export-Rules.ps1 -UrlOnly -Item B-1234567   # URL for the item's dev\rule-list.txt
  .\tools\Export-Rules.ps1 -WaitOnly -Review -Item B-1234567   # after opening that URL in the Playwright browser
  .\tools\Export-Rules.ps1 -Agent codereview -Review # open in CodeReview's own Edge profile
  .\tools\Export-Rules.ps1 -Env L3 -NoItem -Rules "*|SetCreateStageData|Rule-Obj-Model" -Review   # "export rule X": run this first
  .\tools\Export-Rules.ps1 -Env L3 -SignIn   # prints the env URL for Playwright after EXPORT: NEEDS-SIGNIN
  .\tools\Export-Rules.ps1 -OpenDefaultBrowser -Item B-1234567   # manual: open in the Windows default browser and wait
  .\tools\Export-Rules.ps1 -ZipPath C:\Users\me\Downloads\RuleExports_20261103-011759.zip   # extract an existing zip (or a GUID / extensionless PK file)
#>
param(
    [string[]]$Rules,
    [string]$RulesFile,
    [string]$PegaHost,
    [ValidateSet('', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')][string]$Env = '',
    [string]$App,
    [int]$TimeoutSec = 0,
    [switch]$UrlOnly,
    [string]$ZipPath,
    [switch]$Review,
    [string]$Item,
    [switch]$NoItem,
    [switch]$WaitOnly,
    [int]$SinceMinutes = 10,
    [string]$Agent,
    [switch]$External,
    [switch]$SignIn,
    [switch]$OpenDefaultBrowser,
    [int]$PollSec = 0,
    [int]$NoStartSec = -1,
    [switch]$Resolve,
    [switch]$AllVersions,
    [ValidateSet('', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')][string]$DbEnv = ''
)
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig
$AppArg = $App
if ($TimeoutSec -le 0) { $TimeoutSec = [int]$cfg.exportTimeoutSec }
if ($TimeoutSec -le 0) { $TimeoutSec = 180 }
# 1.1.15: check every exportPollSec (2 s; 1-10) and stop early with EXPORT: TIMEOUT when no download has even started after
#   exportNoStartSec (45 s; 0 = wait the full -TimeoutSec). -PollSec / -NoStartSec override the config for one run.
if ($PollSec -le 0) { $PollSec = [int]$cfg.exportPollSec }; if ($PollSec -le 0) { $PollSec = 2 }; $PollSec = [Math]::Min(10, [Math]::Max(1, $PollSec))
if ($NoStartSec -lt 0) { $NoStartSec = $(if ($null -ne $cfg.exportNoStartSec) { [int]$cfg.exportNoStartSec } else { 45 }) }
$downloads = Get-DownloadsDir
# 1.1.14: one machine-readable result line per run, so the agent can branch on it:
#   EXPORT: OK <folder> | EXPORT: NEEDS-SIGNIN env=<env> signin=<url> (exit 4) | EXPORT: NEEDS-URL env=<env> (exit 3) | EXPORT: SIGNIN-OPENED
function Open-InBrowser([string]$u) { if ($env:CEBS_TEST_ROOT) { Write-Host "(test) not opening $u"; return }; Start-Process $u }
function Get-ExportEnvUrl {
    # the env's saved Pega URL in whatever shape the user pasted (Get-PegaUrlParts normalises it); '' = unknown
    if ($Env) { return (Resolve-PegaEnvUrl $Env) }
    if ($PegaHost) { return $PegaHost }
    $eu = Resolve-PegaEnvUrl ''; if ($eu) { return $eu }
    if ([string]$cfg.pegaHost) { return [string]$cfg.pegaHost }
    return ''
}
function Get-ExportRoot { $eu = Get-ExportEnvUrl; if (-not $eu) { return '' }; return (Get-PegaUrlParts $eu).Root }
function Get-ExportApp {
    # -App > the app alias in the saved env URL (/app/<alias>/) > config pegaApp (placeholders count as unset)
    if ($AppArg) { return $AppArg }
    $eu = Get-ExportEnvUrl; if ($eu) { $a = (Get-PegaUrlParts $eu).App; if ($a -and -not (Test-CredPlaceholder $a)) { return $a } }
    $cfgApp = [string]$cfg.pegaApp
    if (Test-CredPlaceholder $cfgApp) { return '' }
    return $cfgApp
}
function Out-NeedsApp {
    Write-Output "EXPORT: NEEDS-APP env=$envLabel"
    Write-Output 'config.json pegaApp is not set (your Pega application alias, the part after /prweb/app/ in your Dev Studio URL). Get an updated config.json from Marshal Packard with pegaApp set. Exports need it. Then re-run.'
    exit 3
}
$script:ExportUrl = ''
$envLabel = $(if ($Env) { $Env } elseif ([string]$cfg.pegaEnv) { [string]$cfg.pegaEnv } else { 'default' })
function Out-Timeout([string]$why, [string]$dirs) {
    # 1.1.15: no zip is NOT proof of a missing sign-in (the user is often signed in; the zip may have gone to another folder,
    #   or the tab shows an error). Only Out-NeedsSignIn (a sign-in page came back) asks for a sign-in.
    Write-Output "EXPORT: TIMEOUT env=$envLabel url=$(if ($script:ExportUrl) { $script:ExportUrl } else { '-' })"
    Write-Output "No RuleExports zip $why in: $dirs. Do NOT treat TIMEOUT as a missing sign-in. Look at the Playwright tab: a saved zip or a GUID / extensionless file -> Export-Rules.ps1 -ZipPath <file> (PK magic bytes are enough); still downloading -> Export-Rules.ps1 -WaitOnly; a Pega sign-in page -> fill config.json pegaLogin in that window (.\tools\Get-ConfigValue.ps1 -Path pegaLogin.username / pegaLogin.password; never echo the values), then browser_navigate the export URL again and run -WaitOnly; 'Resource Requested' / an error page -> report the URL above (or, if the URL used /PRServlet because the app alias was missing, get an updated config.json from Marshal Packard with pegaApp set)."
    exit 5
}
function Out-NeedsSignIn([string]$why) {
    $rt = Get-ExportRoot
    Write-Output "EXPORT: NEEDS-SIGNIN env=$envLabel signin=$(if ($rt) { $rt + '/' } else { '-' })"
    Write-Output "Pega answered the export with its sign-in page ($why). In the Playwright window, sign in with config.json pegaLogin (.\tools\Get-ConfigValue.ps1 -Path pegaLogin.username and -Path pegaLogin.password; never echo the values), then browser_navigate the export URL again and run .\tools\Export-Rules.ps1 -WaitOnly. MFA / SSO device prompts still go to the user. (Zip saved somewhere else? -ZipPath <file>.)"
    exit 4
}
if ($SignIn) {
    $rt = Get-ExportRoot
    if (-not $rt) { Write-Output "EXPORT: NEEDS-URL env=$envLabel"; Write-Output (Get-PegaUrlAsk $Env); exit 3 }
    Assert-NotProd $rt
    $su = $rt + '/'
    if ($OpenDefaultBrowser) {
        Open-InBrowser $su
        Write-Output "EXPORT: SIGNIN-OPENED env=$envLabel url=$su"
        Write-Output 'Opened in the Windows default browser (-OpenDefaultBrowser). Prefer the Playwright window: sign in with config.json pegaLogin (Get-ConfigValue.ps1; never echo the values), then re-run the export.'
        exit 0
    }
    Write-Output "EXPORT: SIGNIN-URL env=$envLabel url=$su"
    Write-Output "Open this URL with browser_navigate in the Playwright window: $su"
    Write-Output 'If a Pega login appears, sign in with config.json pegaLogin (.\tools\Get-ConfigValue.ps1 -Path pegaLogin.username / pegaLogin.password; never echo the values). MFA / SSO device prompts still go to the user. Then browser_navigate the export URL again and run -WaitOnly.'
    Write-Output $su
    exit 0
}
if (-not $NoItem -and -not $Item -and $Agent) { $Item = Get-CurrentItem $Agent }
if (-not $NoItem -and -not $Item -and -not $Rules -and -not $RulesFile) { throw 'Pass -Item <ID> (or -NoItem / -Rules).' }
Assert-NotPaused
if ($NoItem) { $Item = '' }
if ($Item) { [void](Test-ItemId $Item); $exportsDir = Get-ItemSubDir $Item 'exports' } else { $exportsDir = Ensure-Dir (Join-Kit 'work\_shared\exports') }

function Save-Zip([string]$zip) {
    # 1.1.19: Playwright may save RuleExports-*.zip (hyphen) or a GUID with no .zip extension. Normalize to RuleExports_<stamp>.zip
    #   under the exports folder, then extract that copy.
    $base = [System.IO.Path]::GetFileName($zip)
    if ($base -notmatch '(?i)^RuleExports_[^\\/]+\.zip$') {
        $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
        $norm = Join-Path $exportsDir ("RuleExports_$stamp.zip")
        Copy-Item -LiteralPath $zip -Destination $norm -Force
        Write-Host "Normalized download '$base' -> $norm"
        $zip = $norm
    }
    $zn = [System.IO.Path]::GetFileNameWithoutExtension($zip)
    $dest = Join-Path $exportsDir $zn
    Expand-ZipTo $zip $dest | Out-Null
    Write-TextFile (Join-Path $exportsDir '_last_export.txt') $dest
    Write-TextFile (Join-Path (Ensure-Dir (Join-Kit 'work\_shared\exports')) '_last_export.txt') $dest
    Write-Host "Extracted to $dest"
    Write-Output "EXPORT: OK $dest"
    $sum = Join-Path $dest '_summary.txt'
    if (Test-Path -LiteralPath $sum) { Write-Host '--- _summary.txt'; Get-Content -LiteralPath $sum | ForEach-Object { Write-Host $_ } }
    $nf = @(); if (Test-Path -LiteralPath $sum) { $nf = @(Get-Content -LiteralPath $sum | Where-Object { $_ -match 'NOT FOUND' }) }
    if ($nf.Count) {
        Write-Host "WARNING: $($nf.Count) rule(s) NOT FOUND - ExportRuleXMLBatch matches the exact Applies-To class (no inheritance); a wildcard * returns INVALID ENTRY. Find the defining class (Dev Studio search, or a DB lookup on pr4_rule / the rule tables by pyRuleName with the db-query skill) and retry with that class. Example: EBSCreateCase is defined on FedEx-EBS-Work, not on the PackageResearch class."
        Write-Output ("NOT FOUND: $($nf.Count) - NEXT: tools\Export-Rules.ps1 -Resolve" + $(if ($Item) { " -Item $Item" } else { ' -NoItem' }) + $(if ($DbEnv) { " -DbEnv $DbEnv" } elseif ($Env) { " -DbEnv $Env" } else { ' -DbEnv <L1..L6>' }) + ' (read-only DB lookup of the real key, then the export again)')
    }
    $nx = @(Get-ChildItem -LiteralPath $dest -Recurse -File -Filter '*.xml' -ErrorAction SilentlyContinue).Count
    if ($Item) { Add-ItemJournal $Item $(if ($Agent) { $Agent } else { 'tool' }) 'export' "Exported $nx rule XML(s) -> exports/$zn$(if ($nf.Count) { "; $($nf.Count) NOT FOUND" }). [AI-assisted]" }
    if ($Review) { if ($Item) { & (Join-Path $PSScriptRoot 'Review-RuleExport.ps1') -Path $dest -Story $Item } else { & (Join-Path $PSScriptRoot 'Review-RuleExport.ps1') -Path $dest } }
    Write-Output $dest
    # 1.1.16: -DbEnv on a normal export = run the NOT FOUND fallback now (once; the -Resolve run never chains another)
    if ($nf.Count -and $DbEnv -and -not $Resolve) {
        $ra = @('-Resolve', '-DbEnv', $DbEnv)
        if ($Item) { $ra += @('-Item', $Item) } else { $ra += '-NoItem' }
        if ($Env) { $ra += @('-Env', $Env) } elseif ($PegaHost) { $ra += @('-PegaHost', $PegaHost) }
        if ($AppArg) { $ra += @('-App', $AppArg) }; if ($Agent) { $ra += @('-Agent', $Agent) }; if ($Review) { $ra += '-Review' }
        & $PSCommandPath @ra; exit $LASTEXITCODE
    }
}

# Where an export zip can land: user Downloads; <kit>\tmp\downloads (Playwright downloadsPath/outputDir); <kit>\.playwright-mcp
#   and %TEMP%\.playwright-mcp; and %TEMP%\playwright*. Names: RuleExports[-_]*.zip, or any new file whose first bytes
#   are PK\x03\x04 (GUID / no extension). Partial .crdownload/.tmp/.partial/.download are skipped. Save-Zip normalizes
#   to RuleExports_<stamp>.zip.
function Get-ExportDirs {
    $d = New-Object System.Collections.Generic.List[string]
    $temp = [System.IO.Path]::GetTempPath().TrimEnd('\', '/')
    $kitDl = Join-Kit 'tmp\downloads'
    try { [void](Ensure-Dir $kitDl) } catch { }
    foreach ($x in @($downloads, $kitDl, (Join-Kit '.playwright-mcp'), (Join-Path $temp '.playwright-mcp'))) {
        if ($x -and -not $d.Contains($x) -and (Test-Path -LiteralPath $x)) { $d.Add($x) }
    }
    if (Test-Path -LiteralPath $temp) {
        foreach ($x in @(Get-ChildItem -LiteralPath $temp -Directory -Filter 'playwright*' -ErrorAction SilentlyContinue)) {
            if (-not $d.Contains($x.FullName)) { $d.Add($x.FullName) }
        }
    }
    return ,$d
}
function Test-ZipMagic([string]$p) {
    try {
        $fs = [System.IO.File]::Open($p, 'Open', 'Read', 'ReadWrite')
        try {
            if ($fs.Length -lt 4) { return $false }
            $b = New-Object byte[] 4
            $n = $fs.Read($b, 0, 4)
            return ($n -eq 4 -and $b[0] -eq 0x50 -and $b[1] -eq 0x4B -and $b[2] -eq 0x03 -and $b[3] -eq 0x04)
        } finally { $fs.Dispose() }
    } catch { return $false }
}
function Test-IsPlaywrightDir([string]$dd) {
    return [bool]($dd -match '(?i)[\\/]\.playwright-mcp$' -or $dd -match '(?i)[\\/]playwright[^\\/]*$')
}
function Get-ExportScanFiles([string]$dd) {
    # Shallow: Downloads / .playwright-mcp root only; playwright* under TEMP also one..two levels of children.
    $seen = New-Object "System.Collections.Generic.HashSet[string]" ([StringComparer]::OrdinalIgnoreCase)
    $out = New-Object System.Collections.Generic.List[object]
    $files = @(Get-ChildItem -LiteralPath $dd -File -ErrorAction SilentlyContinue)
    if (Test-IsPlaywrightDir $dd) {
        $files = @($files) + @(Get-ChildItem -LiteralPath $dd -Recurse -File -Depth 2 -ErrorAction SilentlyContinue)
    }
    foreach ($f in $files) {
        if (-not $f -or -not $f.FullName) { continue }
        if (-not $seen.Add($f.FullName)) { continue }
        [void]$out.Add($f)
    }
    return @($out.ToArray())
}
function Get-ExportCandidateFiles([datetime]$since, $before) {
    $cands = New-Object System.Collections.Generic.List[object]
    foreach ($dd in (Get-ExportDirs)) {
        $isPw = Test-IsPlaywrightDir $dd
        foreach ($f in @(Get-ExportScanFiles $dd)) {
            if (-not $f -or -not ($f -is [System.IO.FileInfo])) { continue }
            if ($f.LastWriteTime -lt $since) { continue }
            if ($before -and $before.ContainsKey($f.FullName) -and $before[$f.FullName] -eq $f.LastWriteTimeUtc.Ticks) { continue }
            if ($f.Name -match '(?i)\.(crdownload|partial|tmp|download)$') { continue }
            $named = ($f.Name -match '(?i)RuleExports[-_].*\.zip$')
            $pk = $false
            if (-not $named -and $f.Length -ge 22) { $pk = Test-ZipMagic $f.FullName }
            if ($named -or $pk) { [void]$cands.Add($f) }
        }
    }
    return @($cands | Sort-Object LastWriteTime -Descending)
}
function Get-ExportBeforeSnapshot {
    $before = @{}
    $longAgo = [datetime]::Now.AddYears(-20)
    foreach ($f in @(Get-ExportCandidateFiles $longAgo $null)) { $before[$f.FullName] = $f.LastWriteTimeUtc.Ticks }
    # also remember named zips even if somehow filtered out
    foreach ($dd in (Get-ExportDirs)) {
        foreach ($f in @(Get-ExportScanFiles $dd)) {
            if ($f.Name -match '(?i)RuleExports[-_].*\.zip$' -and -not $before.ContainsKey($f.FullName)) {
                $before[$f.FullName] = $f.LastWriteTimeUtc.Ticks
            }
        }
    }
    return $before
}
function Test-ZipComplete([string]$p) {
    try { Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue; $z = [System.IO.Compression.ZipFile]::OpenRead($p); $null = $z.Entries.Count; $z.Dispose(); return $true } catch { return $false }
}
function Get-ExportHtmlKind([string]$p) {
    # 'signin' | 'error' | '' (not HTML). Reads the first 8 KB only.
    try {
        $fs = [System.IO.File]::Open($p, 'Open', 'Read', 'ReadWrite'); try { $b = New-Object byte[] ([Math]::Min(8192, $fs.Length)); $n = $fs.Read($b, 0, $b.Length) } finally { $fs.Dispose() }
        if ($n -ge 2 -and $b[0] -eq 0x50 -and $b[1] -eq 0x4B) { return '' }
        $t = [System.Text.Encoding]::UTF8.GetString($b, 0, $n)
        if ($t -notmatch '(?i)<(!doctype\s+html|html|head|body|form)\b') { return '' }
        if ($t -match '(?i)(type\s*=\s*["'']?password|pzAuth|PRAuth|SAMLRequest|Code-Security\.|txtPassword|sign\s*in|log\s*in)') { return 'signin' }
        return 'error'
    } catch { return '' }
}
function Wait-ExportZip([datetime]$since, $before) {
    # Returns the first NEW export zip (newer than $since, not in $before) whose size is stable and that opens as a zip.
    # Matches RuleExports[-_]*.zip or any new PK\x03\x04 file (GUID / no extension) in every watched folder.
    $t0 = Get-Date; $last = @{}; $nextProg = 10
    $sa = $(if ($NoStartSec -gt 0) { [Math]::Min($NoStartSec, $TimeoutSec) } else { 0 })
    Write-Host ("Watching for RuleExports[-_]*.zip / PK\x03\x04 blobs (incl. GUID names) newer than {0} in {1} - every {2} s, up to {3} s{4} ..." -f $since.ToString('HH:mm:ss'), ((Get-ExportDirs) -join ' ; '), $PollSec, $TimeoutSec, $(if ($sa) { " (stops after $sa s if no download starts)" } else { '' }))
    while ($true) {
        $el = ((Get-Date) - $t0).TotalSeconds
        $dirs = Get-ExportDirs
        $zips = @(Get-ExportCandidateFiles $since $before)
        $parts = @(foreach ($dd in $dirs) { Get-ChildItem -LiteralPath $dd -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $since -and $_.Name -match '\.(crdownload|partial|tmp|download)$' } })
        foreach ($h in @(foreach ($dd in $dirs) { Get-ChildItem -LiteralPath $dd -File -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $since -and ($_.Name -match '\.html?$' -or ($_.Name -match '(?i)RuleExports[-_].*\.zip$' -and $_.Length -gt 0)) } })) {
            $pg = Get-ExportHtmlKind $h.FullName
            if ($pg -eq 'signin') { Out-NeedsSignIn "$($h.Name) is a Pega sign-in page" }
            if ($pg -eq 'error' -and ((Get-Date) - $h.LastWriteTime).TotalSeconds -ge $PollSec) { Out-Timeout "- Pega sent an error page instead ($($h.Name))" ((Get-ExportDirs) -join ' ; ') }
        }
        foreach ($z in $zips) {
            $k = $z.FullName; $sz = $z.Length
            if ($sz -gt 0 -and $last.ContainsKey($k) -and $last[$k] -eq $sz -and -not (Test-Path -LiteralPath ($k + '.crdownload')) -and (Test-ZipComplete $k)) { return $k }
            $last[$k] = $sz
        }
        if (-not $zips.Count -and -not $parts.Count -and $sa -and $el -ge $sa) { Out-Timeout "after $([int]$el) s (no download started)" ($dirs -join ' ; ') }
        if ($el -ge $TimeoutSec) { Out-Timeout "within $TimeoutSec s" ($dirs -join ' ; ') }
        if ($el -ge $nextProg) {
            Write-Host ("  ... {0} s: {1}" -f [int]$el, $(if ($zips.Count) { "$($zips[0].Name) arriving ($([int]($zips[0].Length / 1KB)) KB)" } elseif ($parts.Count) { "download in progress ($($parts[0].Name))" } else { 'no download yet' }))
            $nextProg += 10
        }
        Start-Sleep -Seconds $PollSec
    }
}

if ($ZipPath) {
    if (-not (Test-Path -LiteralPath $ZipPath)) { Write-Output "EXPORT: NOT-A-ZIP $ZipPath (file not found)."; exit 3 }
    $zp = (Resolve-Path -LiteralPath $ZipPath).ProviderPath
    if (-not (Test-ZipMagic $zp)) { Write-Output "EXPORT: NOT-A-ZIP $zp (first bytes are not PK\x03\x04; extension-less GUID downloads are OK if they are zips)."; exit 3 }
    Save-Zip $zp
    exit 0
}

# -WaitOnly waits for a zip from a URL already opened in Playwright. With -Rules / -RulesFile and no
#   -OpenDefaultBrowser, print the URL and exit so the agent can browser_navigate first, then run -WaitOnly alone.
if ($WaitOnly -and ($Rules -or $RulesFile) -and -not $OpenDefaultBrowser) {
    Write-Host 'NOTE: -WaitOnly was given with -Rules/-RulesFile: the URL will be printed. Open it with browser_navigate in Playwright, then run -WaitOnly alone.'
    $WaitOnly = $false
}
if ($WaitOnly -and ($Rules -or $RulesFile) -and $OpenDefaultBrowser) {
    Write-Host 'NOTE: -WaitOnly with -Rules and -OpenDefaultBrowser: building the export URL, opening it in the default browser, and waiting (one step).'
    $WaitOnly = $false
}
if ($WaitOnly) {
    $found = Wait-ExportZip ((Get-Date).AddMinutes(-$SinceMinutes)) $null
    Write-Host "Downloaded: $found"; Save-Zip $found; exit 0
}

function Get-DbEnvForExport {
    # the L env of this export's Pega server: -Env, else the env whose saved Pega URL has the same host:port, else the
    #   default env when no explicit -PegaHost was given. '' = unknown (ask; nothing is guessed).
    if ($Env) { return $Env }
    $rt = Get-ExportRoot; if (-not $rt) { return '' }
    $au = ''; try { $au = ([uri]$rt).Authority } catch { }
    foreach ($e in @('L1', 'L2', 'L3', 'L4', 'L5', 'L6')) { $u = Resolve-PegaEnvUrl $e -NoPopup; if ($u) { try { if (([uri](Get-PegaUrlParts $u).Root).Authority -ieq $au) { return $e } } catch { } } }
    if (-not $PegaHost -and [string]$cfg.pegaEnv -match '^L[1-6]$') { return [string]$cfg.pegaEnv }
    return ''
}
if ($Resolve) {
    # 1.1.16 NOT FOUND fallback (see .DESCRIPTION): DB lookup of the real key, then the normal export with the found keys
    $want = New-Object System.Collections.Generic.List[string]
    if ($Rules -or $RulesFile) {
        $src = @(); if ($RulesFile) { $src += @(Get-Content -LiteralPath $RulesFile) }; if ($Rules) { foreach ($r in $Rules) { $src += @($r -split "[`r`n;,]+") } }
        foreach ($l in $src) { $t = ($l.Trim() -replace '\s*\|\s*', '|'); if ($t -and -not $t.StartsWith('#') -and -not $want.Contains($t)) { $want.Add($t) } }
    } else {
        $lf = Join-Path $exportsDir '_last_export.txt'; $ld = $(if (Test-Path -LiteralPath $lf) { ([System.IO.File]::ReadAllText($lf)).Trim() } else { '' })
        $sf = $(if ($ld) { Join-Path $ld '_summary.txt' } else { '' })
        if ($sf -and (Test-Path -LiteralPath $sf)) { foreach ($l in (Get-Content -LiteralPath $sf)) { $m = [regex]::Match($l, '^\s*(\S+?)\s*:\s*NOT FOUND'); if ($m.Success -and -not $want.Contains($m.Groups[1].Value)) { $want.Add($m.Groups[1].Value) } } }
    }
    if (-not $want.Count) { Write-Output 'EXPORT: RESOLVE-NOTHING (no NOT FOUND line in the last export; pass -Rules to look up given keys)'; exit 0 }
    if (-not $DbEnv) { $DbEnv = Get-DbEnvForExport }
    if (-not $DbEnv) { Write-Output "EXPORT: NEEDS-DBENV env=$envLabel"; Write-Output "ASK: Which database env (L1..L6) belongs to the Pega server of this export ($(Get-ExportRoot))? Re-run with -DbEnv <L?>. (KB doc 01 names the server of each L env - Search-KB 'L1 development'; then save it once: Memory.ps1 Pega-Url.)"; exit 3 }
    $view = [string]$cfg.ruleLookupView; if (-not $view) { $view = 'pr4_rule_vw' }
    if ($view -notmatch '^[A-Za-z0-9_$#]+(\.[A-Za-z0-9_$#]+)?$') { Write-Output "EXPORT: NOT-RESOLVED (config ruleLookupView '$view' is not a table / view name)"; exit 6 }
    $dq = Join-Path $PSScriptRoot 'Db-Query.ps1'; $newKeys = New-Object System.Collections.Generic.List[string]; $miss = @()
    # 1.1.46: ONE batched read-only query per chunk of up to 200 names (never one query per name), latest version only
    #   unless -AllVersions; the rows are mapped back to each wanted name here.
    $specs = New-Object System.Collections.Generic.List[object]
    foreach ($w in $want) {
        $p = $w.Split('|'); $wc = $p[0]; $wn = $(if ($p.Count -ge 2) { $p[1].TrimStart('.') } else { '' }); $wt = $(if ($p.Count -ge 3) { $p[2] } else { '' })
        if ($wn -notmatch '^[A-Za-z0-9_.@:-]+$' -or $wc -notmatch '^[A-Za-z0-9_.@:*-]+$' -or $wt -notmatch '^[A-Za-z0-9-]*$') { $miss += "$w (not a Class|Name|RuleClass key)"; continue }
        $pat = '%' + ($wn.ToUpperInvariant() -replace '_', '~_') + '%'
        $tp = ($wt.ToUpperInvariant() -replace 'S$', '')
        $tf = $(if ($wt) { " and upper(pxobjclass) like '" + $tp + "%'" } else { " and pxobjclass like 'Rule-%'" })
        $specs.Add([pscustomobject]@{ w = $w; wc = $wc; wn = $wn; tp = $tp; term = "((upper(pxinsname) like '$pat' escape '~' or upper(pyrulename) like '$pat' escape '~')$tf)" })
    }
    $chunks = @(Split-IntoChunks -Items @($specs.ToArray()) -Size $script:RuleLookupChunk)
    $verNote = $(if ($AllVersions) { 'all versions' } else { 'latest version only' })
    Write-Host "NOT FOUND fallback: read-only lookup of $($specs.Count) key(s) in $view on $DbEnv - $($chunks.Count) batched query(ies), $verNote ..."
    $found = New-Object System.Collections.Generic.List[object]
    foreach ($ch in $chunks) {
        $ch = @($ch); if (-not $ch.Count) { continue }
        $sql = Get-RuleLookupSql -View $view -Where ('(' + (@($ch | ForEach-Object { $_.term }) -join ' or ') + ')') -AllVersions:$AllVersions
        $lim = [Math]::Max(50, $ch.Count * 50)
        $qa = @{ Env = $DbEnv; Sql = $sql; MaxRows = $lim; Tsv = $true }; if ($Item) { $qa.Item = $Item }; if ($Agent) { $qa.Agent = $Agent }   # hashtable splat: binds by name on PS 5.1 and 7
        $o = @(& $dq @qa 2>&1 | ForEach-Object { [string]$_ }); $qc = $LASTEXITCODE
        if ($qc -ne 0) {
            $o | Select-Object -First 6 | ForEach-Object { Write-Output "  $_" }
            if (($o -join ' ') -match 'ORA-00942') { Write-Output "  Hint: $view is not visible to this account - ask the user (the DBA) for the schema and set config ruleLookupView to <schema>.pr4_rule_vw." }
            Write-Output "EXPORT: NOT-RESOLVED (Db-Query failed on $DbEnv, exit $qc)"; exit 6
        }
        if (($o -join ' ') -match 'capped at -MaxRows') { Write-Host "  NOTE: the batched lookup hit its $lim-row limit; a name with many matches may need a more specific key." }
        foreach ($r in @(ConvertFrom-RuleLookupTsv $o)) { $found.Add($r) }
    }
    foreach ($s in $specs) {
        $w = $s.w; $wc = $s.wc; $wn = $s.wn; $un = $wn.ToUpperInvariant()
        $hit = @()
        foreach ($r in $found) {
            if (-not ($r.ins.ToUpperInvariant().Contains($un) -or $r.rn.ToUpperInvariant().Contains($un))) { continue }
            if ($s.tp -and -not $r.oc.ToUpperInvariant().StartsWith($s.tp)) { continue }
            $oc = $r.oc; $cl = $r.cls; $rn = $r.rn; $in = $r.ins
            $bi = $in.IndexOf('!'); $nm = $(if ($bi -ge 0) { $in.Substring($bi + 1) } else { $in }); if (-not $cl -and $bi -gt 0) { $cl = $in.Substring(0, $bi) }
            if ($rn -and $rn -ieq $nm) { $nm = $rn }
            if (-not $cl -or $nm -notmatch '^[A-Za-z0-9_.@:-]+$') { Write-Host "  skipped $in ($oc): the export key cannot carry that name"; continue }
            $hit += [pscustomobject]@{ key = "$cl|$nm|$oc"; cls = $cl; ins = $in; rs = "$($r.rs) $($r.ver)".Trim() }
        }
        if ($wc -ne '*' -and $wc -ne '-' -and @($hit | Where-Object { $_.cls -ieq $wc }).Count) { $hit = @($hit | Where-Object { $_.cls -ieq $wc }) }
        $keys = @($hit | Select-Object -ExpandProperty key -Unique | Select-Object -First 10)
        if (-not $keys.Count) { $miss += "$w (no rule named like $wn in $view on $DbEnv)"; continue }
        foreach ($k in $keys) { $h1 = @($hit | Where-Object { $_.key -eq $k })[0]; Write-Output "RESOLVED: $w -> $k (pxInsName $($h1.ins); $($h1.rs))"; if (-not $newKeys.Contains($k)) { $newKeys.Add($k) } }
    }
    foreach ($m in $miss) { Write-Output "STILL NOT FOUND: $m" }
    if (-not $newKeys.Count) { Write-Output 'EXPORT: NOT-RESOLVED (the DB has no rule by those names; check the name in Dev Studio)'; exit 6 }
    Write-Host "Exporting again with the $($newKeys.Count) key(s) from the DB ..."
    $Rules = @($newKeys); $RulesFile = ''
}

$list = New-Object System.Collections.Generic.List[string]
if (-not $Rules -and -not $RulesFile -and $Item) {
    $rlf = Join-Path (Join-Path (Get-ItemDir $Item) 'dev') 'rule-list.txt'
    if (Test-Path -LiteralPath $rlf) { $RulesFile = $rlf; Write-Host "Using rule list of ${Item}: $rlf" }
}
if ($RulesFile) { foreach ($l in (Get-Content -LiteralPath $RulesFile)) { $list.Add($l) } }
if ($Rules) { foreach ($r in $Rules) { foreach ($l in ($r -split "[`r`n;,]+")) { $list.Add($l) } } }
$clean = New-Object System.Collections.Generic.List[string]
$rx = New-Object System.Text.RegularExpressions.Regex('^[^|\s]+\|[^|\s]+\|Rule-[A-Za-z\-]+(\|[^|\s]+(\|\d\d-\d\d-\d\d)?)?$')
foreach ($l in $list) {
    $t = $l.Trim(); if (-not $t -or $t.StartsWith('#')) { continue }
    $t = $t -replace '\s*\|\s*', '|'
    # 1.1.16: the name passes through as given (a Declare Expression's pxInsName part may or may not carry the period - the
    #   1.1.15 forced '.' gave NOT FOUND on L1; -Resolve finds the real key). Only the singular rule class is corrected, and a
    #   Property key loses a leading period (pyPropertyName never has one).
    $tp = $t.Split('|')
    if ($tp.Count -ge 3 -and $tp[2] -ieq 'Rule-Declare-Expression') { $tp[2] = 'Rule-Declare-Expressions'; $t2 = $tp -join '|'; Write-Host "NOTE: $t -> $t2 (the rule class is Rule-Declare-Expressions, plural)"; $t = $t2 }
    elseif ($tp.Count -ge 3 -and $tp[2] -ieq 'Rule-Obj-Property' -and $tp[1].StartsWith('.')) { $tp[1] = $tp[1].TrimStart('.'); $t2 = $tp -join '|'; Write-Host "NOTE: $t -> $t2 (a Property key has no leading period)"; $t = $t2 }
    if (-not $rx.IsMatch($t)) { throw "Bad rule line '$t'. Format: Class|RuleName|RuleClass[|RuleSet[|Version]], no spaces, * for any class. Example: *|SetCreateStageData|Rule-Obj-Model" }
    if (-not $clean.Contains($t)) { $clean.Add($t) }
}
if ($clean.Count -eq 0) { throw 'No rules given. Use -Rules, -RulesFile, or write work\<ID>\dev\rule-list.txt.' }
# 1.1.9: skip rules the rules inventory marks 'new' (not in Pega yet) unless the journal shows they were created / saved.
if ($Item -and (Find-ItemDir $Item)) {
    $invf = Join-Path (Join-Path (Get-ItemDir $Item) 'architecture') 'rules-inventory.md'
    if (Test-Path -LiteralPath $invf) {
        $newRules = @()
        foreach ($l in ((Read-TextFile $invf) -split "`r?`n")) {
            if ($l -notmatch '^\s*\|') { continue }
            $c = @($l.Trim().Trim('|').Split('|') | ForEach-Object { $_.Trim() })
            if ($c.Count -ge 4 -and $c[3] -match '^(?i)new$') { $newRules += ,@($c[0], $c[1], $c[2]) }
        }
        $jtx = Read-TextFile (Join-Path (Get-ItemDir $Item) 'journal.md')
        $kept = New-Object System.Collections.Generic.List[string]
        foreach ($c in $clean) {
            $pp = $c.Split('|'); $isNew = $false
            foreach ($nr in $newRules) { if ($nr[0] -ieq $pp[1] -and $nr[2] -ieq $pp[2] -and ($pp[0] -eq '*' -or $nr[1] -eq '*' -or $nr[1] -ieq $pp[0])) { $isNew = $true } }
            $made = $isNew -and ($jtx -match ('(?ms)\| change:(create|save|saveas|checkin) \|[^\n]*\n\s*Rule: [^\n]*' + [regex]::Escape($pp[1]) + '\b'))
            if ($isNew -and -not $made) { Write-Host "WARNING: skipped $c - marked 'new' in architecture\rules-inventory.md (not in Pega yet; nothing to export)." ; continue }
            $kept.Add($c)
        }
        $clean = $kept
        if ($clean.Count -eq 0) { Write-Output 'Nothing to export: every rule is marked new in rules-inventory.md.'; exit 3 }
    }
}
# The item's confirmed ruleset version (Pipeline.ps1 Set -RulesetVersion) fills rule lines that have no RuleSet / Version.
if ($Item -and -not $Resolve -and (Find-ItemDir $Item) -and (Test-PhaseItem $Item)) {
    $rsv = (Read-ItemDecisions $Item).rulesetVersion.value
    $rsp = Get-RulesetParts $rsv
    if ($rsv -and $rsp) {
        $rsName = $rsp.name; $rsVer = $(if ($rsp.patch) { $rsp.version } else { '' })
        $filled = New-Object System.Collections.Generic.List[string]
        foreach ($c in $clean) {
            $pp = $c.Split('|')
            if ($pp.Count -eq 3 -and $rsName) { $c = "$c|$rsName$(if ($rsVer) { '|' + $rsVer })" }
            elseif ($pp.Count -eq 4 -and $rsVer -and ($pp[3] -eq $rsName -or -not $rsName)) { $c = "$c|$rsVer" }
            if (-not $filled.Contains($c)) { $filled.Add($c) }
        }
        $clean = $filled
        if ($rsVer) { Write-Host "Ruleset version from the item's decision: $rsv (fills rule lines without RuleSet/Version)" }
        else { Write-Host "Story version $rsv is a major version ($(Get-RulesetVersionHint $rsv)): rule lines get the ruleset name only." }
    } else { Write-Host "NOTE: $Item has no confirmed ruleset version yet (Pipeline.ps1 Set -Id $Item -RulesetVersion ..)." }
}

$ruleList = $clean -join "`n"
$envUrl = Get-ExportEnvUrl
$root = $(if ($envUrl) { (Get-PegaUrlParts $envUrl).Root } else { '' })
if (-not $root) { Write-Output "EXPORT: NEEDS-URL env=$envLabel"; Write-Output (Get-PegaUrlAsk $Env); exit 3 }
$App = Get-ExportApp
if (-not $App -and [string]$cfg.exportUrlForm -ne 'servlet') { Out-NeedsApp }
Assert-NotProd $root
$url = Get-PegaExportUrl $envUrl $App $ruleList ([string]$cfg.exportUrlForm)
$script:ExportUrl = $url
Write-Host "Rules ($($clean.Count)):"; foreach ($c in $clean) { Write-Host "  $c" }
Write-Host "Export URL: $url"
$openHint = 'Open this URL with browser_navigate in the Playwright window (the only signed-in browser). If a Pega login appears, sign in with config.json pegaLogin (.\tools\Get-ConfigValue.ps1 -Path pegaLogin.username / pegaLogin.password; never echo the values), then browser_navigate this export URL again. Then: tools\Export-Rules.ps1' + $(if ($Item) { " -Item $Item" } else { ' -NoItem' }) + ' -WaitOnly (or -ZipPath <saved file, including a GUID / extension-less PK download>).'
if ($UrlOnly -or -not $OpenDefaultBrowser) {
    Write-Host $openHint
    Write-Output $url
    Write-Output ("EXPORT: URL $url")
    exit 0
}

$before = Get-ExportBeforeSnapshot
$t0 = Get-Date
if ($Agent -and $External) { & (Join-Path $PSScriptRoot 'Open-PegaSession.ps1') -Agent $Agent -Url $url -External | Out-Null; Write-Host "Opened in the external Edge profile of $Agent." }
else { Open-InBrowser $url }
Write-Output "Export URL (opened in the default browser): $url"
$found = Wait-ExportZip $t0.AddSeconds(-2) $before
Write-Host "Downloaded: $found"
Save-Zip $found
