# Repo-managed bash snippet for ai-dev-setup.
# The installer copies this file to $HOME/.ai-dev-setup/bash/
# and ~/.bashrc sources it via a single include block.

# `mise activate bash` mis-splits Windows-style PATH entries under Git
# Bash/MSYS (each "C:\..." becomes a stray "C" plus the real path),
# corrupting PATH. Shims (already added to PATH by the installer) cover
# version switching there, so skip activation on MSYS/Cygwin. Skipping
# also drops per-project `[env]` values and PATH changes on `cd`; use
# direnv for those in Git Bash.
if [ -z "${MSYSTEM:-}" ] && command -v mise >/dev/null 2>&1; then
    eval "$(mise activate bash)"
fi

if command -v direnv >/dev/null 2>&1; then
    eval "$(direnv hook bash)"
fi

# System files outside this repo; shellcheck cannot follow them.
if [ -f /usr/share/bash-completion/bash_completion ]; then
    # shellcheck source=/dev/null
    . /usr/share/bash-completion/bash_completion
elif [ -f /mingw64/share/bash-completion/bash_completion ]; then
    # shellcheck source=/dev/null
    . /mingw64/share/bash-completion/bash_completion
fi
