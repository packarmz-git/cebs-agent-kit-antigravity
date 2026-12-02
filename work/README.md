# work - work items (local, git-ignored)

One folder per V1 item: `work/<Team>/<PI>/Features|Stories|Defects/<ID>/` (created by `.\tools\V1.ps1 To-WorkItem` / `Memory.ps1 New-WorkItem`).
`<Team>` is the team display name when set (e.g. `Pega Pioneers`), else the V1 team name. Never a top-level `work/<ID>/`:
old flat folders are merged into the nested one by `.\tools\Memory.ps1 Migrate-Work` (and the next To-WorkItem).

| Path | Contents |
|---|---|
| `README.md`, `ac/` | Scope and acceptance criteria (`ac/v1-ac.md` V1 text as Markdown, `ac/v1-ac.html` raw) |
| `ac/files/` | Images and attachments from V1 (`index.md` lists them) |
| `pipeline.md` | Stage state (`.\tools\Pipeline.ps1`) |
| `journal.md`, `notes.md` | Changes and notes |
| `architecture/` | Spec |
| `dev/` | `plan.md`, `tasks.md`, `rule-list.txt` |
| `exports/`, `reviews/` | Rule exports and review reports |
| `test-cases/`, `test-data/` | QA cases, synthetic data |
| `tracers/`, `defects/`, `screenshots/` | Analysis and evidence |

`work/_shared/` holds exports and analysis not tied to an item.
