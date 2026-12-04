<#
.SYNOPSIS
  Read-only Oracle SQL against the CEBS test databases L1-L6 (never Prod) (1.1.13).
.DESCRIPTION
  - Only one SELECT / WITH query, EXPLAIN PLAN FOR <query> or DESCRIBE <table> per call. DML, DDL, PL/SQL blocks, COMMIT,
    GRANT, FOR UPDATE, DBMS_/UTL_ calls, db links, SELECT INTO are refused by the parser.
  - The session is opened read-only: SET TRANSACTION READ ONLY is the first statement; the session always ends with ROLLBACK.
    (EXPLAIN PLAN writes PLAN_TABLE, so it runs without READ ONLY and is rolled back.)
  - Row cap (1.1.46): a SELECT / WITH search returns at most 20 rows by default. When the cap is hit it prints
    'NOTICE: 20+ rows: narrow the search ...' - refine the query (exact pyRuleName / pyClassName, ruleset, latest version)
    rather than raising the limit. -MaxRows N overrides (max 100000); -MaxRows 0 = no cap (bulk callers pass it explicitly).
    No default cap when the SQL already limits itself (ROWNUM / FETCH FIRST / FETCH NEXT) or is an aggregate (COUNT/SUM/
    AVG/MIN/MAX, GROUP BY); those, DESCRIBE and EXPLAIN PLAN keep a 5000-row safety cap. -TimeoutSec default 60, max 600.
  - Rule lookup builder (1.1.46): -RuleName <names> [-RuleType Rule-...] [-AppliesTo <class>] [-RuleSet <name>] [-Like]
    [-AllVersions] builds ONE query on config ruleLookupView (default pr4_rule_vw): exact names (IN list, up to 1000) or,
    with -Like, fragment search on pyRuleName / pxInsName. Default = LATEST version only (highest pyRuleSetVersion per rule
    type + class + rule name + ruleset, via ROW_NUMBER() OVER (PARTITION BY ...)); -AllVersions returns every version.
  - Connection (connect string host:port/service or TNS descriptor, user, password) per env: from config.json
    (environments.<env>.db; the dev gets config.json from Marshal Packard), else a leftover DPAPI store local\secrets\db.json (git-ignored).
    Never printed; agents never read either file. No popup. -Reset -ConfirmReset (the USER only, in their own terminal)
    clears a leftover store; config.json (from Marshal Packard) is used afterwards. 1.1.16: an unreadable leftover store or a value that does not
    decrypt stops with CRED STORE UNREADABLE / DECRYPT FAILED (get an updated config.json from Marshal Packard instead; nothing is overwritten).
    Connect string forms (1.1.16): host:port/service, //host:port/service, host:port:SID, jdbc:oracle:thin:@..., a TNS descriptor,
    ldap://<directory>[:389]/<service>,cn=OracleContext[,dc=...] (resolved read-only like SQL Developer: anonymous bind,
    filter (cn=<service>), orclNetDescString), or a TNS alias. Never-Prod is checked on the resolved database host / service,
    not on the LDAP directory host. Need DB credentials: contact Marshal Packard (marshal.packard@fedex.com).
  - Driver: Oracle.ManagedDataAccess.dll (ODP.NET Managed, free Oracle download from NuGet, no Oracle client install).
    -InstallDriver (Setup-Workspace.ps1 runs it; idempotent) downloads the pinned dependency-free build (config dbDriverVersion,
    default 19.18.0, lib\net40 for Windows PowerShell 5.1 / .NET Framework 4.x) into local\drivers\ and unblocks it.
    1.1.15: newer packages (19.19+, 21.x, 23.x) need System.Text.Json / System.Memory / System.Formats.Asn1 ... that PowerShell
    5.1 does not have: loading them gave "Unable to load one or more of the requested types" - a driver like that is
    replaced (old copy kept in local\drivers\old-<version>\). -Diagnose prints PS edition, CLR, driver path / version /
    target framework, the Zone.Identifier block and every LoaderException. -Check reports status.
  - Results print as a table (cells cut at 40 chars); -Tsv prints tab-separated full values (Export-Rules -Resolve uses it); -Csv saves them to <item>\test-data\db\. Test data only: never copy customer data into chats.
