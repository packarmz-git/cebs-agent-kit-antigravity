<#
.SYNOPSIS
  File a kit bug report or feature request on the team repo (sanitized). Falls back to feedback\outbox\.
.DESCRIPTION
  Builds the issue from the template fields, strips secrets and customer-like data, then posts with
  `gh issue create` (if gh is installed and signed in) or queues it in feedback\outbox\ for -Flush later.
  Nothing is posted without -Confirm: without it the sanitized draft is printed for the user to read. Agents add -Confirm
  only after the user typed an explicit yes to that exact draft.
  -DraftOnly prints the sanitized issue as JSON (for the GitHub MCP issue tool). Never put tokens in an issue.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\New-KitIssue.ps1 -Type bug -Agent qa -Title "Pipeline Check ignores X" -Summary "..." -Steps "..." -Expected "..." -ErrorText "..."
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\New-KitIssue.ps1 -Type feature -Agent architect -Title "..." -Need "..." -Benefit "..."
  ... same command + -Confirm  (after the user said yes)
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\New-KitIssue.ps1 -Flush -Confirm
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\New-KitIssue.ps1 -SanitizeOnly -Text "..."
#>
param(
    [ValidateSet('bug', 'feature')][string]$Type = 'bug',
    [string]$Title, [string]$Summary, [string]$Steps, [string]$Expected, [string]$Need, [string]$Benefit,
    [string]$Agent, [string]$Item, [string]$ErrorText, [string]$Text,
    [switch]$DraftOnly, [switch]$ForceOutbox, [switch]$Flush, [switch]$SanitizeOnly, [switch]$Confirm
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
$cfg = Get-KitConfig
$outbox = Join-Kit 'feedback\outbox'
function Get-Fb([string]$n) {
    if (-not $cfg.Contains('feedback') -or -not $cfg.feedback) { return '' }
    $p = $cfg.feedback.PSObject.Properties[$n]; if ($p -and $p.Value) { return [string]$p.Value }; return ''
}

function Protect-IssueText([string]$s) {
    if (-not $s) { return '' }
    foreach ($val in (Get-SecretValues)) { if ($val -and $val.Length -ge 6) { $s = $s.Replace($val, '<REDACTED-TOKEN>') } }
    $s = Hide-Secrets $s
    $s = [regex]::Replace($s, '(?s)-----BEGIN [A-Z ]*PRIVATE KEY-----.*?-----END [A-Z ]*PRIVATE KEY-----', '<REDACTED-KEY>')
    $s = [regex]::Replace($s, '(?im)\b(Authorization|Proxy-Authorization|Cookie|Set-Cookie)\s*:\s*[^\r\n]+', '$1: <REDACTED>')
    $s = [regex]::Replace($s, '(?i)\b(Bearer|Basic|Api-Token)\s+[A-Za-z0-9\-._~+/=]{6,}', '$1 <REDACTED>')
    $s = [regex]::Replace($s, '(?i)\b(password|passwd|pwd|passphrase|secret|token|api[_-]?key|access[_-]?key|client[_-]?secret|session[_-]?id|jsessionid|pega-rules|cookie)\b(\s*[:=]\s*)("[^"]*"|''[^'']*''|[^\s&;,]+)', '$1$2<REDACTED>')
    $s = [regex]::Replace($s, '\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]*)', '<REDACTED-TOKEN>')
    $s = [regex]::Replace($s, '(?<![\w/\\.-])[A-Za-z0-9+/_=-]{32,}(?![\w/\\.-])', { param($m) if ($m.Value -match '\d' -and $m.Value -match '[A-Za-z]') { '<REDACTED-TOKEN>' } else { $m.Value } })
    $s = [regex]::Replace($s, '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}', '<EMAIL>')
    $s = [regex]::Replace($s, '\b\d{3}-\d{2}-\d{4}\b', '<SSN>')
    $s = [regex]::Replace($s, '(?<![\w-])(\+?1[\s.-]?)?\(?\d{3}\)?[\s.-]\d{3}[\s.-]\d{4}(?![\w-])', '<PHONE>')
    $s = [regex]::Replace($s, '(?i)\b(account|acct)(\s*(no\.?|number|#))?\s*[:=#]?\s*\d{5,}', '$1 <ACCOUNT#>')
    $s = [regex]::Replace($s, '(?<![\w-])\d{10,}(?![\w-])', '<TRACKING#>')
    $s = [regex]::Replace($s, '\b\d{1,6}\s+(?:[A-Z][A-Za-z]+\s+){1,4}(?:Street|St|Avenue|Ave|Road|Rd|Boulevard|Blvd|Lane|Ln|Drive|Dr|Court|Ct|Way|Parkway|Pkwy|Place|Pl|Highway|Hwy)\b\.?', '<ADDRESS>')
    $s = [regex]::Replace($s, '(?i)\b(customer|contact|shipper|recipient|consignee|caller|account holder|(?:first|last|full|customer|contact) ?name)(\s*[:=]\s*)[^\r\n,;|]+', '$1$2<NAME>')
    $s = [regex]::Replace($s, '\b(Mr|Mrs|Ms|Miss|Dr)\.?\s+[A-Z][a-z]+(\s+[A-Z][a-z]+)?', '<NAME>')
    $s = [regex]::Replace($s, '(?i)([A-Z]:\\Users\\)[^\\\s"'']+', '$1<user>')
    return $s
}

function Get-RepoInfo {
    $r = ''
    $r = Get-Fb 'repo'
    if (-not $r) {
        $git = Get-Command git -ErrorAction SilentlyContinue
        if ($git -and (Test-Path -LiteralPath (Join-Kit '.git'))) {
            $ErrorActionPreference = 'Continue'
            $u = (& $git.Source -C $script:KitRoot remote get-url origin 2>$null) -join ''
            if ($u -match '^(?:https?://|git@)([^/:]+)[/:]([^/]+)/([^/]+?)(?:\.git)?/?$') { $r = "$($Matches[1])/$($Matches[2])/$($Matches[3])" }
        }
    }
    # 1.1.3: repo renamed cebs_agent_nexus -> cebs_agent_kit; an older config.json or origin URL still works.
    if ($r) { $r = $r -replace '(?i)/cebs_agent_nexus$', '/cebs_agent_kit' }
    if ($r -and $r.Split('/').Count -eq 2) { $r = 'github.com/' + $r }
    return $r
}

function Get-Assignee {
    $a = Get-Fb 'assignee'; if ($a) { return $a.TrimStart('@') }
    $co = Join-Kit 'CODEOWNERS'
    if (Test-Path -LiteralPath $co) {
        foreach ($l in [System.IO.File]::ReadAllLines($co)) { if ($l -match '^\*\s+@([A-Za-z0-9_-]+)\s*$') { return $Matches[1] } }
    }
    return ''
}

function Find-Gh {
    $g = Get-Command gh -ErrorAction SilentlyContinue
    if ($g) { return $g.Source }
    foreach ($p in @((Join-Path $env:LOCALAPPDATA 'Programs\GitHub CLI\gh.exe'), (Join-Path $env:ProgramFiles 'GitHub CLI\gh.exe'))) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return $null
}

function Send-Gh($issue) {
    # Returns the issue URL, or $null (reason in $script:ghWhy).
    $gh = Find-Gh
    if (-not $gh) { $script:ghWhy = 'gh not installed'; return $null }
    if (-not $issue.repo) { $script:ghWhy = 'repo unknown (set feedback.repo in config.json or add git remote origin)'; return $null }
    $ErrorActionPreference = 'Continue'
    $hostName = $issue.repo.Split('/')[0]
    [void](& $gh auth status --hostname $hostName 2>&1)
    if ($LASTEXITCODE -ne 0) { $script:ghWhy = "gh not signed in to $hostName (run: gh auth login --hostname $hostName)"; return $null }
    $bf = [System.IO.Path]::GetTempFileName()
    try {
        [System.IO.File]::WriteAllText($bf, $issue.body, (New-Object System.Text.UTF8Encoding $false))
        $a = @('issue', 'create', '--repo', $issue.repo, '--title', $issue.title, '--body-file', $bf)
        foreach ($l in $issue.labels) { $a += @('--label', $l) }
        $o = $null
        if ($issue.assignee) { $o = (& $gh @a --assignee $issue.assignee 2>&1) -join "`n" }
        if (-not $issue.assignee -or $LASTEXITCODE -ne 0) { $o = (& $gh @a 2>&1) -join "`n" }
        if ($LASTEXITCODE -ne 0 -and $o -match '(?i)label') { $o = (& $gh issue create --repo $issue.repo --title $issue.title --body-file $bf 2>&1) -join "`n" }
        if ($LASTEXITCODE -eq 0 -and $o -match '(https?://\S+/issues/\d+)') { return $Matches[1] }
        $script:ghWhy = 'gh issue create failed: ' + (Protect-IssueText $o)
        return $null
    } finally { Remove-Item -LiteralPath $bf -Force -ErrorAction SilentlyContinue }
}

function Save-Outbox($issue) {
    $slug = (($issue.title.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-'))
    if ($slug.Length -gt 40) { $slug = $slug.Substring(0, 40).Trim('-') }
    $f = Join-Path (Ensure-Dir $outbox) ((Get-Date).ToString('yyyyMMdd-HHmmss') + '-' + $slug + '.md')
    $hdr = "<!-- kit-issue`ntitle: $($issue.title)`nlabels: $($issue.labels -join ',')`nassignee: $($issue.assignee)`n-->`n"
    Write-TextFile $f ($hdr + $issue.body)
    return $f
}

function Read-Outbox([string]$f) {
    $t = [System.IO.File]::ReadAllText($f)
    if ($t -notmatch '(?s)^<!-- kit-issue\r?\n(.*?)\r?\n-->\r?\n(.*)$') { return $null }
    $h = $Matches[1]; $body = $Matches[2]; $i = @{ title = ''; labels = @(); assignee = ''; body = (Protect-IssueText $body); repo = (Get-RepoInfo) }
    foreach ($l in ($h -split '\r?\n')) {
        if ($l -match '^title: (.*)$') { $i.title = Protect-IssueText $Matches[1] }
        elseif ($l -match '^labels: (.*)$') { $i.labels = @($Matches[1].Split(',') | Where-Object { $_ }) }
        elseif ($l -match '^assignee: (.*)$') { $i.assignee = $Matches[1].Trim() }
    }
    return $i
}

if ($SanitizeOnly) { Write-Output (Protect-IssueText $Text); exit 0 }

if ($Flush) {
    if (-not $Confirm) { Write-Output '[Kit-Issue] NOT POSTED: -Flush posts every queued issue; show the list (feedback\outbox\) to the user and add -Confirm after an explicit yes.'; exit 0 }
    $files = @(Get-ChildItem -LiteralPath $outbox -Filter '*.md' -File -ErrorAction SilentlyContinue | Sort-Object Name)
    if (-not $files.Count) { Write-Output '[Kit-Issue] Outbox empty.'; exit 0 }
    $sent = Join-Kit 'feedback\sent'; $ok = 0
    foreach ($f in $files) {
        $i = Read-Outbox $f.FullName
        if (-not $i) { Write-Output "[Kit-Issue] Skipped (bad header): $($f.Name)"; continue }
        $url = Send-Gh $i
        if (-not $url) { Write-Output "[Kit-Issue] Still queued: $($f.Name) - $script:ghWhy"; if ($script:ghWhy -match 'not installed|not signed in|repo unknown') { break } else { continue } }
        Move-Item -LiteralPath $f.FullName -Destination (Join-Path (Ensure-Dir $sent) $f.Name) -Force
        Write-Output "[Kit-Issue] Posted $url ($($f.Name))"; $ok++
    }
    Write-Output "[Kit-Issue] Flushed $ok of $($files.Count)."
    exit 0
}

if (-not $Title) { throw '-Title is required.' }
$k = Resolve-AgentKey $Agent
$ver = ''; if ($cfg.Contains('kitVersion')) { $ver = [string]$cfg.kitVersion }
$b = New-Object System.Text.StringBuilder
function Sec([string]$h, [string]$v) { if (-not $v) { $v = '_No response_' }; [void]$b.Append("### $h`n`n$v`n`n") }
Sec 'Summary' $Summary
if ($Type -eq 'bug') { Sec 'Steps to reproduce' $Steps; Sec 'Expected behavior' $Expected }
else { Sec 'Need' $Need; Sec 'Benefit' $Benefit }
$agentLabel = '_unknown_'; if ($k) { $agentLabel = $k }
Sec 'Agent' $agentLabel
Sec 'Kit version' $ver
if ($Item) { Sec 'Work item' $Item }
if ($ErrorText) { Sec 'Last error' ("``````text`n" + $ErrorText.Trim() + "`n``````") }
Sec 'Environment' ("PowerShell $($PSVersionTable.PSVersion); " + [System.Environment]::OSVersion.VersionString)
[void]$b.Append('_Filed from an agent chat via tools/New-KitIssue.ps1 (sanitized)._')

$labels = @(); if ($Type -eq 'bug') { $labels += 'bug' } else { $labels += 'enhancement' }
if ($k) { $labels += "agent:$k" }
$labels += 'from-agent'
$issue = @{
    title    = ((Protect-IssueText $Title) -replace '"', "'").Trim()
    body     = Protect-IssueText $b.ToString()
    labels   = $labels
    assignee = Get-Assignee
    repo     = Get-RepoInfo
}
$line = "[Kit-Issue] $Type | $($issue.title) | labels: $($labels -join ', ') | assignee: $(if ($issue.assignee) { $issue.assignee } else { '-' })"

if ($DraftOnly) {
    $parts = $issue.repo.Split('/')
    $j = [ordered]@{ host = ''; owner = ''; repo = ''; title = $issue.title; body = $issue.body; labels = $labels; assignees = @() }
    if ($parts.Count -ge 3) { $j.host = $parts[0]; $j.owner = $parts[1]; $j.repo = $parts[2] }
    if ($issue.assignee) { $j.assignees = @($issue.assignee) }
    Write-Output $line
    Write-Output (New-Object PSObject -Property $j | ConvertTo-Json -Depth 4)
    exit 0
}

Write-Output $line
if (-not $Confirm -and -not $ForceOutbox) {
    Write-Output "[Kit-Issue] DRAFT ONLY - NOT POSTED. Show the user this draft; post only after an explicit yes (same command + -Confirm)."
    Write-Output "Repo: $(if ($issue.repo) { $issue.repo } else { '(unknown)' })"
    Write-Output "Title: $($issue.title)"
    Write-Output '---'
    Write-Output $issue.body
    exit 0
}
$url = $null
if (-not $ForceOutbox) { $url = Send-Gh $issue }
if ($url) { Write-Output "[Kit-Issue] Posted $url"; exit 0 }
$f = Save-Outbox $issue
$why = 'forced'; if (-not $ForceOutbox) { $why = $script:ghWhy }
Write-Output "[Kit-Issue] QUEUED in $($f.Replace($script:KitRoot, '.')) ($why). Post later: tools\New-KitIssue.ps1 -Flush"
exit 0
