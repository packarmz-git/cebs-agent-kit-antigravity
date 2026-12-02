<#
.SYNOPSIS
  One-shot read-only CEBS DB metadata gather for the local database KB.
.DESCRIPTION
  Runs several metadata-only queries through tools\Db-Query.ps1 (L1-L6 only; never Prod)
  and writes one report file under local\db-map\. No business-row dumps, no DML/DDL.
.EXAMPLE
  cd C:\Users\3707566\Documents\cebs_agent_kit
  powershell -NoProfile -ExecutionPolicy Bypass -File .\tools\Gather-DbMap.ps1 -Env L1
#>
param(
    [ValidateSet('L1','L2','L3','L4','L5','L6')][string]$Env = 'L1',
    [string]$OutDir,
    [int]$MaxRows = 2000,
    [int]$TimeoutSec = 120
)

$ErrorActionPreference = 'Stop'
$kitRoot = if ((Split-Path $PSScriptRoot -Leaf) -eq 'tools') { Split-Path $PSScriptRoot -Parent } else { $PSScriptRoot }
if (-not (Test-Path -LiteralPath (Join-Path $kitRoot 'tools\Db-Query.ps1'))) {
    # Allow running from tools\ or from a sibling copy under tools\
    if (Test-Path -LiteralPath (Join-Path $kitRoot 'Db-Query.ps1')) {
        $kitRoot = Split-Path $kitRoot -Parent
    } elseif (Test-Path -LiteralPath (Join-Path (Get-Location) 'tools\Db-Query.ps1')) {
        $kitRoot = (Get-Location).Path
    } else {
        throw "Run this from the kit root (must contain tools\Db-Query.ps1). Current: $PSScriptRoot"
    }
}

$dbQuery = Join-Path $kitRoot 'tools\Db-Query.ps1'
if (-not $OutDir) { $OutDir = Join-Path $kitRoot 'local\db-map' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$outFile = Join-Path $OutDir ("db-map-{0}-{1}.md" -f $Env, $stamp)
$rawDir = Join-Path $OutDir ("raw-{0}-{1}" -f $Env, $stamp)
New-Item -ItemType Directory -Force -Path $rawDir | Out-Null

function Invoke-DbMeta {
    param([string]$Name, [string]$Sql)
    $safe = ($Name -replace '[^A-Za-z0-9._-]', '_')
    $raw = Join-Path $rawDir ("{0}.txt" -f $safe)
    Write-Host ("== {0}" -f $Name)
    $args = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass',
        '-File', $dbQuery,
        '-Env', $Env,
        '-Sql', $Sql,
        '-MaxRows', $MaxRows,
        '-TimeoutSec', $TimeoutSec,
        '-Tsv'
    )
    $output = & powershell.exe @args 2>&1 | ForEach-Object { "$_" }
    $text = ($output -join "`r`n")
    [System.IO.File]::WriteAllText($raw, $text)
    return [pscustomobject]@{ Name = $Name; Sql = $Sql; RawPath = $raw; Text = $text }
}

$queries = @(
    @{
        Name = '01-session'
        Sql  = "select user as db_user, sys_context('USERENV','CURRENT_SCHEMA') as current_schema, sys_context('USERENV','DB_NAME') as db_name, sys_context('USERENV','SERVICE_NAME') as service_name, sys_context('USERENV','SERVER_HOST') as server_host from dual"
    },
    @{
        Name = '02-schemas'
        Sql  = "select username from all_users where regexp_like(username, 'PEGA|EBS|FEDEX|CASE|RULES|DATA', 'i') order by username"
    },
    @{
        Name = '03-tables-work-ebs-fedex'
        Sql  = "select owner, table_name from all_tables where regexp_like(table_name, '^(PC_|PR_|EBS_|FEDEX|WORK|ASSIGN|AUTOASS|OPERATOR|SLA|CASENOTE|PR4_)', 'i') or regexp_like(table_name, 'EBS|FEDEX|AUTOASS|OPERATOR|SLA21|CASENOTE', 'i') order by owner, table_name"
    },
    @{
        Name = '04-views-rule-lookup'
        Sql  = "select owner, view_name from all_views where regexp_like(view_name, 'PR4_RULE|RULE_VW|PR_RULE', 'i') order by owner, view_name"
    },
    @{
        Name = '05-known-candidates'
        Sql  = @"
select owner, object_name, object_type
from all_objects
where object_type in ('TABLE','VIEW','SYNONYM')
  and (
    upper(object_name) in (
      'EBS_WORK','PC_WORK','PR_WORK',
      'PR_FEDEX_FW_EBSFW_DATA_AUTOASS',
      'PR_FEDEX_DATA_OPERATORASSIGNME',
      'PR4_RULE_VW','PR4_RULE'
    )
    or regexp_like(object_name, 'OPERATORASSIGN|AUTOASS|EBS_WORK|CASENOTE|SLA21', 'i')
  )
order by owner, object_type, object_name
"@
    },
    @{
        Name = '06-columns-workish'
        Sql  = @"
select owner, table_name, column_name, data_type, data_length, nullable, column_id
from all_tab_columns
where (
  upper(table_name) in ('EBS_WORK','PC_WORK','PR_WORK','PR_FEDEX_FW_EBSFW_DATA_AUTOASS','PR_FEDEX_DATA_OPERATORASSIGNME')
  or regexp_like(table_name, 'AUTOASS|OPERATORASSIGN|EBS_WORK', 'i')
)
order by owner, table_name, column_id
"@
    },
    @{
        Name = '07-indexes-workish'
        Sql  = @"
select i.owner, i.table_name, i.index_name, i.uniqueness, c.column_position, c.column_name
from all_indexes i
join all_ind_columns c
  on c.index_owner = i.owner and c.index_name = i.index_name
where (
  upper(i.table_name) in ('EBS_WORK','PC_WORK','PR_WORK','PR_FEDEX_FW_EBSFW_DATA_AUTOASS','PR_FEDEX_DATA_OPERATORASSIGNME')
  or regexp_like(i.table_name, 'AUTOASS|OPERATORASSIGN|EBS_WORK', 'i')
)
order by i.owner, i.table_name, i.index_name, c.column_position
"@
    },
    @{
        Name = '08-constraints-pk-fk'
        Sql  = @"
select owner, table_name, constraint_name, constraint_type, r_owner, r_constraint_name, status
from all_constraints
where constraint_type in ('P','U','R')
  and (
    upper(table_name) in ('EBS_WORK','PC_WORK','PR_WORK','PR_FEDEX_FW_EBSFW_DATA_AUTOASS','PR_FEDEX_DATA_OPERATORASSIGNME')
    or regexp_like(table_name, 'AUTOASS|OPERATORASSIGN|EBS_WORK', 'i')
  )
order by owner, table_name, constraint_type, constraint_name
"@
    },
    @{
        Name = '09-synonyms'
        Sql  = @"
select owner, synonym_name, table_owner, table_name
from all_synonyms
where (
  upper(synonym_name) in ('EBS_WORK','PC_WORK','PR4_RULE_VW','PR_FEDEX_FW_EBSFW_DATA_AUTOASS','PR_FEDEX_DATA_OPERATORASSIGNME')
  or regexp_like(synonym_name, 'AUTOASS|OPERATORASSIGN|EBS_WORK|PR4_RULE', 'i')
)
order by owner, synonym_name
"@
    }
)

