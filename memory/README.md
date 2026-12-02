# memory

| Path | Who manages it | Contents |
|---|---|---|
| `TEAM-MEMORY.md` | the repo (shared) | Team-wide rules, fixes and behavior tweaks. Edit via git; agents read it at the start of a conversation. |
| `agents/<key>/` | this machine (gitignored) | Per-role lessons and journals (`tools\Memory.ps1`) |
| `shared/` | this machine (gitignored) | Decisions, glossary, sprint journal, locks, inbox, URL registry |
| `archive/` | this machine (gitignored) | Closed sprints |

Never store credentials, personal data, HIPAA, SOX or PCI data here. Personal notes that should not be in the repo go in `GEMINI.md` (see `GEMINI.example.md`).
