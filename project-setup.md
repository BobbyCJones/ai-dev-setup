# Per-Project Setup

Complements the machine-level setup in [mise-setup.md](mise-setup.md). Add these files to individual project repos to pin tool versions and manage environment variables.

## Overview

The machine setup installs universal CLI tools globally. Per-project setup handles two separate concerns:

- **Runtime version pinning** — ensures all developers on a project use the same language version
- **Environment variable isolation** — keeps project secrets out of your shell profile and away from other projects

## 1. Pin Language Runtimes with `mise.toml`

Add a `mise.toml` to your project root to declare which runtime versions the project requires.

```toml
[tools]
node   = "20"
python = "3.12"
ruby   = "3.3"
```

In PowerShell 7, `mise activate` switches versions when you enter the directory. In Windows PowerShell 5.1 and Git Bash, the machine setup skips `mise activate` and relies on shims, which resolve versions per directory. Project `[env]` values do not load there; use `.envrc` for those in Git Bash.

**Common runtimes:**

| Tool | Example |
|------|---------|
| Node.js | `node = "20"` |
| Python | `python = "3.12"` |
| Ruby | `ruby = "3.3"` |
| Go | `go = "1.22"` |
| Java | `java = "temurin-21"` |

Install the versions declared in `mise.toml`:

```bash
mise install
```

## 2. Manage Environment Variables with `.envrc`

Add a `.envrc` to your project root for environment variables that should only be active inside that directory.

```bash
export DATABASE_URL="postgres://localhost/myapp_dev"
export API_KEY="your-key-here"
export NODE_ENV="development"
```

Activate it once after creating or modifying:

```bash
direnv allow
```

direnv will automatically load these variables when you enter the directory and unload them when you leave.

**Important:** Never commit `.envrc` directly — it contains secrets. Commit a `.envrc.example` with placeholder values instead.

Add to your project's `.gitignore`:

```
.envrc
```

Commit a template:

```bash
# .envrc.example
export DATABASE_URL="postgres://localhost/myapp_dev"
export API_KEY=""
export NODE_ENV="development"
```

## 3. Per-Project Agent Instructions

Add `AGENTS.md` to the repo root for project-specific context. Add a `CLAUDE.md` containing `@AGENTS.md` so Claude Code reads it too.

Do not copy the global templates into a project. Agents already load them from `~/.claude/CLAUDE.md` and `~/.codex/AGENTS.md`, so a copy duplicates them. Include only what is specific to the project:

```markdown
## Project: <name>

<!-- Required: tech stack, so agents don't have to discover it -->
**Stack:** <language/runtime>, <framework>, <database>

<!-- Required: how to run tests -->
**Test:** `<command>`

<!-- Required: how to build -->
**Build:** `<command>`

<!-- Required: entry points and key directories -->
**Key paths:**
- `<dir>/` — <purpose>
- `<dir>/` — <purpose>

<!-- Optional: deployment target and how to deploy -->
**Deploy:** <environment> — `<command or notes>`

<!-- Optional: anything an agent must not do in this repo -->
**Constraints:**
- <constraint>
```

Fill in every section an agent would otherwise have to discover through exploration. Omit sections that genuinely do not apply.

### Optional: Azure DevOps Work Item Workflow

Use `/ado-ticket <parent-id>` to create a child work item under an existing parent. The skill handles inspection, drafting, creation, linking, and branch creation.

## New Developer Onboarding

Once a project has `mise.toml` and `.envrc.example`, a new developer can be up and running with:

```bash
git clone <repo>
cd <repo>
cp .envrc.example .envrc
# fill in .envrc with real values
direnv allow
mise install
```
