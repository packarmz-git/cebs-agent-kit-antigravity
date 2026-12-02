# Setup instructions (Windows)

A numbered, copy-paste guide for a new machine. Use **Windows PowerShell 5.1** (already on Windows; no admin needed).
Paste **one command at a time**. Each command is in its own block. Do not put two commands on one line.

The longer reference (roles, tokens, tools, where to add rules) is in [README.md](../README.md).

## 1. Prerequisites

Install these if they are not already present, then confirm in a new PowerShell window:

- Git for Windows
- Node.js 18 or later (`node` and `npx` on PATH)
- Microsoft Edge
- Antigravity

```powershell
git --version
```

```powershell
node -v
```

You should see a Git version and a Node version (18 or later). Edge and Antigravity have no command-line check; open each once to confirm they are installed.

## 2. Clone the kit

The repo is **public**. No GitHub sign-in is required.

Open PowerShell and go to your Documents folder (or another simple folder that is not OneDrive-synced):

```powershell
cd $HOME\Documents
```

```powershell
git clone https://github.com/packarmz-git/cebs-agent-kit-antigravity.git
```

If a GitHub login window appears from a cached work account, **cancel** it and let the public clone continue.

If the clone fails with `Repository not found`, a saved work credential is probably being sent. Clear it:

```powershell
cmdkey /delete:LegacyGeneric:target=git:https://github.com
```

Then run the `git clone` command again.

## 3. First-run setup

```powershell
cd cebs-agent-kit-antigravity
```

```powershell
powershell -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1
```

This unblocks the scripts, creates `config.json` and the runtime folders, builds the application primers and `docs\kit-index.md`, and checks Node.js. Every step only warns on failure; you can run the script again at any time.

Optional: also register a daily update task (07:00, this Windows user, no admin). Run this instead of, or after, the command above:

```powershell
powershell -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1 -RegisterDailyUpdate
```

Then open `config.json` (created from `config.example.json` if it did not already exist) and fill in any settings you already know, such as host or URL fields. Leave a value blank if you are unsure; the agent will ask for Pega URLs the first time they are needed. **Never put tokens, passwords, or other secrets in `config.json`.** Tokens are set later with `tools\Setup-Tokens.ps1` (or `/setup-tokens`).

## 4. Playwright browser

Antigravity's built-in browser may be disabled, so this kit uses its **own local Playwright MCP server** to drive Microsoft Edge. It opens a separate Edge window. You sign in to Pega there yourself; the agents never type credentials.

From the kit folder (`cebs-agent-kit-antigravity`):

```powershell
.\tools\Enable-PlaywrightMcp.ps1 -Install
```

Restart Antigravity, or refresh the MCP servers: Agent panel `...` menu > **MCP Servers** > **Manage MCP Servers**. Confirm a server named `playwright` is listed and enabled.

If it is not listed, use the fallback: in that same MCP page open **View raw config**, merge in the contents of `playwright\mcp_config.json`, save, and refresh the server list.

To test, start a new conversation and send this prompt:

```
open L1 Dev Studio in the browser and take a snapshot
```

The first time, the agent may ask for the L1 Pega URL (it saves the answer). If Edge shows a sign-in page, sign in yourself and tell the agent to continue.

## 5. Optional personal notes

```powershell
copy GEMINI.example.md GEMINI.md
```

Edit `GEMINI.md` with notes that should stay on this machine only (it is gitignored). Team-wide rules and fixes go in `memory\TEAM-MEMORY.md` in the repo, not here. Do not put secrets in either file.

## 6. Open the folder and start a role

In Antigravity: **File > Open Folder** and choose the `cebs-agent-kit-antigravity` folder you cloned.

Start a **new conversation**. Mention a role rule to activate it, for example `@role-businesslead`. The role keys are:

`@role-businesslead` `@role-qa` `@role-architect` `@role-pegadevlead` `@role-pegadev` `@role-codereview` `@role-defects` `@role-testdata`

Type `/` in the conversation to list workflows (`/run-story`, `/setup-tokens`, `/update-kit`, and others).

## 7. Updating

From the kit folder, pull the latest skills, knowledge base, team memory, and tools (`git pull --ff-only`). Your `config.json`, `GEMINI.md`, `local\`, and work items are gitignored and are not touched:

```powershell
.\tools\Update-Kit.ps1
```

To check whether an update is available, without applying it:

```powershell
.\tools\Update-Kit.ps1 -Check
```

In a conversation you can also run `/update-kit`.

## 8. Troubleshooting

- **`Repository not found` on clone.** The repo is public. Cancel any GitHub login from a cached work account, then run `cmdkey /delete:LegacyGeneric:target=git:https://github.com` and clone again (step 2).
- **`git` or `node` is not recognized.** Finish the installs in step 1 and open a **new** PowerShell window so PATH is updated. Check with `git --version` and `node -v`.
- **Scripts are blocked, or "running scripts is disabled".** From the kit folder run `powershell -ExecutionPolicy Bypass -File .\Setup-Workspace.ps1` again (it unblocks the kit scripts). You can also prefix any kit script with `powershell -ExecutionPolicy Bypass -File`.
- **No `playwright` server in the MCP list.** Re-run `.\tools\Enable-PlaywrightMcp.ps1 -Install`, then restart Antigravity or refresh MCP servers. Fallback: paste `playwright\mcp_config.json` into **View raw config** (step 4). Confirm `node -v` works in the same terminal.
- **`npx` is not found by Antigravity.** Paste `playwright\mcp_config.windows-cmd.json` instead (`cmd /c npx ...`).
- **`Update-Kit.ps1` says this folder is not a git clone.** Clone with git (step 2). An unzipped copy will not receive `git pull` updates.
- **`Update-Kit.ps1` refuses the pull.** You have local changes to tracked files (for example an unpublished edit to `memory\TEAM-MEMORY.md`). Commit or move those changes, then run the update again. The script never stashes or discards your files.
- **Tokens or VersionOne / API access.** In a conversation run `/setup-tokens` (or `.\tools\Setup-Tokens.ps1 -Check`). Never paste a token into the chat.
- **Agents suddenly stop and mention PAUSED.** An empty file named `STOP` in the kit folder pauses every agent. Delete that file to continue.
