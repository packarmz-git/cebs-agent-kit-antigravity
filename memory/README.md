# memory

| Path | Who manages it | Contents |
|---|---|---|
| `TEAM-MEMORY.md` | the repo (shared) | Team-wide rules, fixes and behavior tweaks. Edit via git. Agents read it at the start of a conversation. |
| `shared/`, `archive/`, journals at this folder | this machine (gitignored) | Work-item supporting files written by `.\tools\Memory.ps1` |
| (not here) `GEMINI.md` at the workspace root | this user (gitignored) | Personal persistent memory auto-loaded into every chat |

Never store credentials, personal data, HIPAA, SOX or PCI data here. Personal notes that should not be in the repo go in `GEMINI.md` (see `GEMINI.example.md`).
