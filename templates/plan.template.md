# Plan - <ID>
Planning is finished here, before the Dev stage. `.\tools\Pipeline.ps1 Check -Stage plan` and `Start -Stage build` refuse the
Dev stage until every section below has real content (no <placeholders>, TODO or TBD) - flow rule `dev-ready`.

## Scope
<what changes for the user, behind which feature toggle (reuse the parent feature's toggle; do not create a story toggle); what is out of scope>

## Rules
<every rule, one per line, as in dev\rule-list.txt: Class|RuleName|RuleClass|RuleSet:version>

## Changes per rule
<one entry per rule in rule-list.txt, naming the rule: the exact change - field, value, condition, step - verbatim from the spec>

## Task split
<T1: rules, owner, depends; T2: ... - every task on the board named>

## Acceptance checks
<per task or rule: how to prove it works - read-back in Pega, a test case ID, an export diff>

## Current verified state
<!-- 1.1.16: one line per verified fact - tools\Memory.ps1 Verified -Story <ID> -Text .. -Source .. -Env L3 [-Version ..]
     writes "fact | source | env | version | verified date by agent". -Supersedes "old text" moves a fact to History. -->

## History
<!-- superseded facts and earlier plan material (newest first) -->
