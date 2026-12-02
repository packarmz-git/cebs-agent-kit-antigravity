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
One tool only: `.\tools\Db-Query.ps1 -Env <L1..L6> -Sql "<query>" [-MaxRows 200] [-TimeoutSec 60] [-Item <ID> -Csv]`
- Allowed: one `SELECT` / `WITH` query, `EXPLAIN PLAN FOR <select>`, `DESCRIBE <table>`. Refused: INSERT / UPDATE /
 DELETE / MERGE, any DDL, PL/SQL blocks (BEGIN / DECLARE / WITH FUNCTION), COMMIT / ROLLBACK, GRANT, `FOR UPDATE`, `SELECT INTO`,
 DBMS_ / UTL_ calls, db links (`@`), more than one statement. The session runs `SET TRANSACTION READ ONLY` and always rolls back.
- Never sqlplus / SQLcl / the Oracle driver directly. Prod is refused.
- Defaults: 200 rows, 60 s. Capped output says so: narrow the WHERE (`rownum <= n`, `fetch first n rows only`) rather than raising the cap.
- Confirm the environment with the user when the task does not name it. Results are test data: no customer data in chats or notes.
- Connect strings and the read-only user `CASEEBS_DEV_RO_APP` for L1/L3/L4/L6 are kit defaults. The user fills only `credentials.json` `db.<env>.password` (override connect/user only if theirs differ). `local\secrets\db.json` (DPAPI) is the fallback. Never ask for, read or print a password (including `credentials.json`). `BLOCKED: no DB connection` -> ask the user to fill `credentials.json` `db.<env>.password` (or run `.\tools\Kit-Health.ps1 -Config` and name the `MISSING` lines). **Never run `-Reset`** (an agent reset once wiped the user's saved connection): `-Reset -ConfirmReset`
 is the user's own step in their terminal. `DECRYPT FAILED` / `CRED STORE UNREADABLE` = saved but unreadable - tell the user in one line, change nothing.
 Connect string forms: host:port/service, //host:port/service, jdbc:oracle:thin:@..., a TNS descriptor, or SQL Developer's
 `ldap://<directory>/<service>,cn=OracleContext` (resolved read-only). `BLOCKED: ... not in an accepted form (detected: ..)` -> the user re-enters it. The user has no DB account: contact Marshal Packard (marshal.packard@fedex.com) (never email him yourself).
- `Driver: NOT found` (`Db-Query.ps1 -Check`): the user runs `.\tools\Db-Query.ps1 -InstallDriver` once (downloads the free
 Oracle.ManagedDataAccess from nuget.org into `local\drivers\`), or sets `db.driverPath` in `credentials.json` (or config `dbDriverPath`).
- **The user is the DBA**: a missing grant, table, schema name or a slow query is never a "DBA request" draft. Ask the user
 one yes/no question (e.g. "Does user X have SELECT on PEGADATA.PC_WORK in L3? yes/no") and carry on with the answer. Never end it as BLOCKED.
- Save a result for a work item: `-Item <ID> -Csv` (-> `<item>\test-data\db\`), and the query is journaled.