$results = @()
$failures = @()
foreach ($q in $queries) {
    try {
        $results += Invoke-DbMeta -Name $q.Name -Sql $q.Sql
    } catch {
        $msg = $_.Exception.Message
        $failures += [pscustomobject]@{ Name = $q.Name; Error = $msg }
        Write-Host ("FAILED {0}: {1}" -f $q.Name, $msg)
    }
}

# Optional DESCRIBE for objects that appeared (best-effort; ignore failures)
$describeTargets = @(
    'EBS_WORK',
    'PC_WORK',
    'PR_FEDEX_FW_EBSFW_DATA_AUTOASS',
    'PR_FEDEX_DATA_OPERATORASSIGNME',
    'pr4_rule_vw'
)
foreach ($t in $describeTargets) {
    $name = "10-describe-$t"
    try {
        $results += Invoke-DbMeta -Name $name -Sql ("describe {0}" -f $t)
    } catch {
        $failures += [pscustomobject]@{ Name = $name; Error = $_.Exception.Message }
    }
}

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('# CEBS DB map gather')
[void]$sb.AppendLine()
[void]$sb.AppendLine(('- Environment: **{0}**' -f $Env))
[void]$sb.AppendLine(('- Captured: {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')))
[void]$sb.AppendLine(('- Kit root: `{0}`' -f $kitRoot))
[void]$sb.AppendLine(('- Raw outputs: `{0}`' -f $rawDir))
[void]$sb.AppendLine('- Mode: read-only metadata via Db-Query.ps1 (no business rows)')
[void]$sb.AppendLine()
[void]$sb.AppendLine('## Seed notes from product docs (unverified until confirmed above)')
[void]$sb.AppendLine('- Schemas mentioned in product KB: PegaRules, PegaData; also CASEEBS_DATA3_SCHEMA in prior notes')
[void]$sb.AppendLine('- Class group FedEx-EBS-Work -> work table EBS_Work (verify)')
[void]$sb.AppendLine('- FedEx-FW-EBSFW-Work may be a separate class group/pool (verify)')
[void]$sb.AppendLine('- Candidate maps to verify:')
[void]$sb.AppendLine('  - FedEx-Data-OperatorAssignmentBucket <-> CASEEBS_DATA3_SCHEMA.pr_FedEx_Data_OperatorAssignme')
[void]$sb.AppendLine('  - FedEx-FW-EBSFW-Data-AutoAssign <-> PR_FEDEX_FW_EBSFW_DATA_AUTOASS')
[void]$sb.AppendLine('- CaseNotes / SLA21 physical tables unknown')
[void]$sb.AppendLine('- Rule lookup view candidate: pr4_rule_vw')
[void]$sb.AppendLine()

if ($failures.Count) {
    [void]$sb.AppendLine('## Failures')
    foreach ($f in $failures) {
        [void]$sb.AppendLine(('- **{0}**: {1}' -f $f.Name, ($f.Error -replace '\s+', ' ')))
    }
    [void]$sb.AppendLine()
}

foreach ($r in $results) {
    [void]$sb.AppendLine(('## {0}' -f $r.Name))
    [void]$sb.AppendLine()
    [void]$sb.AppendLine('```sql')
    [void]$sb.AppendLine($r.Sql.Trim())
    [void]$sb.AppendLine('```')
    [void]$sb.AppendLine()
    [void]$sb.AppendLine('```')
    [void]$sb.AppendLine($r.Text)
    [void]$sb.AppendLine('```')
    [void]$sb.AppendLine()
}

[System.IO.File]::WriteAllText($outFile, $sb.ToString())
Write-Host ""
Write-Host ("Done. Report: {0}" -f $outFile)
Write-Host ("Raw folder: {0}" -f $rawDir)
if ($failures.Count) {
    Write-Host ("Failures: {0}" -f $failures.Count)
    exit 1
}
exit 0
