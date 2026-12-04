---
name: db-query
description: "Read-only Oracle SQL on the CEBS test databases L1-L6 (Db-Query.ps1): look up case / work / data rows, check a column, explain a query. Never Prod, never writes."
---

## Load this skill cold

This skill is self-contained. In a new conversation, read this file, then the tools and KB docs listed here. Also read `docs/CONTEXT-MAP.md`, `memory/TEAM-MEMORY.md`, and apply `GEMINI.md` if it exists.

**Use when:** Read-only Oracle lookup on a CEBS test database (L1-L6).
**Tools:** `.\tools\Db-Query.ps1`, `.\tools\Gather-DbMap.ps1`
**KB:** KB-22, KB-26, KB-34
**Workflows:** none required.

**Practice:** Read-only Oracle on L1-L6 only (one SELECT / WITH / EXPLAIN / DESCRIBE). Never Prod. The user is the DBA.

# Read-only database queries (L1-L6)
One tool only: `.\tools\Db-Query.ps1 -Env <L1..L6> -Sql "<query>" [-MaxRows N] [-TimeoutSec 60] [-Item <ID> -Csv]`, or for rules
`.\tools\Db-Query.ps1 -Env <L1..L6> -RuleName <name[,name...]> [-RuleType Rule-...] [-AppliesTo <class>] [-RuleSet <rs>] [-Like] [-AllVersions]`
- Allowed: one `SELECT` / `WITH` query, `EXPLAIN PLAN FOR <select>`, `DESCRIBE <table>`. Refused: INSERT / UPDATE /
 DELETE / MERGE, any DDL, PL/SQL blocks (BEGIN / DECLARE / WITH FUNCTION), COMMIT / ROLLBACK, GRANT, `FOR UPDATE`, `SELECT INTO`,
 DBMS_ / UTL_ calls, db links (`@`), more than one statement. The session runs `SET TRANSACTION READ ONLY` and always rolls back.
- Never sqlplus / SQLcl / the Oracle driver directly. Prod is refused.
- Defaults (1.1.46): a search returns at most **20 rows**, 60 s. When the cap is hit the tool prints
 `NOTICE: 20+ rows: narrow the search ...`: refine the query (exact `pyRuleName` / `pyClassName`, class, ruleset, latest version)
 rather than raising the limit. `-MaxRows N` (or `-MaxRows 0` = no cap) only when a full list is genuinely needed - your call,
 no explanation needed. No default cap when the SQL limits itself (`rownum <= n`, `fetch first n rows only`) or is an aggregate
 (`count(*)`, `group by`, `max(...)`); those, DESCRIBE and EXPLAIN keep a 5000-row safety cap.