.EXAMPLE
  .\tools\Db-Query.ps1 -Env L3 -Sql "select pzinskey, pxcreatedatetime from pc_work where rownum <= 5"
  .\tools\Db-Query.ps1 -Env L1 -Sql "describe pc_work"
  .\tools\Db-Query.ps1 -Env L1 -RuleName OverallSLA -RuleType Rule-Declare-Expressions     # latest version of each match
  .\tools\Db-Query.ps1 -Env L1 -RuleName SLA -Like -RuleType Rule-Obj-Activity             # fragment search, latest, 20 rows
  .\tools\Db-Query.ps1 -Env L1 -RuleName RunAutoAssignQueued,EBSCreateCase -AllVersions   # every version (version history)
  .\tools\Db-Query.ps1 -Check
#>
param(
    [ValidateSet('', 'L1', 'L2', 'L3', 'L4', 'L5', 'L6')][string]$Env = '',
    [Alias('Query')][string]$Sql, [string]$SqlFile,
    [int]$MaxRows = 20, [int]$TimeoutSec = 60,
    [string[]]$RuleName, [string]$RuleType, [string]$AppliesTo, [string]$RuleSet, [switch]$Like, [switch]$AllVersions,
    [Alias('Story', 'Id')][string]$Item, [string]$Agent = 'qa', [switch]$Csv,
    [switch]$Check, [switch]$Reset, [switch]$ConfirmReset, [switch]$InstallDriver, [switch]$Diagnose, [switch]$Tsv,
    [Parameter(ValueFromRemainingArguments = $true)]$Rest
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\_Common.ps1"
Assert-NotPaused
if ($Rest) { Write-Output "Db-Query: ignored unknown option(s): $(@($Rest) -join ' ')" }
$TimeoutSec = [Math]::Max(5, [Math]::Min($TimeoutSec, 600))
$maxRowsGiven = $PSBoundParameters.ContainsKey('MaxRows')
$contact = 'contact Marshal Packard (marshal.packard@fedex.com)'

function Get-DriverInfo([string]$p) {
    $o = [ordered]@{ path = $p; file = ''; asm = ''; tfm = ''; blocked = $false }
    try { $o.file = [Diagnostics.FileVersionInfo]::GetVersionInfo($p).FileVersion } catch { }
    try { $o.asm = [Reflection.AssemblyName]::GetAssemblyName($p).Version.ToString() } catch { $o.asm = 'unreadable (' + ($_.Exception.Message -replace '\s+', ' ') + ')' }
    try { $o.blocked = [bool](Get-Item -LiteralPath $p -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue) } catch { }
    $mf = Join-Path (Split-Path $p -Parent) 'Oracle.ManagedDataAccess.version.txt'
    if (Test-Path -LiteralPath $mf) { $o.tfm = ([System.IO.File]::ReadAllText($mf)).Trim() }
    return $o
}
$cfgD = Get-KitConfig
$pin = '19.18.0'; if ($cfgD.Contains('dbDriverVersion') -and [string]$cfgD.dbDriverVersion) { $pin = [string]$cfgD.dbDriverVersion }
if ($InstallDriver) {
    # idempotent: the pinned build already in local\drivers\ -> nothing to do (Setup-Workspace.ps1 runs this)
    $dd = Join-Kit 'local\drivers'; Ensure-Dir $dd
    $dst = Join-Path $dd 'Oracle.ManagedDataAccess.dll'; $mf = Join-Path $dd 'Oracle.ManagedDataAccess.version.txt'
    $have = ''; if ((Test-Path -LiteralPath $dst) -and (Test-Path -LiteralPath $mf)) { $have = (([System.IO.File]::ReadAllText($mf)).Trim() -split '\s+')[0] }
    if ($have -eq $pin) { try { Unblock-File -LiteralPath $dst -ErrorAction SilentlyContinue } catch { }; Write-Output "Driver already installed: local\drivers\Oracle.ManagedDataAccess.dll ($pin). Nothing to do."; exit 0 }
    if ($env:CEBS_TEST_ROOT -and -not $env:CEBS_TEST_NUPKG) { Write-Output "SKIPPED (tests): no download of the Oracle driver in a test run."; exit 0 }
    if (Test-Path -LiteralPath $dst) {
        $old = Get-DriverInfo $dst; $ov = $(if ($have) { $have } elseif ($old.file) { $old.file } else { 'unknown' })
        $od = Join-Path $dd ('old-' + ($ov -replace '[^\w.\-]', '_')); Ensure-Dir $od
        # 1.1.16: move, not copy - Windows lets a loaded dll be renamed, not overwritten (a PowerShell that ran Db-Query holds it)
        $ob = Join-Path $od 'Oracle.ManagedDataAccess.dll'; try { Move-Item -LiteralPath $dst -Destination $ob -Force } catch { Copy-Item -LiteralPath $dst -Destination $ob -Force }
        Write-Output "Replacing driver $ov (kept in local\drivers\$(Split-Path $od -Leaf)\) with the dependency-free $pin build."
    }
    $nup = Join-Path $dd 'oracle.manageddataaccess.nupkg'
    if ($env:CEBS_TEST_ROOT -and $env:CEBS_TEST_NUPKG) { Copy-Item -LiteralPath $env:CEBS_TEST_NUPKG -Destination $nup -Force }
    else {
        Write-Output "Downloading Oracle.ManagedDataAccess $pin (ODP.NET Managed, Oracle Free Use Terms) from nuget.org..."
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        try { Invoke-WebRequest -UseBasicParsing -Uri ("https://www.nuget.org/api/v2/package/Oracle.ManagedDataAccess/$pin") -OutFile $nup }
        catch { Write-Output "NOT INSTALLED: download failed ($($_.Exception.Message -replace '\s+', ' ')). Proxy / no network? Stuck: $contact."; exit 1 }
    }
    $x = Join-Path $dd 'pkg'; if (Test-Path -LiteralPath $x) { Remove-Item -LiteralPath $x -Recurse -Force }
    Expand-ZipTo $nup $x
    # .NET Framework build only (Windows PowerShell 5.1): lib\net4* - never netstandard / netcore
    $dll = Get-ChildItem -LiteralPath (Join-Path $x 'lib') -Recurse -Filter 'Oracle.ManagedDataAccess.dll' | Where-Object { $_.Directory.Name -match '^net4\d*$' } | Sort-Object { $_.Directory.Name } -Descending | Select-Object -First 1
    if (-not $dll) { Remove-Item -LiteralPath $x -Recurse -Force; Remove-Item -LiteralPath $nup -Force; Write-Output "NOT INSTALLED: no lib\net4x Oracle.ManagedDataAccess.dll in package $pin. Stuck: $contact."; exit 1 }
    $deps = @(); $ns = @(Get-ChildItem -LiteralPath $x -Filter '*.nuspec' -File)
    if ($ns.Count) { $deps = @([regex]::Matches([System.IO.File]::ReadAllText($ns[0].FullName), '<dependency\s+id="([^"]+)"') | ForEach-Object { $_.Groups[1].Value }) }
    try { Copy-Item -LiteralPath $dll.FullName -Destination $dst -Force }
    catch { Remove-Item -LiteralPath $x -Recurse -Force; Remove-Item -LiteralPath $nup -Force; Write-Output "NOT INSTALLED: local\drivers\Oracle.ManagedDataAccess.dll is in use (a PowerShell window that ran Db-Query has it loaded) - close those windows and run tools\Db-Query.ps1 -InstallDriver again. Stuck: $contact."; exit 1 }
    try { Unblock-File -LiteralPath $dst -ErrorAction SilentlyContinue } catch { }
    Write-TextFile $mf ("$pin $($dll.Directory.Name)")
    Remove-Item -LiteralPath $x -Recurse -Force; Remove-Item -LiteralPath $nup -Force
    Write-Output "Driver installed: local\drivers\Oracle.ManagedDataAccess.dll ($pin, $($dll.Directory.Name))."
    if ($deps.Count) { Write-Output "WARNING: package $pin depends on $($deps -join ', ') - Windows PowerShell 5.1 lacks them (type-load errors). Use dbDriverVersion 19.18.0." }
    exit 0
}
if ($Diagnose) {
    # read-only: what PowerShell / .NET is this, which driver would load, and why it does not
    Write-Output ("PowerShell: {0} {1} ({2}-bit), CLR {3}, OS {4}" -f $PSVersionTable.PSEdition, $PSVersionTable.PSVersion, $(if ([Environment]::Is64BitProcess) { 64 } else { 32 }), [Environment]::Version, [Environment]::OSVersion.VersionString)
    try { $fx = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\NET Framework Setup\NDP\v4\Full' -ErrorAction Stop).Release; Write-Output ".NET Framework 4.x release key: $fx (528040+ = 4.8)" } catch { Write-Output '.NET Framework 4.x release key: n/a' }
    Write-Output "Pinned driver build: $pin (config dbDriverVersion)"
    $d = Find-OracleDriver
    if (-not $d) { Write-Output 'DIAG: driver NOT found - run tools\Db-Query.ps1 -InstallDriver.'; exit 3 }
    $i = Get-DriverInfo $d
    Write-Output ("Driver: {0}`n  file version {1}, assembly version {2}, installed as: {3}, Zone.Identifier (downloaded-file block): {4}" -f (Get-RelKit $d), $i.file, $i.asm, $(if ($i.tfm) { $i.tfm } else { 'unknown (not installed by -InstallDriver)' }), $(if ($i.blocked) { 'YES - run .\tools\Db-Query.ps1 -InstallDriver' } else { 'no' }))
    if ($PSVersionTable.PSEdition -eq 'Core') { Write-Output 'DIAG: this is PowerShell 7 (.NET Core); the kit runs Db-Query in Windows PowerShell 5.1 (powershell.exe).'; exit 3 }
    if ($env:CEBS_TEST_ROOT -and $env:CEBS_TEST_DB_MOCK) { Write-Output 'DIAG: mock (tests) - load skipped.'; exit 0 }
    try {
        $a = [Reflection.Assembly]::LoadFrom($d)
        $tf = @($a.GetCustomAttributes($false) | Where-Object { $_.GetType().Name -eq 'TargetFrameworkAttribute' } | ForEach-Object { $_.FrameworkName })
        Write-Output "  target framework: $(if ($tf.Count) { $tf[0] } else { 'n/a (net40 build)' })"
        $n = @($a.GetTypes()).Count
        $null = $a.GetType('Oracle.ManagedDataAccess.Client.OracleConnection', $true)
        Write-Output "DIAG: OK - driver loads ($n types, OracleConnection present)."; exit 0
    } catch {
        Write-Output ("DIAG: load FAILED: " + ($_.Exception.Message -replace '\s+', ' '))
        foreach ($l in @(Get-LoaderErrors $_.Exception)) { Write-Output "  LoaderException: $l" }
        Write-Output "  Fix: tools\Db-Query.ps1 -InstallDriver (dependency-free $pin build for PowerShell 5.1)."
        exit 1
    }
}
if ($Check) {
    $d = Find-OracleDriver; $mock = ($env:CEBS_TEST_ROOT -and $env:CEBS_TEST_DB_MOCK)
    Write-Output ('Driver: ' + $(if ($d) { 'found' } elseif ($mock) { 'mock (tests)' } else { 'NOT found - run tools\Db-Query.ps1 -InstallDriver (or set config dbDriverPath)' }))
    try { $st = Read-DbCredStore } catch { Write-Output $_.Exception.Message; exit 3 }
    $sn = Get-SecretStoreNote (Get-DbCredFile); if ($sn) { Write-Output $sn }
    foreach ($e in $script:DbEnvNames) { $c = Get-DbCreds $e; if (@($c._failed).Count) { Write-Output ("{0}: DECRYPT FAILED ({1}) - leftover store not readable by this Windows user; get an updated config.json from Marshal Packard with environments.{0}.db set" -f $e, (@($c._failed) -join ', ')); continue }; $pf = $(if ($c.dbConnect) { ' (form: ' + (ConvertTo-OracleDataSource $c.dbConnect).kind + ')' } else { '' }); $have = @(@('dbConnect', 'dbUser', 'dbPassword') | Where-Object { $c[$_] }); Write-Output ("{0}: {1}" -f $e, $(if ($have.Count -eq 3) { ('connection saved' + $pf) } elseif ($have.Count) { 'partly saved - get an updated config.json from Marshal Packard with environments.' + $e + '.db complete' } else { 'not set - get an updated config.json from Marshal Packard with environments.' + $e + '.db set' })) }
    exit 0
}
if (-not $Env) { Write-Output 'Db-Query: -Env L1..L6 is required (never Prod).'; exit 2 }
if ($SqlFile) { if (-not (Test-Path -LiteralPath $SqlFile)) { Write-Output "SQL file not found: $SqlFile"; exit 2 }; $Sql = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $SqlFile).ProviderPath) }
if ($RuleName -and -not $Sql -and -not $SqlFile) {
    # 1.1.46: one batched rule lookup, latest version only unless -AllVersions
    $names = New-Object System.Collections.Generic.List[string]
    foreach ($rn0 in @($RuleName)) { foreach ($rn1 in ([string]$rn0 -split '[,;\s]+')) { $t = $rn1.Trim(); if ($t -and -not $names.Contains($t)) { $names.Add($t) } } }
    foreach ($n in $names) { if ($n -notmatch '^[A-Za-z0-9_.@:!-]+$') { Write-Output "Db-Query: -RuleName '$n' is not a rule name (letters, digits, _ . @ : ! -)."; exit 2 } }
    if ($names.Count -gt 1000) { Write-Output 'Db-Query: -RuleName takes at most 1000 names per call (Oracle IN-list limit). Split the list.'; exit 2 }
    foreach ($pv in @(@('RuleType', $RuleType), @('AppliesTo', $AppliesTo), @('RuleSet', $RuleSet))) { if ($pv[1] -and $pv[1] -notmatch '^[A-Za-z0-9_.@-]+$') { Write-Output "Db-Query: -$($pv[0]) '$($pv[1])' is not a valid name."; exit 2 } }
    $view = [string]$cfgD.ruleLookupView; if (-not $view) { $view = 'pr4_rule_vw' }
    $isDe = ($RuleType -match '^(?i)Rule-Declare-Expressions?$')
    if ($isDe) { $RuleType = 'Rule-Declare-Expressions' }
    $conds = @()
    if ($Like) {
        $terms = @(foreach ($n in $names) { $p = '%' + ($n.ToUpperInvariant().TrimStart('.') -replace '_', '~_') + '%'; "upper(pyrulename) like '$p' escape '~' or upper(pxinsname) like '$p' escape '~'" })
        $conds += '(' + ($terms -join ' or ') + ')'
    } else {
        $vals = New-Object System.Collections.Generic.List[string]
        foreach ($n in $names) { $u = (ConvertTo-SqlLit $n.ToUpperInvariant()); if (-not $vals.Contains("'$u'")) { $vals.Add("'$u'") }; if ($isDe) { $alt = $(if ($u.StartsWith('.')) { $u.TrimStart('.') } else { '.' + $u }); if (-not $vals.Contains("'$alt'")) { $vals.Add("'$alt'") } } }
        $conds += "upper(pyrulename) in (" + ($vals -join ', ') + ")"
    }
    if ($RuleType) { $conds += "pxobjclass = '$(ConvertTo-SqlLit $RuleType)'" } else { $conds += "pxobjclass like 'Rule-%'" }
    if ($AppliesTo) { $conds += "upper(pyclassname) = '$(ConvertTo-SqlLit $AppliesTo.ToUpperInvariant())'" }
    if ($RuleSet) { $conds += "upper(pyruleset) = '$(ConvertTo-SqlLit $RuleSet.ToUpperInvariant())'" }
    $Sql = Get-RuleLookupSql -View $view -Where ($conds -join ' and ') -AllVersions:$AllVersions
    Write-Output ("RULE LOOKUP (" + $(if ($AllVersions) { 'all versions' } else { 'latest version only' }) + ", $($names.Count) name(s), one query): $Sql")
}
$ro = Test-ReadOnlySql $Sql
if (-not $ro.ok) { Write-Output "REFUSED (read-only): $($ro.why). Db-Query runs one SELECT / WITH / EXPLAIN PLAN FOR / DESCRIBE only."; exit 4 }

