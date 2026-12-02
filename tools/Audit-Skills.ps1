<#
.SYNOPSIS
  List and audit kit skills; regenerate docs\SKILLS-INDEX.md and docs\CONTEXT-MAP.md so they do not drift.
.DESCRIPTION
  Reads .agent\skills\<name>\SKILL.md. Checks that frontmatter has a name and a clear description, that
  referenced tools, KB docs and workflows exist, that names are unique, and that tools\context-map.json
  points at real skills. -Write (the default) regenerates the two docs. -Check only audits (exit 1 if
  any problem). Setup-Workspace.ps1 and Update-Kit.ps1 run -Write after a pull or first-run setup.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Audit-Skills.ps1
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Audit-Skills.ps1 -Check
#>
param([switch]$Check, [switch]$Write)
if (-not $Check -and -not $Write) { $Write = $true }
$ErrorActionPreference = 'Stop'
$kit = Split-Path -Parent $PSScriptRoot
$skillRoot = Join-Path $kit '.agent\skills'
$wfRoot = Join-Path $kit '.agent\workflows'
$toolDir = Join-Path $kit 'tools'
$kbDir = Join-Path $kit 'kb'
$mapPath = Join-Path $toolDir 'context-map.json'
$problems = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]

function Get-Fm([string]$text, [string]$key) {
    $m = [regex]::Match($text, '(?m)^' + [regex]::Escape($key) + ':\s*(.+)$')
    if (-not $m.Success) { return '' }
    return ($m.Groups[1].Value.Trim().Trim('"').Trim("'"))
}
function Split-Fm([string]$raw) {
    if ($raw.StartsWith("---")) {
        $rest = $raw.Substring(3)
        $ix = $rest.IndexOf("`n---")
        if ($ix -ge 0) {
            $fm = $rest.Substring(0, $ix).Trim()
            $body = $rest.Substring($ix + 4).TrimStart()
            if ($body.StartsWith("-`n")) { $body = $body.Substring(2) }
            elseif ($body.StartsWith("-`r`n")) { $body = $body.Substring(3) }
            return @{ fm = $fm; body = $body }
        }
    }
    return @{ fm = ''; body = $raw }
}
function Get-KbTitle([string]$nn) {
    if (-not (Test-Path -LiteralPath $kbDir)) { return $nn }
    $hit = Get-ChildItem -LiteralPath $kbDir -File -Filter ($nn + ' - *.txt') -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($hit) {
        $t = $hit.BaseName
        if ($t.Length -gt 3) { $t = $t.Substring(3).Trim().TrimStart('-').Trim() }
        if ($t.Length -gt 48) { $t = $t.Substring(0, 45).TrimEnd() + '...' }
        return $t
    }
    return $nn
}
function Get-GitDate([string]$rel) {
    $git = Get-Command git -ErrorAction SilentlyContinue
    if (-not $git) { return '' }
    if (-not (Test-Path -LiteralPath (Join-Path $kit '.git'))) { return '' }
    $o = & git -C $kit log -1 --format=%ci -- $rel 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $o) { return '' }
    return ([string]$o).Trim()
}

