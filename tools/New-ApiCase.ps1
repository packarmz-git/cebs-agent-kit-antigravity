<#
.SYNOPSIS
  1.1.18 fast path: create a CEBS test case from a known-good synthetic template (no spec reading).
.DESCRIPTION
  For "create X case in Ln": load templates\api\<Operation>.json (or -BodyFile), apply -Overrides,
  dry-run then submit via Api-Case. On success, save the payload as the new known-good template.
  Never Prod. Phone fields in the seed template are exactly 10 digits.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\New-ApiCase.ps1 -Operation createServiceChangeCase -Env L3 -DryRun
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\New-ApiCase.ps1 -Operation createServiceChangeCase -Env L3
#>
param(
    [Parameter(Mandatory = $true)][string]$Operation,
    [Parameter(Mandatory = $true)][ValidateSet('L1', 'L3', 'L4', 'L6')][string]$Env,
    [hashtable]$Overrides,
    [string]$BodyFile,
    [Alias('Story', 'Id')][string]$Item,
    [string]$Agent = 'testdata',
    [switch]$DryRun,
    [switch]$NoSaveTemplate,
    [int]$TimeoutSec = 0
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
Assert-NotPaused
$cfg = Get-KitConfig
if (Test-DryRun) { $DryRun = [switch]$true }

$tplDir = Join-Kit 'templates\api'
$tpl = Join-Path $tplDir ($Operation + '.json')
if ($BodyFile) {
    if (-not (Test-Path -LiteralPath $BodyFile)) { throw "Body file not found: $BodyFile" }
    $raw = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $BodyFile).ProviderPath)
} elseif (Test-Path -LiteralPath $tpl) {
    $raw = [System.IO.File]::ReadAllText($tpl)
    Write-Output "[New-ApiCase] template: $tpl"
} else {
    Write-Output "NO TEMPLATE: templates\api\$Operation.json missing. Use cebs-api-cases skill (Api-Spec Example) once, then save a known-good body as that template."
    exit 3
}
try { $obj = $raw | ConvertFrom-Json } catch { throw "Template/body is not valid JSON: $($_.Exception.Message)" }

# Strip kit meta
if ($obj.PSObject.Properties['_cebsTemplate']) { $obj.PSObject.Properties.Remove('_cebsTemplate') }

function Set-PathValue($root, [string]$path, $value) {
    $parts = $path -split '\.'
    $cur = $root
    for ($i = 0; $i -lt $parts.Count - 1; $i++) {
        $p = $parts[$i]
        if (-not $cur.PSObject.Properties[$p]) { $cur | Add-Member -NotePropertyName $p -NotePropertyValue ([pscustomobject]@{}) -Force }
        $cur = $cur.$p
    }
    $leaf = $parts[-1]
    if ($cur.PSObject.Properties[$leaf]) { $cur.$leaf = $value }
    else { $cur | Add-Member -NotePropertyName $leaf -NotePropertyValue $value -Force }
}
if ($Overrides) {
    foreach ($k in @($Overrides.Keys)) { Set-PathValue $obj ([string]$k) $Overrides[$k] }
}

# Ensure defaults when present in tree
try {
    if ($obj.ClientDetails -and $obj.ClientDetails.PSObject.Properties['ApplicationID']) {
        if (-not [string]$obj.ClientDetails.ApplicationID -or [string]$obj.ClientDetails.ApplicationID -eq '3534442') { $obj.ClientDetails.ApplicationID = 'CEBS' }
    }
    if ($obj.Data -and $obj.Data.PSObject.Properties['CaseOrigin']) {
        if (-not [string]$obj.Data.CaseOrigin -or [string]$obj.Data.CaseOrigin -eq 'ACM') { $obj.Data.CaseOrigin = 'Manual' }
    }
} catch { }

$workBody = Join-Kit ('work\_shared\api\' + $Operation + '-' + $Env + '-body.json')
$wd = Split-Path $workBody -Parent
if (-not (Test-Path -LiteralPath $wd)) { New-Item -ItemType Directory -Path $wd -Force | Out-Null }
$bodyText = ($obj | ConvertTo-Json -Depth 30)
[System.IO.File]::WriteAllText($workBody, ($bodyText.TrimEnd() + "`n"))

$apiArgs = @('-Env', $Env, '-Operation', $Operation, '-BodyFile', $workBody, '-Agent', $Agent)
if ($Item) { $apiArgs += @('-Item', $Item) }
if ($TimeoutSec -gt 0) { $apiArgs += @('-TimeoutSec', "$TimeoutSec") }
if ($DryRun) { $apiArgs += '-DryRun' }

Write-Output "[New-ApiCase] invoking Api-Case $($apiArgs -join ' ')"
$out = & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Api-Case.ps1') @apiArgs 2>&1 | Out-String
Write-Output $out
$code = $LASTEXITCODE
if ($code -ne 0) { exit $code }

if (-not $DryRun -and -not $NoSaveTemplate -and $out -match '(?m)^CASE ID:') {
    if (-not (Test-Path -LiteralPath $tplDir)) { New-Item -ItemType Directory -Path $tplDir -Force | Out-Null }
    $save = $obj | ConvertTo-Json -Depth 30
    $meta = "`n"
    # re-add meta as sibling via text append is awkward; write object with meta
    $obj2 = $bodyText | ConvertFrom-Json
    $obj2 | Add-Member -NotePropertyName _cebsTemplate -NotePropertyValue ([pscustomobject]@{
        operation = $Operation; env = $Env; saved = (Get-Date).ToString('o')
        notes = 'SYNTHETIC known-good saved after successful create. Phones = exactly 10 digits.'
    }) -Force
    [System.IO.File]::WriteAllText($tpl, ((($obj2 | ConvertTo-Json -Depth 30).TrimEnd()) + "`n"))
    Write-Output "[New-ApiCase] saved known-good template: $tpl"
}
exit 0
