<#
  _KitRepo.ps1 - where the kit repo lives, and the one-time origin migration (1.1.47).
  Dot-source from Kit-Health.ps1 and Update-Kit.ps1 (no other dependency). Windows PowerShell 5.1, pure ASCII.
  The kit moved from the public repo packarmz-git/cebs-agent-kit-antigravity to the PRIVATE repo
  marshal-packard_fedex/cebs-agent-kit-antigravity on the FedEx managed GitHub account. A clone whose origin is
  exactly the old URL (with or without .git) is re-pointed with git remote set-url and fetched. A 403 / 404 /
  not-found / sign-in failure prints AGENT: KIT-REPO-ACCESS: the dev signs into GitHub with the FedEx account via SSO
  and asks Marshal Packard for collaborator access. Any other origin is never touched.
#>

$script:KitRepoUrl = 'https://github.com/marshal-packard_fedex/cebs-agent-kit-antigravity.git'
$script:KitRepoWeb = 'https://github.com/marshal-packard_fedex/cebs-agent-kit-antigravity'
$script:KitRepoSso = 'https://github.com/enterprises/fedex/sso'
$script:KitRepoOldUrls = @('https://github.com/packarmz-git/cebs-agent-kit-antigravity.git', 'https://github.com/packarmz-git/cebs-agent-kit-antigravity')

function Invoke-KitRepoGit([string]$dir, [string[]]$GitArgs) {
    $saved = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $out = & git -C $dir @GitArgs 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $saved
    return @{ Code = $code; Text = ((@($out | ForEach-Object { "$_" })) -join [Environment]::NewLine) }
}

function Test-KitRepoAccessError([string]$text) {
    # git output that means "no access to the private repo" rather than a network problem.
    return [bool]($text -match '(?i)(\b40[34]\b|repository not found|not found|permission to .* denied|access denied|authentication failed|could not read username|invalid username or password|saml|single sign-on|\bsso\b)')
}

function Get-KitRepoAccessLines {
    return @(
        'AGENT: KIT-REPO-ACCESS',
        ("[Kit] The kit repo is private now: $script:KitRepoWeb. Git could not read it with this PC's GitHub sign-in."),
        ("Tell the dev: 1) sign into GitHub with your FedEx GitHub account through FedEx SSO ($script:KitRepoSso); " +
            "2) ask Marshal Packard to add that FedEx GitHub account as a collaborator on the repo; 3) then run .\tools\Update-Kit.ps1 again " +
            '(if Git shows a GitHub sign-in window, sign in with the FedEx account). Nothing else changes in the clone.')
    )
}

function Repair-KitOrigin {
    # Re-point an origin that is exactly the old public URL. Returns the lines to print (empty when nothing to do).
    param([string]$KitDir, [switch]$NoFetch)
    $out = New-Object System.Collections.Generic.List[string]
    if (-not $KitDir -or -not (Test-Path -LiteralPath (Join-Path $KitDir '.git'))) { return @() }
    if (-not (Get-Command git -ErrorAction SilentlyContinue)) { return @() }
    $u = Invoke-KitRepoGit $KitDir @('remote', 'get-url', 'origin')
    if ($u.Code -ne 0) { return @() }
    $cur = $u.Text.Trim()
    if (-not ($script:KitRepoOldUrls -ccontains $cur)) { return @() }
    $s = Invoke-KitRepoGit $KitDir @('remote', 'set-url', 'origin', $script:KitRepoUrl)
    if ($s.Code -ne 0) { $out.Add("[Kit] The kit repo moved to $script:KitRepoUrl, but 'git remote set-url origin' failed: $($s.Text)"); return @($out.ToArray()) }
    $out.Add("AGENT: KIT-REPO-MOVED")
    $out.Add("[Kit] The kit repo moved. Changed this clone's origin: $cur -> $script:KitRepoUrl (git remote set-url origin).")
    if ($NoFetch) { return @($out.ToArray()) }
    $f = Invoke-KitRepoGit $KitDir @('fetch', 'origin')
    if ($f.Code -eq 0) { $out.Add('[Kit] Fetched from the new origin.'); return @($out.ToArray()) }
    if (Test-KitRepoAccessError $f.Text) { foreach ($l in (Get-KitRepoAccessLines)) { $out.Add($l) } }
    else { $out.Add('[Kit] Fetch from the new origin failed (network?). It is retried on the next Kit-Health or update run.') }
    $out.Add(('  git: ' + (($f.Text -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 3) -join ' | ')))
    return @($out.ToArray())
}