$skills = New-Object System.Collections.Generic.List[object]
if (Test-Path -LiteralPath $skillRoot) {
    foreach ($d in @(Get-ChildItem -LiteralPath $skillRoot -Directory | Sort-Object Name)) {
        $p = Join-Path $d.FullName 'SKILL.md'
        $rel = '.agent/skills/' + $d.Name + '/SKILL.md'
        $rec = [pscustomobject]@{
            Folder = $d.Name; Path = $p; Rel = $rel; Name = $d.Name; Description = ''; Keywords = ''
            Tools = @(); Kb = @(); Workflows = @(); Updated = ''; Ok = $true
        }
        if (-not (Test-Path -LiteralPath $p)) {
            $problems.Add("Skill folder '$($d.Name)' has no SKILL.md")
            $rec.Ok = $false
            $skills.Add($rec)
            continue
        }
        $raw = [System.IO.File]::ReadAllText($p)
        $parts = Split-Fm $raw
        if (-not $parts.fm) {
            $problems.Add("$rel : missing YAML frontmatter (need name and description)")
            $rec.Ok = $false
        } else {
            $nm = Get-Fm $parts.fm 'name'
            $ds = Get-Fm $parts.fm 'description'
            $kw = Get-Fm $parts.fm 'keywords'
            if ($nm) { $rec.Name = $nm }
            $rec.Description = $ds
            $rec.Keywords = $kw
            if (-not $nm) { $problems.Add("$rel : frontmatter has no name"); $rec.Ok = $false }
            elseif ($nm -ne $d.Name) { $warnings.Add("$rel : frontmatter name '$nm' does not match folder '$($d.Name)'") }
            if (-not $ds) { $problems.Add("$rel : frontmatter has no description"); $rec.Ok = $false }
            elseif ($ds.Length -lt 40) { $problems.Add("$rel : description is too short to be a when-to-use line"); $rec.Ok = $false }
        }
        $body = $parts.body
        $toolSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($m in [regex]::Matches($raw, '(?i)tools[\\/]([A-Za-z][A-Za-z0-9_.-]*\.ps1)')) {
            [void]$toolSet.Add($m.Groups[1].Value)
        }
        $rec.Tools = @($toolSet)
        foreach ($t in $rec.Tools) {
            if (-not (Test-Path -LiteralPath (Join-Path $toolDir $t))) {
                $problems.Add("$rel : references missing tool tools\$t")
                $rec.Ok = $false
            }
        }
        $kbSet = New-Object 'System.Collections.Generic.HashSet[string]'
        foreach ($m in [regex]::Matches($raw, '(?i)(?:\[KB-|KB-|kb[\\/])(\d{2})')) { [void]$kbSet.Add($m.Groups[1].Value) }
        $rec.Kb = @($kbSet | Sort-Object)
        foreach ($nn in $rec.Kb) {
            $hits = @(Get-ChildItem -LiteralPath $kbDir -File -Filter ($nn + ' - *') -ErrorAction SilentlyContinue)
            if ($hits.Count -eq 0) { $warnings.Add("$rel : mentions KB-$nn but no kb\$nn - * file was found") }
        }
        $wfSet = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
        foreach ($m in [regex]::Matches($raw, '(?i)\.agent[\\/]workflows[\\/]([a-z0-9-]+)')) { [void]$wfSet.Add($m.Groups[1].Value) }
        $rec.Workflows = @($wfSet)
        foreach ($w in $rec.Workflows) {
            if (-not (Test-Path -LiteralPath (Join-Path $wfRoot ($w + '.md')))) {
                $problems.Add("$rel : references missing workflow $w")
                $rec.Ok = $false
            }
        }
        $gd = Get-GitDate $rel
        if ($gd) { $rec.Updated = $gd }
        else { $rec.Updated = (Get-Item -LiteralPath $p).LastWriteTime.ToString('yyyy-MM-dd HH:mm') }
        if (-not $rec.Keywords) {
            $words = @($d.Name -split '-')
            foreach ($w in @($rec.Description -split '[^A-Za-z0-9]+')) {
                if ($w.Length -ge 4) { $words += $w.ToLowerInvariant() }
            }
            $uniq = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
            $kwl = @(); foreach ($w in $words) { if ($uniq.Add($w)) { $kwl += $w } }
            $rec.Keywords = ($kwl | Select-Object -First 12) -join ', '
        }
        $skills.Add($rec)
    }
} else {
    $problems.Add('No .agent\skills folder found')
}

$byName = @{}
foreach ($s in $skills) {
    $k = $s.Name.ToLowerInvariant()
    if ($byName.ContainsKey($k)) { $problems.Add("Duplicate skill name '$($s.Name)' (folders $($byName[$k].Folder) and $($s.Folder))") }
    else { $byName[$k] = $s }
}

