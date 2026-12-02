# Manual steps - <ID>

Save in `ManualSteps/` as `<ID>_ManualSteps.md`. Needed when the item's decision "Manual steps needed" is yes.
No credentials, tokens or personal data in this document.

| # | Environment | When (before/after deploy) | Step | Who (role) | Verify | Rollback |
|---|---|---|---|---|---|---|
| 1 | <L6 / L7> | <after deploy> | <e.g. update data type / DSS / job scheduler setting - name it exactly> | <role> | <how to check it worked> | <how to undo> |

Notes:
- Enabling job schedulers or queue processors needs the user's explicit OK.
- Ruleset version: <RuleSet:01-02-03>
