# Cutting a kit release (kit owner)

This is the process for publishing a new Antigravity kit version (for example 1.1.37) so every clone can pull it with `/update-kit`.

## Version bump

1. Choose the next version (usually the next patch: 1.1.36 -> 1.1.37).
2. Set `kitVersion` in `config.example.json` to that value.
3. Update the title version in `README.md` and `CHANGES.md`.
4. Add a `## X.Y.Z` section at the top of `CHANGES.md` (newest first) that describes the change.
5. Add an **Actions for agents** subsection to that entry (template below). Use `None.` when the pull needs no follow-up work.
6. Commit and push to `main`. You deploy the package to users yourself; agents and users then run `/update-kit` or `.\tools\Update-Kit.ps1`.

Do not put secrets in `CHANGES.md`, `config.example.json`, or any other tracked file.

## Standing instructions

Every behavior change in a release must be written into the standing agent instructions (`.agent/rules/00-cebs-orientation.md` and the relevant skills and workflows) as well as `CHANGES.md`. Do not leave a new behavior only in **Actions for agents**. Actions are for one-time or catch-up work on a clone (set a missing field, migrate a file). Lasting rules belong in the orientation rule and in the skills or workflows that apply them.

Kit tools that read the database (1.1.46): look several items up in one batched query (`IN` / `OR` / join, chunks of about 200; helpers `Get-RuleLookupSql` and `Split-IntoChunks` in `tools/_Common.ps1`), never one `Db-Query` per item; default rule lookups to the latest version; pass an explicit `-MaxRows` sized to the request (bulk callers `-MaxRows 0` or a size), because Db-Query's default for a search is 20 rows. Call Db-Query with hashtable splatting (`@{ Env = ..; Sql = .. }`): an array such as `@('-Env', 'L1')` binds positionally in PowerShell 7.

## Actions for agents

After a pull, or when a new conversation starts and the kit version has changed, each agent runs `.\tools\Apply-KitActions.ps1`. That script compares `local\applied-version` (gitignored, per machine) with the current `kitVersion` and prints every **Actions for agents** item for each version in between, in order. If the stamp is missing, catch-up starts at 1.1.33 (the oldest release that has actions). The agent carries out every pending version in order, gives the dev one combined summary, and records the current version with `.\tools\Apply-KitActions.ps1 -MarkApplied`.

Write steps that are **concrete and idempotent** (safe to run again). The agent will not skip a release that has already been recorded. Anything irreversible, or anything that touches credentials, must tell the agent to **ask the dev first**. The agent never puts secrets in chat.

### Template

```markdown
## X.Y.Z

- <What changed, in one or more bullets. User-facing and agent-facing notes.>

### Actions for agents

1. <A concrete, idempotent step the agent must do after pulling this version.>
2. Ask the dev to <enter a new password or token into the named config.json field>. Do not ask for the secret in chat and never echo it.
```

When the pull needs no follow-up:

```markdown
### Actions for agents

None.
```

### Example (credentials updated)

If you rotated a shared expectation, or a new feature needs a token that some clones may not have:

```markdown
### Actions for agents

1. Credentials updated: `versionOne.token` was rotated. Ask the dev to paste the new personal token into `config.json` `versionOne.token` (create it in V1 > avatar > Applications). Do not ask for the token in chat and never echo it. Then run `.\tools\V1.ps1 Test-Auth` to confirm (the tool reads the token itself).
```

Other typical steps:

- Re-read `config/environments.json` (shared URLs changed; never edit that file locally).
- Run `.\Setup-Workspace.ps1` (safe to re-run; it never creates `config.json`; it also refreshes `local\daily-kit-update.automation.md` and reports whether the daily automation exists).
- Ask the dev to run `.\tools\Db-Query.ps1 -InstallDriver` if the Oracle driver must be reinstalled.
- If a credential or `config.json` field changed, tell the dev to get an updated config.json from Marshal Packard, naming the field (the agent never contacts Marshal, and never types or echoes the value).

Do not list ordinary "recontextualize / re-read the orientation rule" work. `/update-kit` already has the agent do that when it prints `AGENT: RECONTEXTUALIZE`.

## Team scope of work

The kit repository is private (FedEx GitHub), but write as if it were public. Team-level instructions live in `team/<CODE>/SCOPE.md` (start a new team from `templates/team-scope.template.md`). That file must be self-contained: write the actual announcements, regression defect list entries, focus items, and short neutral instructions in the file, because developers may not set up a SharePoint sync. SharePoint links are optional references only. The agent works from SCOPE.md alone when no sync is configured and does not block work waiting for sync. Put only IDs, short neutral titles, priority, owner, short neutral instructions, and optional links in that file. Never put customer data, account numbers, or internal investigation detail in the repo.

A kit owner, a team lead, or a developer (through the agent) can update the team's SCOPE.md and push it. When a dev asks to add, change, or remove an item, the agent shows the exact entry, gets the dev's OK, then runs `.\tools\Update-TeamScope.ps1` (edits only `team/<the clone's team>/SCOPE.md`; another team requires `-Team` and `-Confirm`). The script must keep the template structure, add date and git user.name to new entries, run a public-repo safety check on the diff (block secrets, connection strings, hostnames/IPs/ports, customer data, and long logs), commit only that path (never `config.json` or `local/`), pull --rebase, and push to main with the dev's git credentials. If the push is rejected, it pushes `scope/<CODE>-<date>` and prints a compare URL for a PR. Agents read only `team/<the clone's config team code>/SCOPE.md` and ignore every other folder under `team/`.

The public URL of the shared Enterprise Case Documents library (the TOP-LEVEL Documents library of the Enterprise Case SharePoint site, used by all teams) lives in `config/enterprise-case-documents.md`: `https://myfedex.sharepoint.com/sites/EnterpriseCase/Shared%20Documents` (library root). Do not invent or change the URL without the kit owner. Sync of that library is optional. Devs who set it up Sync the Documents library at the top level, not a team folder or subfolder. The local OneDrive path is stored in untracked `local/enterprise-case-documents-sync.json` (older `local/team-sync.json` files are still read). A team SCOPE.md file may point at an optional subfolder or file inside that already-synced library.

## Team story log and PPM docs

`team/<CODE>/STORIES.md` is the public story log (stories grouped by release month, one row per story or defect; written only by `tools/Update-StoryLog.ps1`, normally through `tools/File-PpmDocs.ps1`). It follows the same public-repo rule as SCOPE.md: IDs, short neutral titles, initials, PI and release month only. PPM documents themselves are never committed; they go in the dev's team SharePoint folder (`local/team-ppm-folder.json`, `tools/Show-TeamPpmFolder.ps1`). Since 1.1.45 filing is automatic and part of done: `tools/Pipeline.ps1` (through `tools/_PpmAuto.ps1`), `tools/Invoke-PpmFiling.ps1 -All` (Kit-Health, daily run) call `File-PpmDocs.ps1 -Auto`; per-item state lives in `<item>/ppm-filing.json` (local, under `work/`, never committed). `PPM FILING due` blocks Signoff / Merged the same way `RELEASE ROW due` is reported. `tools/_RepoPublish.ps1` holds the shared safety check and push / pull-request fallback used by `Update-TeamScope.ps1` and `Update-StoryLog.ps1`.