# Overlap: one description contained in another
for ($i = 0; $i -lt $skills.Count; $i++) {
    for ($j = $i + 1; $j -lt $skills.Count; $j++) {
        $a = [string]$skills[$i].Description; $b = [string]$skills[$j].Description
        if ($a.Length -ge 40 -and $b.Length -ge 40) {
            if ($a -eq $b) { $warnings.Add("Skills '$($skills[$i].Folder)' and '$($skills[$j].Folder)' have the same description") }
        }
    }
}

$tasks = @()
if (Test-Path -LiteralPath $mapPath) {
    $map = [System.IO.File]::ReadAllText($mapPath) | ConvertFrom-Json
    if ($map.tasks) { $tasks = @($map.tasks) }
    $mapped = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
    $ti = 0
    foreach ($t in $tasks) {
        $ti++
        $label = [string]$t.task
        if (-not $label) { $label = "task #$ti" }
        foreach ($sk in @($t.skills)) {
            [void]$mapped.Add([string]$sk)
            if (-not $byName.ContainsKey(([string]$sk).ToLowerInvariant())) {
                $problems.Add("context-map.json task '$label' lists unknown skill '$sk'")
            }
        }
        foreach ($w in @($t.workflows)) {
            if ($w -and -not (Test-Path -LiteralPath (Join-Path $wfRoot ($w + '.md')))) {
                $problems.Add("context-map.json task '$label' lists missing workflow /$w")
            }
        }
        foreach ($tl in @($t.tools)) {
            if ($tl -and -not (Test-Path -LiteralPath (Join-Path $toolDir $tl))) {
                $problems.Add("context-map.json task '$label' lists missing tool tools\$tl")
            }
        }
        foreach ($nn in @($t.kb)) {
            $hits = @(Get-ChildItem -LiteralPath $kbDir -File -Filter ($nn + ' - *') -ErrorAction SilentlyContinue)
            if ($hits.Count -eq 0) { $warnings.Add("context-map.json task '$label' lists KB-$nn (no kb\$nn - * file)") }
        }
    }
    foreach ($s in $skills) {
        if (-not $mapped.Contains($s.Folder) -and -not $mapped.Contains($s.Name)) {
            $warnings.Add("Skill '$($s.Folder)' is not listed in any context-map.json task (add it, or leave it as supporting-only)")
        }
    }
} else {
    $problems.Add('tools\context-map.json is missing')
}

function Esc([string]$s) { if (-not $s) { return '' }; return ($s -replace '\|', '/' -replace [char]13, "" -replace [char]10, " ") }

