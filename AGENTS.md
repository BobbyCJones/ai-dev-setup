# AGENTS.md

Guidance for AI coding agents (Claude Code, Codex, Cursor) working in this repository.

## What This Repo Is

A Windows developer-environment toolkit. It installs a CLI toolchain with mise, wires shell activation, and deploys global agent instructions. It contains scripts and docs only: no build, test, or lint commands.

User-facing setup lives in [README.md](README.md). This file covers maintenance.

## Layout

| Path | Purpose |
|---|---|
| `README.md` | Setup entry point, tool list, ownership boundaries |
| `mise-setup.md` | Step-by-step setup and verification |
| `project-setup.md` | Per-project `mise.toml`, `.envrc`, and agent file guidance |
| `install-dev-tools.ps1` | Idempotent installer (`-Yes`, `-InstallAgentTemplates`) |
| `install-dev-tools.bat` | Double-click wrapper; always passes `-InstallAgentTemplates` |
| `mise.toml` | Tool manifest; also installed as `~/.config/mise/conf.d/ai-dev-setup-tools.toml` |
| `managed-config/powershell/`, `managed-config/bash/` | Shell snippets that profiles source from this repo |
| `managed-config/claude/skills/` | Skills copied to `~/.claude/skills/` |
| `managed-config/claude/settings-permissions.json` | Allow, deny, and env rules merged into `~/.claude/settings.json` |
| `agent-tools-claude.md` | Source for the managed block in `~/.claude/CLAUDE.md` |
| `agent-tools.md` | Source for the managed block in `~/.codex/AGENTS.md` |
| `agent-runtime-test.md` | Prompt an agent runs to verify tools and instruction files |

## Installer Flow

1. Install mise via winget if missing.
2. Set `MISE_DATA_DIR` to `.mise` beside this repo (`C:\GitHub\.mise`), because endpoint protection blocks binaries under `%LOCALAPPDATA%\mise`. Copy `mise.toml` to `conf.d` as the global fragment, run `mise install` here, and put the mise shims on the User `PATH`.
3. Run every tool once. Warn about tools mise did not activate or that endpoint protection blocks.
4. Set delta-related git config keys only when unset.
5. Install `PSReadLine` and `Terminal-Icons`.
6. Write one include block to each PowerShell profile and `~/.bashrc` that sources the snippet from this repo. Endpoint protection blocks scripts copied under the home directory, and it allows them under `C:\GitHub`. Moving the repo breaks the include blocks until the installer runs again.
7. With `-InstallAgentTemplates`: update the managed blocks in the two global agent files. Add missing permission rules and env keys to `~/.claude/settings.json`, and back up the file once.
8. Copy `managed-config/claude/skills/*/` to `~/.claude/skills/`.

## Maintenance Rules

- The two `agent-tools*.md` templates share most content. Change shared sections in both; keep Claude-only (MCP, `/ado-ticket`, `/fork-pr`) and Codex-only (inline fork-PR steps) sections in their own file.
- Template changes reach machines only after re-running the installer with `-InstallAgentTemplates`.
- The installer replaces content between its marker comments. Never document edits to text inside a managed block as durable.
- The settings merge only adds rules. When you stop shipping a rule, also delete it from `~/.claude/settings.json` by hand.
- New tools go in `mise.toml`, the installer banner, the README tool table, and an allow rule in `settings-permissions.json` when agents should run them unprompted.
- New skill folders under `managed-config/claude/skills/` deploy automatically.
- Scripts run in Git Bash and PowerShell. WSL is not assumed.
- The bash snippet skips `mise activate` under MSYS because it corrupts `PATH`; shims provide version switching there.
- The PowerShell snippet does nothing in Windows PowerShell 5.1: mise activation needs PowerShell 7, and endpoint protection blocks 5.1's Terminal-Icons copy.
- Run `shellcheck` on any shell script you change.

## Verification

No automated tests exist. After installer or template changes:

1. Run `.\install-dev-tools.ps1 -Yes -InstallAgentTemplates` twice. On the second run, every managed file and block must report `[--]` and the tool check must report no `[??]`.
2. Open a new shell and run `mise list`.
3. Run the check in [agent-runtime-test.md](agent-runtime-test.md) from outside this repo.

## Writing Standards

Defined in the agent templates under "Writing standards". Apply them to every doc here.
