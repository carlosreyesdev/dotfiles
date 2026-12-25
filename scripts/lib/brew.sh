#!/usr/bin/env bash
# Homebrew (Linuxbrew) bootstrap, profile Brewfiles, font & bat caches, doctor, and prune.

_brew_ensure_installed() {
  if [ ! -x /home/linuxbrew/.linuxbrew/bin/brew ] && ! command -v brew >/dev/null 2>&1; then
    ui_step "Install Homebrew (Linuxbrew)"
    if [ ! -d /home/linuxbrew ] && [ -t 0 ] && command -v sudo >/dev/null 2>&1; then
      sudo -v
    fi
    NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  fi

  if [ -x /home/linuxbrew/.linuxbrew/bin/brew ]; then
    eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
  fi
  if [ -f "$HOME/.config/shell/env.sh" ]; then
    # shellcheck disable=SC1091
    . "$HOME/.config/shell/env.sh"
  fi
}

_brew_combined_manifest() {
  local tmp profile file
  tmp="$(mktemp)"
  for profile in "${ACTIVE_PROFILES[@]}"; do
    file="$REPO_ROOT/packages/brew/${profile}.Brewfile"
    if [ -f "$file" ]; then
      cat "$file" >>"$tmp"
      printf '\n' >>"$tmp"
    fi
  done
  printf '%s\n' "$tmp"
}

# Print undeclared Brew entries in the format "formula:<name>" or "cask:<name>".
_brew_list_extras() {
  local combined="$1"
  local out line mode=""
  out="$(HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1 brew bundle cleanup --file="$combined" </dev/null 2>/dev/null || true)"
  while IFS= read -r line; do
    case "$line" in
      "Would uninstall formulae:")
        mode="formula"; continue
        ;;
      "Would uninstall casks:")
        mode="cask"; continue
        ;;
      "Would untap:" | "Would \`brew cleanup\`:" | "Run \`brew bundle cleanup"*)
        mode=""; continue
        ;;
    esac
    [ -n "$mode" ] || continue
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [ -n "$line" ] && printf '%s:%s\n' "$mode" "$line"
  done <<<"$out"
}

_brew_bat_cache_needs_rebuild() {
  command -v bat >/dev/null 2>&1 || return 1
  local theme_file="$HOME/.config/bat/themes/ayu-dark.tmTheme"
  local cfg_file="$HOME/.config/bat/config"
  [ -f "$theme_file" ] || return 1

  local cache_dir cache_file
  cache_dir="$(bat --cache-dir 2>/dev/null || true)"
  [ -n "$cache_dir" ] || return 0
  cache_file="$cache_dir/themes.bin"

  [ ! -f "$cache_file" ] && return 0
  [ "$theme_file" -nt "$cache_file" ] && return 0
  [ -f "$cfg_file" ] && [ "$cfg_file" -nt "$cache_file" ] && return 0
  return 1
}

brew_sync() {
  ui_section "Homebrew & Brewfiles"

  _brew_ensure_installed
  if ! command -v brew >/dev/null 2>&1; then
    ui_err "brew is not available in PATH after bootstrap"
    return 1
  fi

  local combined rc=0
  combined="$(_brew_combined_manifest)"
  # shellcheck disable=SC2064
  trap "rm -f '$combined'" RETURN

  if [ ! -s "$combined" ]; then
    ui_info "No Brewfiles declared for active profiles."
    return 0
  fi

  if HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1 brew bundle check --file="$combined" >/dev/null 2>&1; then
    ui_ok "All Homebrew packages already satisfied"
  else
    ui_step "Install Homebrew packages (${ACTIVE_PROFILES[*]})"
    if brew bundle --file="$combined"; then
      if command -v fc-cache >/dev/null 2>&1; then
        ui_step "Rebuild font cache"
        fc-cache -f >/dev/null 2>&1 || ui_warn "fc-cache reported a warning"
      fi
    else
      rc=1
    fi
  fi

  if _brew_bat_cache_needs_rebuild; then
    ui_step "Build bat theme cache"
    bat cache --build || rc=1
  elif command -v bat >/dev/null 2>&1 && [ -f "$HOME/.config/bat/themes/ayu-dark.tmTheme" ]; then
    ui_ok "bat theme cache is up to date"
  fi

  return "$rc"
}

brew_doctor() {
  ui_step "Homebrew"
  local issues=0 extras=0

  if ! command -v brew >/dev/null 2>&1; then
    ui_err "brew is not installed"
    return 1
  fi

  local combined
  combined="$(_brew_combined_manifest)"
  # shellcheck disable=SC2064
  trap "rm -f '$combined'" RETURN

  local check_out
  if ! check_out="$(HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_ENV_HINTS=1 brew bundle check --verbose --file="$combined" 2>&1)"; then
    while IFS= read -r line; do
      [ -n "$line" ] && ui_err "$line"
    done <<<"$check_out"
    issues=$((issues + 1))
  fi

  if _brew_bat_cache_needs_rebuild; then
    ui_err "bat theme cache is missing or stale (run 'dotfiles sync')"
    issues=$((issues + 1))
  fi

  local extra
  while IFS= read -r extra; do
    [ -n "$extra" ] || continue
    ui_extra "brew ${extra}"
    extras=$((extras + 1))
  done < <(_brew_list_extras "$combined")

  if [ "$issues" -eq 0 ] && [ "$extras" -eq 0 ]; then
    ui_ok "Homebrew packages match active profiles"
  elif [ "$issues" -eq 0 ]; then
    ui_ok "No missing Homebrew packages ($extras extra)"
  fi

  if [ "${DOCTOR_STRICT:-false}" = "true" ] && [ "$extras" -gt 0 ]; then
    issues=$((issues + extras))
  fi
  return "$issues"
}

brew_prune() {
  ui_step "Homebrew extras"
  if ! command -v brew >/dev/null 2>&1; then
    ui_info "brew is not installed; skipping."
    return 0
  fi

  local combined
  combined="$(_brew_combined_manifest)"
  # shellcheck disable=SC2064
  trap "rm -f '$combined'" RETURN

  local extras=() item
  while IFS= read -r item; do
    [ -n "$item" ] && extras+=("$item")
  done < <(_brew_list_extras "$combined")

  if [ "${#extras[@]}" -eq 0 ]; then
    ui_ok "No undeclared Homebrew packages to prune"
    return 0
  fi

  local selected=()
  while IFS= read -r item; do
    [ -n "$item" ] && selected+=("$item")
  done < <(ui_choose_multi "Select Homebrew packages to uninstall" "${extras[@]}")

  if [ "${#selected[@]}" -eq 0 ]; then
    ui_info "No Homebrew packages selected."
    return 0
  fi

  local rc=0 kind name
  for item in "${selected[@]}"; do
    kind="${item%%:*}"
    name="${item#*:}"
    if [ "$kind" = "cask" ]; then
      brew uninstall --cask "$name" || rc=1
    else
      brew uninstall "$name" || rc=1
    fi
  done
  return "$rc"
}
