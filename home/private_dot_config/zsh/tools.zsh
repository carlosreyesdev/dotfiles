# Terminal tool integrations

# fzf: Ctrl+T (files), Alt+C (directories) — env vars live in ~/.config/shell/env.sh
command -v fzf >/dev/null 2>&1 && source <(fzf --zsh)

# Runtime version manager (Node, Go, Java, Python)
command -v mise >/dev/null 2>&1 && eval "$(mise activate zsh)"

# zoxide: `z project`, `zi` to pick with fzf
command -v zoxide >/dev/null 2>&1 && eval "$(zoxide init zsh)"

# atuin: Ctrl+R (history). Loaded after fzf so it takes over Ctrl+R.
command -v atuin >/dev/null 2>&1 && eval "$(atuin init zsh --disable-up-arrow)"

# starship: prompt
command -v starship >/dev/null 2>&1 && eval "$(starship init zsh)"