- Confirm the environment with the user when the task does not name it. Results are test data: no customer data in chats or notes.
- Connect strings and the read-only user `CASEEBS_DEV_RO_APP` for L1/L3/L4/L6 are kit defaults. Only `config.json` `environments.<env>.db.password` is per user (it comes in the config.json from Marshal Packard; connect/user are overridden only if theirs differ). `local\secrets\db.json` (DPAPI) is the fallback. Never ask for, read or print a password (including `config.json`). `BLOCKED: no DB connection` -> tell the user to get an updated config.json from Marshal Packard with `config.json` `environments.<env>.db.password` set (never contact Marshal yourself; or run `.\tools\Kit-Health.ps1 -Config` and name the `MISSING` lines). **Never run `-Reset`** (an agent reset once wiped the user's saved connection): `-Reset -ConfirmReset`
 is the user's own step in their terminal. `DECRYPT FAILED` / `CRED STORE UNREADABLE` = saved but unreadable - tell the user in one line, change nothing.
 Connect string forms: host:port/service, //host:port/service, jdbc:oracle:thin:@..., a TNS descriptor, or SQL Developer's
 `ldap://<directory>/<service>,cn=OracleContext` (resolved read-only). `BLOCKED: ... not in an accepted form (detected: ..)` -> the user re-enters it. The user has no DB account: contact Marshal Packard (marshal.packard@fedex.com) (never email him yourself).
- `Driver: NOT found` (`Db-Query.ps1 -Check`): the user runs `.\tools\Db-Query.ps1 -InstallDriver` once (downloads the free
 Oracle.ManagedDataAccess from nuget.org into `local\drivers\`), or sets `db.driverPath` in `config.json` (or `dbDriverPath`).
- **The user is the DBA**: a missing grant, table, schema name or a slow query is never a "DBA request" draft. Ask the user
 one yes/no question (e.g. "Does user X have SELECT on PEGADATA.PC_WORK in L3? yes/no") and carry on with the answer. Never end it as BLOCKED.
- Save a result for a work item: `-Item <ID> -Csv` (-> `<item>\test-data\db\`), and the query is journaled.

## Rule lookups (1.1.46): latest version only, batched, small result sets

Rule lookups and exports return only the LATEST version of each rule (highest `pyRuleSetVersion` per rule type, class, rule name and ruleset, or the version the app stack resolves). Use judgement to pull older versions or branch copies when the task actually needs them (version comparison, regression hunting, rollback, what is deployed to an env, a branch copy); no justification or asking needed. Prefer exact `pyRuleName` / `pyClassName` (`=` or `IN`) when the name is known; fragment `LIKE` searches are fine. Searches are capped at 20 rows by default; if a search hits the cap, narrow it (exact name, class, ruleset, latest version) rather than raising the limit; raise `-MaxRows` only when a full list is genuinely needed. Look up several rules or rows in one batched query (`IN` list / `OR` / join), never one query per item.

- **Builder (preferred):** `-RuleName` writes the query for you on config `ruleLookupView` (default `pr4_rule_vw`; may be
 `<schema>.pr4_rule_vw`), one call for all names (up to 1000), latest version only unless `-AllVersions`:
 - `.\tools\Db-Query.ps1 -Env L1 -RuleName OverallSLA -RuleType Rule-Declare-Expressions` (a Declare Expression by its target
 property; `OverallSLA` and `.OverallSLA` are both matched)
 - `.\tools\Db-Query.ps1 -Env L1 -RuleName EBSCreateCase,RunAutoAssignQueued -AppliesTo FedEx-EBS-Work` (several rules, one query)
 - `.\tools\Db-Query.ps1 -Env L1 -RuleName SLA -Like -RuleType Rule-Obj-Activity` (fragment search, 20 rows)
 - `.\tools\Db-Query.ps1 -Env L1 -RuleName OverallSLA -RuleType Rule-Declare-Expressions -AllVersions` (version history)
- **Hand-written SQL:** filter on `pxobjclass` + `pyrulename` / `pyclassname` (equality or `IN`) rather than
 `upper(pzinskey) like '%X%'`, and collapse versions. Declare Expressions by property name, latest version:

```sql
select pxobjclass, pyclassname, pyrulename, pxinsname, pyruleset, pyrulesetversion from (
  select pxobjclass, pyclassname, pyrulename, pxinsname, pyruleset, pyrulesetversion,
    row_number() over (partition by pxobjclass, pyclassname, pyrulename, pyruleset order by pyrulesetversion desc) rn
  from pr4_rule_vw
  where pxobjclass = 'Rule-Declare-Expressions' and upper(pyrulename) in ('OVERALLSLA', '.OVERALLSLA'))
where rn = 1 order by pyclassname, pyruleset
```

 Same with `GROUP BY` / `MAX` (one row per rule and ruleset with its latest version):

```sql
select pyclassname, pyrulename, pyruleset, max(pyrulesetversion) latest_version
from pr4_rule_vw
where pxobjclass = 'Rule-Declare-Expressions' and upper(pyrulename) in ('OVERALLSLA', '.OVERALLSLA')
group by pyclassname, pyrulename, pyruleset order by pyclassname, pyruleset
```

 `pyRuleSetVersion` is zero-padded `NN-NN-NN`, so `order by pyrulesetversion desc` / `max()` sort correctly.
- **Several rules or rows:** one query with an `IN` list, `OR` terms or a join (chunks of about 200 names), then match the rows
 back to the names yourself. Never one Db-Query per item.