# ---- connection (never printed)
if ($Reset -and -not $ConfirmReset) { Write-Output "REFUSED: -Reset deletes the saved $Env DB connection. Only the user resets it, in their own terminal: tools\Db-Query.ps1 -Env $Env -Reset -ConfirmReset (a copy stays in local\secrets\db.json.bak1). Agents never run it."; exit 2 }
try {
    if ($Reset) { Clear-DbCreds $Env; Write-Output "Saved DB connection for $Env cleared (previous store kept as local\secrets\db.json.bak1). Get an updated config.json from Marshal Packard with environments.$Env.db set." }
    $cr = Get-DbCreds $Env
} catch { Write-Output $_.Exception.Message; exit 3 }
if (@($cr._failed).Count) { Write-Output "DECRYPT FAILED: leftover $Env DB connection ($(@($cr._failed) -join ', ')) in local\secrets\db.json cannot be decrypted by this Windows user. Get an updated config.json from Marshal Packard with environments.$Env.db set instead (password, and connect/user if they are not already defaulted)."; exit 3 }
$miss = @(@('dbConnect', 'dbUser', 'dbPassword') | Where-Object { -not $cr[$_] })
if ($miss.Count) {
    $need = ($miss -join ', ')
    Write-Output "BLOCKED: no DB connection for $Env (missing $need). Get an updated config.json from Marshal Packard with environments.$Env.db set (password at least; connect and user are kit defaults for L1/L3/L4/L6). DB credentials: $contact."
    exit 3
}
# 1.1.16: normalise the connect string (ODP.NET Data Source); LDAP URLs are resolved read-only to the TNS descriptor
$pc = ConvertTo-OracleDataSource $cr.dbConnect
if (-not $pc.ok) { Write-Output "BLOCKED: the $Env connect string is not in an accepted form (detected: $($pc.kind); $($pc.why)). Accepted: $script:DbConnectForms. Fix config.json environments.$Env.db.dbConnect."; exit 3 }
$script:dsVal = ''
if ($pc.ldap) {
    $desc = $null
    try { $desc = Resolve-OracleLdap $pc.ldap } catch { Write-Output ("BLOCKED: LDAP lookup for the $Env service failed (directory $($pc.ldap.host):$($pc.ldap.port), base $($pc.ldap.base)): " + (Hide-Secrets ($_.Exception.Message -replace '\s+', ' ')) + ". Check the directory host / service in SQL Developer, or paste the TNS descriptor instead (-Reset -ConfirmReset)."); exit 3 }
    if ($null -eq $desc) {
        # fallback: ODP.NET's own LDAP naming through ldap.ora / sqlnet.ora in a private TNS_ADMIN
        $ta = Ensure-Dir (Join-Kit 'local\.cache\tns-ldap'); $dc = (@($pc.ldap.base -split ',') | Where-Object { $_ -notmatch '^(?i)cn=OracleContext$' }) -join ','
        Write-TextFile (Join-Path $ta 'ldap.ora') ("DIRECTORY_SERVERS=($($pc.ldap.host):$($pc.ldap.port))`r`nDIRECTORY_SERVER_TYPE=OID`r`n" + $(if ($dc) { "DEFAULT_ADMIN_CONTEXT=`"$dc`"`r`n" } else { "DEFAULT_ADMIN_CONTEXT=`"`"`r`n" }))
        Write-TextFile (Join-Path $ta 'sqlnet.ora') "NAMES.DIRECTORY_PATH=(LDAP)`r`n"
        $env:TNS_ADMIN = $ta; $pc.ds = $pc.ldap.service
        Write-Output "NOTE: System.DirectoryServices.Protocols not available - using ODP.NET LDAP naming (TNS_ADMIN=local\.cache\tns-ldap); never-Prod checks the service name only."
    } else {
        $tg = Get-DescriptorTargets $desc; $pc.ds = $desc; $pc.hosts = $tg.hosts; $pc.services = @($tg.services + $pc.services | Select-Object -Unique)
    }
}
$script:dsVal = $pc.ds
if ($env:CEBS_TEST_ROOT -and $env:CEBS_TEST_DS_LOG) { [System.IO.File]::WriteAllText($env:CEBS_TEST_DS_LOG, "kind=$($pc.kind)`nds=$($pc.ds)`nhosts=$($pc.hosts -join ',')`nservices=$($pc.services -join ',')") }
# never Prod: the DATABASE host / service (resolved descriptor; never the LDAP directory host) against prodHostPatterns
$cfg = Get-KitConfig
foreach ($hh in @(@($pc.hosts) + @($pc.services))) { foreach ($p in @($cfg.prodHostPatterns)) { if ($p -and $hh -and $hh -match ('(?i)(^|[^a-z])' + [regex]::Escape([string]$p) + '([^a-z]|$)')) { Write-Output "REFUSED: the saved $Env connection looks like PRODUCTION (matches prodHostPatterns). Fix it with -Reset; questions: $contact."; exit 5 } } }

function Hide-Db([string]$t) { $t = Hide-Secrets $t; foreach ($v in @($cr.dbPassword, $cr.dbUser, $cr.dbConnect, $script:dsVal)) { if ($v -and $v.Length -ge 3) { $t = $t.Replace($v, '***') } }; return $t }
$log = @()   # statements sent to the session (tests check the read-only order)
$cols = @(); $rows = New-Object System.Collections.Generic.List[object]; $capped = $false
$mock = ($env:CEBS_TEST_ROOT -and $env:CEBS_TEST_DB_MOCK)
$run = @{ sql = ''; pre = ''; binds = @() }
if ($ro.kind -eq 'describe') {
    $own = ''; $tab = $ro.sql; if ($tab -match '^(.+)\.(.+)$') { $own = $Matches[1]; $tab = $Matches[2] }
    $run.sql = 'select owner, column_name, data_type, data_length, nullable from all_tab_columns where table_name = upper(:t) and (:o is null or owner = upper(:o)) order by owner, column_id'
    $run.binds = @(@('t', $tab), @('o', $own))
} elseif ($ro.kind -eq 'explain') {
    $run.sql = "select plan_table_output from table(dbms_xplan.display('PLAN_TABLE', 'cebskit', 'TYPICAL'))"
    $run.pre = "explain plan set statement_id = 'cebskit' for " + $ro.sql
} else { $run.sql = $ro.sql }
$readOnly = ($ro.kind -ne 'explain')
# 1.1.46 row cap: 20 rows by default for a search; explicit -MaxRows wins (0 = no cap); queries that limit themselves,
#   aggregates, DESCRIBE and EXPLAIN keep a 5000-row safety cap.
$capKind = 'explicit'
if ($maxRowsGiven) {
    if ($MaxRows -le 0) { $MaxRows = [int]::MaxValue; $capKind = 'none' } else { $MaxRows = [Math]::Min($MaxRows, 100000) }
} elseif ($ro.kind -ne 'select' -or (Test-SqlSelfLimited $ro.sql)) { $MaxRows = 5000; $capKind = 'safety' }
else { $MaxRows = 20; $capKind = 'default' }

try {
    if ($mock) {
        if ($readOnly) { $log += 'SET TRANSACTION READ ONLY' }
        if ($run.pre) { $log += $run.pre }
        $log += $run.sql
        $m = [System.IO.File]::ReadAllText($env:CEBS_TEST_DB_MOCK) | ConvertFrom-Json
        if ($m.PSObject.Properties['error'] -and [string]$m.error -eq 'LOADER') { throw (New-Object System.Reflection.ReflectionTypeLoadException(@([type]$null), @([Exception](New-Object System.IO.FileNotFoundException("Could not load file or assembly 'System.Text.Json, Version=10.0.0.9, Culture=neutral, PublicKeyToken=cc7b13ffcd2ddd51' or one of its dependencies."))))) }
        if ($m.PSObject.Properties['error']) { throw [string]$m.error }
        $cols = @($m.columns)
        foreach ($r in @($m.rows)) { if ($rows.Count -ge $MaxRows) { $capped = $true; break }; $rows.Add(@($r)) }
        $log += 'ROLLBACK'
    } else {
        $dll = Find-OracleDriver
        if (-not $dll) { Write-Output "BLOCKED: Oracle driver not found. Run tools\Db-Query.ps1 -InstallDriver once (or set config dbDriverPath). Stuck: $contact."; exit 3 }
        if ($PSVersionTable.PSEdition -eq 'Core') { Write-Output "BLOCKED: Db-Query runs in Windows PowerShell 5.1 (powershell.exe), not PowerShell $($PSVersionTable.PSVersion) - the ODP.NET Managed (.NET Framework) driver does not load in .NET Core. Run it with .\tools\Db-Query.ps1 ..."; exit 3 }
        try { Unblock-File -LiteralPath $dll -ErrorAction SilentlyContinue } catch { }
        Add-Type -Path $dll
        $b = New-Object Oracle.ManagedDataAccess.Client.OracleConnectionStringBuilder
        $b['Data Source'] = $pc.ds; $b['User Id'] = $cr.dbUser; $b['Password'] = $cr.dbPassword; $b['Connection Timeout'] = 15; $b['Pooling'] = $false
        $cn = New-Object Oracle.ManagedDataAccess.Client.OracleConnection($b.ConnectionString)
        $b = $null
        try {
            $cn.Open()
            $tx = $cn.BeginTransaction()
            function NewCmd([string]$q) { $c = $cn.CreateCommand(); $c.Transaction = $tx; $c.CommandText = $q; $c.CommandTimeout = $TimeoutSec; $c.BindByName = $true; return $c }
            if ($readOnly) { [void](NewCmd 'SET TRANSACTION READ ONLY').ExecuteNonQuery(); $log += 'SET TRANSACTION READ ONLY' }
            if ($run.pre) { [void](NewCmd $run.pre).ExecuteNonQuery(); $log += $run.pre }
            $cmd = NewCmd $run.sql
            foreach ($bv in @($run.binds)) { if ($bv) { [void]$cmd.Parameters.Add($bv[0], [string]$bv[1]) } }
            $rd = $cmd.ExecuteReader(); $log += $run.sql
            for ($i = 0; $i -lt $rd.FieldCount; $i++) { $cols += $rd.GetName($i) }
            while ($rd.Read()) {
                if ($rows.Count -ge $MaxRows) { $capped = $true; break }
                $v = @(); for ($i = 0; $i -lt $rd.FieldCount; $i++) { $v += $(if ($rd.IsDBNull($i)) { '' } else { [string]$rd.GetValue($i) }) }
                $rows.Add($v)
            }
            $rd.Dispose()
        } finally { try { if ($tx) { $tx.Rollback(); $log += 'ROLLBACK' } } catch { }; $cn.Dispose() }
    }
} catch {
    Write-Output ("DB ERROR ($Env): " + (Hide-Db ($_.Exception.Message -replace '\s+', ' ')))
    $le = @(Get-LoaderErrors $_.Exception)
    if ($le.Count) {
        Write-Output '  LoaderExceptions (the driver needs assemblies this PowerShell does not have):'
        foreach ($l in $le) { Write-Output ('    ' + (Hide-Db $l)) }
        Write-Output '  Fix: tools\Db-Query.ps1 -InstallDriver (replaces it with the dependency-free 19.18.0 build), then -Diagnose.'
    }
    exit 1
}
if ($env:CEBS_TEST_ROOT -and $env:CEBS_TEST_DB_LOG) { [System.IO.File]::WriteAllText($env:CEBS_TEST_DB_LOG, ($log -join "`n")) }

# ---- output
Write-Output ("DB $Env (read-only) $($ro.kind): $($rows.Count) row(s)" + $(if ($capped -and $capKind -eq 'default') { " (default search cap $MaxRows)" } elseif ($capped) { " (capped at -MaxRows $MaxRows; narrow the WHERE or raise -MaxRows)" } else { '' }) + '.')
if ($capped -and $capKind -eq 'default') { Write-Output "NOTICE: $MaxRows+ rows: narrow the search (exact pyRuleName / pyClassName, ruleset, latest version only) rather than raising the limit. Pass -MaxRows N (0 = no cap) only when the full list is genuinely needed." }
$w = @(); for ($i = 0; $i -lt $cols.Count; $i++) { $mx = [string]$cols[$i]; $w += [Math]::Min(40, [Math]::Max($mx.Length, (@($rows | ForEach-Object { ([string]$_[$i]).Length }) + 0 | Measure-Object -Maximum).Maximum)) }
function Cell([string]$s, [int]$n) { $s = ($s -replace '[\r\n\t]+', ' '); if ($s.Length -gt $n) { $s = $s.Substring(0, [Math]::Max(1, $n - 1)) + '~' }; return $s.PadRight($n) }
if ($cols.Count -and $Tsv) {
    function TCell([string]$s) { return ($s -replace '[\r\n\t]+', ' ') }
    Write-Output (Hide-Db ((@($cols | ForEach-Object { TCell ([string]$_) })) -join "`t"))
    foreach ($r in $rows) { Write-Output (Hide-Db ((@($r | ForEach-Object { TCell ([string]$_) })) -join "`t")) }
} elseif ($cols.Count) {
    Write-Output (Hide-Db ((@(for ($i = 0; $i -lt $cols.Count; $i++) { Cell $cols[$i] $w[$i] }) -join ' | ').TrimEnd()))
    Write-Output ((@(for ($i = 0; $i -lt $cols.Count; $i++) { '-' * $w[$i] }) -join '-+-'))
    foreach ($r in $rows) { Write-Output (Hide-Db ((@(for ($i = 0; $i -lt $cols.Count; $i++) { Cell ([string]$r[$i]) $w[$i] }) -join ' | ').TrimEnd())) }
}
if ($Item) {
    if ($Csv) {
        $dir = Get-ItemSubDir $Item 'test-data'; $dir = Join-Path $dir 'db'; Ensure-Dir $dir
        $f = Join-Path $dir ("$Env-" + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.csv')
        $sb = New-Object System.Text.StringBuilder
        function Q([string]$s) { return '"' + ($s -replace '"', '""') + '"' }
        [void]$sb.AppendLine((@($cols | ForEach-Object { Q $_ }) -join ','))
        foreach ($r in $rows) { [void]$sb.AppendLine((@($r | ForEach-Object { Q (Hide-Db ([string]$_)) }) -join ',')) }
        Write-TextFile $f $sb.ToString(); Write-Output "Saved: $(Get-RelKit $f)"
    }
    $short = ($ro.sql -replace '\s+', ' '); if ($short.Length -gt 200) { $short = $short.Substring(0, 200) + '...' }
    Add-ItemJournal $Item $Agent 'db' (Hide-Db "DB $Env $($ro.kind), $($rows.Count) row(s): $short")
}
exit 0
