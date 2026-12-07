# Dev Environment Setup

Sets up a Windows developer machine with universal CLI tools, safer git defaults, a repo-owned global mise fragment, and repo-managed shell snippets for agent-assisted development. Run once per machine.

## Prerequisites

- Windows 10/11 with [winget](https://learn.microsoft.com/en-us/windows/package-manager/winget/) (App Installer)
- [Claude Code](https://claude.ai/code) installed and authenticated
- [Codex](https://github.com/openai/codex) and/or [Cursor](https://www.cursor.com/) (optional)
- Internet access

> `git` and `curl` are also required but are typically already present. If not, install git with `winget install Git.Git` before continuing.

## Quick Start

**Agent-assisted (recommended):**

```bash
# Claude Code
claude "Read the README.md and set up my dev environment following the instructions"

# Codex
codex "Read the README.md and set up my dev environment following the instructions"
```

For Cursor: open this folder, launch Composer (`Ctrl+I`), and send the same prompt.

**Manual:**

```powershell
.\install-dev-tools.ps1                               # prompts before changing anything
.\install-dev-tools.ps1 -Yes -InstallAgentTemplates   # unattended, includes global agent files
```

`install-dev-tools.bat` runs the installer with `-InstallAgentTemplates`.

See [mise-setup.md](mise-setup.md) for the detailed walkthrough and verification steps.

## Global Machine Setup

What the installer does globally:

1. Installs `mise` if it is not already present.
2. Installs the CLI tools declared in [mise.toml](mise.toml) under `C:\GitHub\.mise` (the User `MISE_DATA_DIR`), where endpoint protection allows them to run, and adds that folder's shims to the User `PATH`. Runs each tool once and warns about any that mise did not activate or that endpoint protection blocks.
3. Installs a repo-owned global mise fragment under `~/.config/mise/conf.d`.
4. Copies managed shell snippets to `%USERPROFILE%\.ai-dev-setup`.
5. Adds one include block to PowerShell profiles and `~/.bashrc` so shell activation works automatically.
6. Sets `delta` git defaults for any keys not already set.
7. Installs the `PSReadLine` and `Terminal-Icons` PowerShell modules.
8. Copies the skills `/fork-pr` and `/ado-ticket` to `~/.claude/skills/`.
9. With `-InstallAgentTemplates`: manages blocks in `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`, and adds allow and deny rules and the `CLAUDE_CODE_USE_POWERSHELL_TOOL` env key to `~/.claude/settings.json`.

After installation, open a new shell and verify:

```bash
mise list
rg --version
delta --version
gh auth status
```

## Project Repo Setup

The machine-level setup gives you the shared toolchain globally. Individual project repos still need their own runtime and environment configuration.

In each project repo:

1. Add a `mise.toml` at the repo root to pin the runtimes that project needs.
2. Run `mise install` in that repo to install the versions declared there.
3. Add a `.envrc` for project-local environment variables, then run `direnv allow`.
4. Commit a `.envrc.example` template and add `.envrc` to `.gitignore`.
5. Optionally add `AGENTS.md` or `CLAUDE.md` for project-specific agent instructions.

Example project `mise.toml`:

```toml
[tools]
node   = "20"
python = "3.12"
```

Example project onboarding flow:

```bash
git clone <repo>
cd <repo>
cp .envrc.example .envrc
# fill in .envrc with real values
direnv allow
mise install
```

See [project-setup.md](project-setup.md) for the fuller per-project template and examples.

## What This Sets Up

| File | Purpose |
|------|---------|
| [mise.toml](mise.toml) | Canonical global tool manifest used by `mise install` in this repo |
| [managed-config/](managed-config) | Repo-owned mise and shell snippets installed under user config directories |
| [mise-setup.md](mise-setup.md) | Machine setup guide and verification steps |
| [project-setup.md](project-setup.md) | What to add to each project repo |
| [agent-tools-claude.md](agent-tools-claude.md) | Claude Code-specific template for global `CLAUDE.md` instructions |
| [agent-tools.md](agent-tools.md) | Codex/generic CLI template for global `~/.codex/AGENTS.md` instructions |
| [managed-config/claude/skills/](managed-config/claude/skills) | `/fork-pr` and `/ado-ticket` skills |
| [managed-config/claude/settings-permissions.json](managed-config/claude/settings-permissions.json) | Allow, deny, and env rules merged into `~/.claude/settings.json` |
| [agent-runtime-test.md](agent-runtime-test.md) | Prompt that verifies agents see the tools and instructions |
| [AGENTS.md](AGENTS.md) | Maintenance guide for this repo |

## Installed Tools

All tools except direnv are installed globally via [mise](https://mise.jdx.dev) and available in any terminal.

| Tool | Replaces | What it does |
|------|----------|--------------|
| [rg](https://github.com/BurntSushi/ripgrep) (ripgrep) | `grep` | Fast file content search; respects `.gitignore` automatically |
| [fd](https://github.com/sharkdp/fd) | `find` | Simple, fast file discovery; respects `.gitignore` |
| [jq](https://jqlang.github.io/jq/) | `grep`/`awk` on JSON | JSON parsing and transformation from the command line |
| [yq](https://github.com/mikefarah/yq) | — | YAML, TOML, and XML — same query syntax as `jq` |
| [gh](https://cli.github.com/) | `curl` to GitHub API | PRs, issues, CI status, releases — all GitHub operations |
| [mlr](https://miller.readthedocs.io/) (miller) | `awk`/`cut` on CSV | CSV and TSV processing — same pipeline design as `jq` |
| [ast-grep](https://ast-grep.github.io/) | `rg` for code patterns | Structural code search and replace using AST patterns, not text |
| [shellcheck](https://www.shellcheck.net/) | — | Lints shell scripts; catches portability bugs and common mistakes |
| [sqlcmd](https://github.com/microsoft/go-sqlcmd) | — | SQL Server and Azure SQL query runner |
| [fzf](https://github.com/junegunn/fzf) | — | Interactive fuzzy selection from any list |
| [direnv](https://direnv.net/) | — | Project-scoped environment variables via `.envrc`. mise's build does not run on Windows; install with `winget install direnv.direnv`. |
| [delta](https://github.com/dandavison/delta) | — | Syntax-highlighted git diffs |

## Why These Tools

Most developer machines ship with `grep` and `find`. The tools installed here are faster, safer, and composable — and make a measurable difference when working with an AI agent.

**Search that stays out of your way**

`rg` and `fd` respect `.gitignore` by default. You never accidentally search `node_modules`, build output, or vendored dependencies. On a large repo, this is the difference between a result in milliseconds and one in seconds — and between two results and two thousand.

**Structured data you can actually use**

Config files, API responses, and log output are almost always JSON, YAML, TOML, or CSV. Parsing those with `grep` and `awk` is fragile — it breaks on whitespace, nested keys, and arrays. `jq`, `yq`, and `mlr` parse the structure correctly and let you query, transform, and reshape data in a single readable pipeline.

**Code changes that are precise, not approximate**

`ast-grep` understands code syntax, not just text. When you need to find every call to a function, rename a method across a codebase, or locate all imports of a module, text search produces false positives. `ast-grep` matches the AST — it finds exactly what you mean regardless of whitespace or formatting differences.

**Shell scripts that don't come back to haunt you**

`shellcheck` catches portability bugs, quoting mistakes, and common errors that only surface on a different OS or shell version. Running it before committing a script costs seconds and prevents the kind of subtle breakage that costs hours.

**GitHub without the browser**

`gh` covers the full GitHub workflow from the terminal: opening PRs, checking CI status, reading and posting comments, managing releases. Staying in the terminal keeps context — no tab switching, no copy-pasting URLs.

**Better diffs, less friction**

`delta` replaces the default git diff output with syntax-highlighted, side-by-side diffs. Code review in the terminal becomes readable.

**For AI agents specifically**

All of the above applies when an AI agent is doing the work, but Claude Code and Codex need slightly different global instructions. This repo installs `agent-tools-claude.md` into global `CLAUDE.md` and `agent-tools.md` into `~/.codex/AGENTS.md` when `-InstallAgentTemplates` is used. Claude Code keeps its built-in file/search/edit workflow, while Codex and generic CLI agents get bounded shell command guidance. The practical result: agents search faster, parse data correctly, make precise code changes, and write shell scripts that pass review.

## Ownership Boundaries

- This setup **does** install tools from the repo's [mise.toml](mise.toml).
- This setup **does** set the User `MISE_DATA_DIR` to `C:\GitHub\.mise` and adds that folder's shims to the User `PATH`.
- This setup **does** install a repo-owned global mise fragment under `~/.config/mise/conf.d`.
- This setup **does** install repo-managed shell snippets under `%USERPROFILE%\.ai-dev-setup`.
- This setup **does** add one include block to PowerShell profiles and `~/.bashrc`.
- This setup **does** copy skills into `~/.claude/skills/`, overwriting files with the same names.
- This setup **does not** overwrite `~/.config/mise/config.toml`.
- This setup **does not** overwrite user content in `~/.claude/CLAUDE.md` or `~/.codex/AGENTS.md`; with `-InstallAgentTemplates`, it creates or updates only the repo-managed blocks.
- With `-InstallAgentTemplates`, this setup edits `~/.claude/settings.json`: it adds the allow and deny rules and one env key from [settings-permissions.json](managed-config/claude/settings-permissions.json). It never removes a rule, and it backs the file up once as `settings.json.bak-ai-dev-setup`.

## Re-running

Safe to re-run at any time. Managed files are recopied only when they differ, include blocks are only added once, managed agent blocks are refreshed in place, and existing user-owned config is preserved. Re-run with `-InstallAgentTemplates` after pulling template changes.
