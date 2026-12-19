# Shared (POSIX) environment for bash and zsh.
# Sourced by ~/.profile, ~/.bashrc and ~/.zshrc. Idempotent: sourcing it
# multiple times doesn't duplicate PATH entries.

_path_prepend() {
  case ":$PATH:" in
  *":$1:"*) ;;
  *) PATH="$1:$PATH" ;;
  esac
}

_path_prepend_if_dir() {
  [ -d "$1" ] || return 0
  _path_prepend "$1"
}

# Homebrew (equivalent to `brew shellenv`, without duplicating PATH)
if [ -d "/home/linuxbrew/.linuxbrew" ]; then
  export HOMEBREW_PREFIX="/home/linuxbrew/.linuxbrew"
  export HOMEBREW_CELLAR="$HOMEBREW_PREFIX/Cellar"
  export HOMEBREW_REPOSITORY="$HOMEBREW_PREFIX/Homebrew"
  case ":${INFOPATH:-}:" in
  *":$HOMEBREW_PREFIX/share/info:"*) ;;
  *) export INFOPATH="$HOMEBREW_PREFIX/share/info:${INFOPATH:-}" ;;
  esac
fi

# pnpm: the binary comes from brew; global packages live here
export PNPM_HOME="$HOME/.local/share/pnpm"

# Hermes Agent (keep data under XDG instead of ~/.hermes)
export HERMES_HOME="$HOME/.local/share/hermes"

# Priority order: the last prepended entry ends up first
_path_prepend_if_dir "$HOME/go/bin"
_path_prepend_if_dir "$HOME/.cargo/bin"
if [ -n "${HOMEBREW_PREFIX:-}" ]; then
  _path_prepend_if_dir "$HOMEBREW_PREFIX/sbin"
  _path_prepend_if_dir "$HOMEBREW_PREFIX/bin"
fi
# Always include $PNPM_HOME/bin even before it exists so `pnpm add -g` succeeds on fresh setups
_path_prepend "$PNPM_HOME/bin"
_path_prepend_if_dir "$HOME/.local/share/mise/shims"
_path_prepend_if_dir "$HOME/.local/bin"
_path_prepend_if_dir "$HOME/.opencode/bin"

export PATH
unset -f _path_prepend _path_prepend_if_dir

export EDITOR="nvim"
export VISUAL="nvim"
if command -v ghostty >/dev/null 2>&1; then
  export TERMINAL="ghostty"
fi

# Electron apps on Wayland
export ELECTRON_OZONE_PLATFORM_HINT=auto

# fzf: defaults, Ctrl+T (files), Alt+C (directories)
export FZF_DEFAULT_OPTS="--no-height --layout=reverse --border"
export FZF_DEFAULT_COMMAND='fd --type f --hidden --exclude .git'
export FZF_CTRL_T_COMMAND="$FZF_DEFAULT_COMMAND"
export FZF_CTRL_T_OPTS="--preview 'bat --color=always --style=numbers --line-range=:300 {}'"
export FZF_ALT_C_COMMAND='fd --type d --hidden --exclude .git'
export FZF_ALT_C_OPTS="--preview 'eza --tree --level=1 --color=always --icons=always {}'"

# Local secrets (untracked by git/chezmoi)
if [ -f "$HOME/.config/shell/secrets.sh" ]; then
  . "$HOME/.config/shell/secrets.sh"
fi