if ($Write) {
    $idx = New-Object System.Collections.Generic.List[string]
    $idx.Add('# Skills index')
    $idx.Add('')
    $idx.Add('Generated by `tools\Audit-Skills.ps1` from `.agent/skills/*/SKILL.md`. Do not edit this file by hand; run the script (Setup-Workspace and Update-Kit do).')
    $idx.Add('In a new conversation, consult `docs/CONTEXT-MAP.md` first and load only the skills that row names. Each skill is self-contained (prerequisites, tools, KB).')
    $idx.Add('')
    $idx.Add('| Skill | When to use | Trigger keywords | Tools / KB | Last updated |')
    $idx.Add('|---|---|---|---|---|')
    foreach ($s in $skills) {
        $when = Esc $s.Description
        $kw = Esc $s.Keywords
        $tk = @()
        foreach ($t in $s.Tools) { $tk += ('`' + $t + '`') }
        foreach ($nn in $s.Kb) { $tk += ('KB-' + $nn) }
        $res = ($tk -join ', ')
        if (-not $res) { $res = '-' }
        $idx.Add('| `' + $s.Folder + '` | ' + $when + ' | ' + $kw + ' | ' + $res + ' | ' + $s.Updated + ' |')
    }
    $idx.Add('')
    $idx.Add('## Audit checklist')
    $idx.Add('')
    $idx.Add('- Frontmatter present (`name`, `description`) on every `SKILL.md`')
    $idx.Add('- Description is a clear when-to-use line (not just the skill name)')
    $idx.Add('- Referenced tools, workflows and KB docs exist')
    $idx.Add('- Skill names are unique; folders match `name`')
    $idx.Add('- `tools/context-map.json` (and the generated `docs/CONTEXT-MAP.md`) point at real skills')
    $idx.Add('')
    if ($problems.Count -eq 0 -and $warnings.Count -eq 0) {
        $idx.Add('Last audit: all checks passed.')
    } else {
        $idx.Add('Last audit findings:')
        foreach ($p in $problems) { $idx.Add('- PROBLEM: ' + $p) }
        foreach ($w in $warnings) { $idx.Add('- WARNING: ' + $w) }
    }
    $idx.Add('')
    $docs = Join-Path $kit 'docs'
    if (-not (Test-Path -LiteralPath $docs)) { New-Item -ItemType Directory -Path $docs -Force | Out-Null }
    [System.IO.File]::WriteAllText((Join-Path $docs 'SKILLS-INDEX.md'), (($idx -join "`r`n") + "`r`n"))
    Write-Output ('Wrote docs\SKILLS-INDEX.md (' + $skills.Count + ' skills).')

    $cm = New-Object System.Collections.Generic.List[string]
    $cm.Add('# Context map')
    $cm.Add('')
    $cm.Add('Consult this file first in every conversation, including a brand-new chat with no prior memory.')
    $cm.Add('Pick the row that matches the task and load only those skills, workflows, tools and KB docs. Then read `memory/TEAM-MEMORY.md` (team rules) and apply `GEMINI.md` (your personal memory, gitignored).')
    $cm.Add('Generated by `tools\Audit-Skills.ps1` from `tools/context-map.json`. Do not edit this file by hand; edit the JSON and re-run the script.')
    $cm.Add('')
    $cm.Add('| Task | Skills | Workflows | Tools | KB docs |')
    $cm.Add('|---|---|---|---|---|')
    foreach ($t in $tasks) {
        $sk = @(); foreach ($x in @($t.skills)) { $sk += ('`' + $x + '`') }
        $wf = @(); foreach ($x in @($t.workflows)) { $wf += ('`/' + $x + '`') }
        $tl = @(); foreach ($x in @($t.tools)) { $tl += ('`' + $x + '`') }
        $kb = @(); foreach ($x in @($t.kb)) { $ttl = Get-KbTitle $x; $kb += ('KB-' + $x + ' (' + $ttl + ')') }
        $cm.Add('| ' + (Esc ([string]$t.task)) + ' | ' + ($(if ($sk) { $sk -join ', ' } else { '-' })) + ' | ' + ($(if ($wf) { $wf -join ', ' } else { '-' })) + ' | ' + ($(if ($tl) { $tl -join ', ' } else { '-' })) + ' | ' + ($(if ($kb) { $kb -join '; ' } else { '-' })) + ' |')
    }
    $cm.Add('')
    $cm.Add('If no row fits, use the `fastest-source` skill, then `docs/SKILLS-INDEX.md` to pick a skill by keywords. Type `/` in the conversation to list workflows.')
    $cm.Add('')
    [System.IO.File]::WriteAllText((Join-Path $docs 'CONTEXT-MAP.md'), (($cm -join "`r`n") + "`r`n"))
    Write-Output ('Wrote docs\CONTEXT-MAP.md (' + $tasks.Count + ' tasks).')
}

Write-Output ('Skills: ' + $skills.Count + '. Problems: ' + $problems.Count + '. Warnings: ' + $warnings.Count + '.')
foreach ($p in $problems) { Write-Output ('PROBLEM: ' + $p) }
foreach ($w in $warnings) { Write-Output ('WARNING: ' + $w) }
if ($problems.Count -eq 0) { Write-Output 'AUDIT: OK' }
if ($Check -and $problems.Count -gt 0) { exit 1 }
exit 0
