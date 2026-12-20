#!/usr/bin/env bash
# Mise dev toolchain convergence (packages/mise/dev.toml -> ~/.config/mise/conf.d/dev.toml).

MISE_MIN_VERSION="2026.10.9"
MISE_DEV_DEST="$HOME/.config/mise/conf.d/dev.toml"

_mise_version() {
  mise --version 2>/dev/null | awk '{print $1}'
}

_mise_version_ge() {
  local have="$1" need="$2"
  [ -n "$have" ] || return 1
  [ "$(printf '%s\n%s\n' "$need" "$have" | sort -V | head -n1)" = "$need" ]
}

mise_sync() {
  profile_active dev || return 0

  ui_section "Mise Toolchains (dev)"

  if ! command -v mise >/dev/null 2>&1; then
    ui_err "mise is not installed (expected from dev.Brewfile)"
    return 1
  fi

  local ver
  ver="$(_mise_version)"
  if ! _mise_version_ge "$ver" "$MISE_MIN_VERSION"; then
    ui_err "mise version '$ver' is older than required '$MISE_MIN_VERSION' (needed for OpenCode v2)."
    return 1
  fi
  ui_ok "mise $ver (>= $MISE_MIN_VERSION)"

  local src="$REPO_ROOT/packages/mise/dev.toml"
  mkdir -p "$(dirname "$MISE_DEV_DEST")"
  if [ ! -f "$MISE_DEV_DEST" ] || ! cmp -s "$src" "$MISE_DEV_DEST"; then
    ui_step "Sync ~/.config/mise/conf.d/dev.toml"
    cp "$src" "$MISE_DEV_DEST"
  else
    ui_ok "~/.config/mise/conf.d/dev.toml is up to date"
  fi

  local missing
  missing="$(mise ls --global --missing 2>/dev/null || true)"
  if [ -n "$missing" ]; then
    ui_step "Install dev runtimes & tools via mise"
    mise install --yes
  else
    ui_ok "All mise dev tools already installed"
  fi

  export PATH="$HOME/.local/share/mise/shims:$PATH"
}

mise_doctor() {
  ui_step "Mise toolchains"
  local issues=0 extras=0
  local src="$REPO_ROOT/packages/mise/dev.toml"

  if ! profile_active dev; then
    if [ -e "$MISE_DEV_DEST" ]; then
      ui_extra "$MISE_DEV_DEST exists while 'dev' profile is inactive"
      extras=$((extras + 1))
    else
      ui_ok "dev profile inactive (no mise drift)"
    fi
    if [ "${DOCTOR_STRICT:-false}" = "true" ] && [ "$extras" -gt 0 ]; then
      return "$extras"
    fi
    return 0
  fi

  if ! command -v mise >/dev/null 2>&1; then
    ui_err "mise is not installed"
    return 1
  fi

  local ver
  ver="$(_mise_version)"
  if ! _mise_version_ge "$ver" "$MISE_MIN_VERSION"; then
    ui_err "mise $ver is below minimum $MISE_MIN_VERSION"
    issues=$((issues + 1))
  fi

  if [ ! -f "$MISE_DEV_DEST" ] || ! cmp -s "$src" "$MISE_DEV_DEST"; then
    ui_err "$MISE_DEV_DEST is missing or differs from packages/mise/dev.toml"
    issues=$((issues + 1))
  fi

  local missing line
  missing="$(mise ls --global --missing 2>/dev/null || true)"
  if [ -n "$missing" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] && ui_err "Missing mise tool: $line"
    done <<< "$missing"
    issues=$((issues + 1))
  fi

  local prunable
  prunable="$(mise ls --prunable 2>/dev/null || true)"
  if [ -n "$prunable" ]; then
    while IFS= read -r line; do
      [ -n "$line" ] && ui_extra "prunable mise tool: $line"
      extras=$((extras + 1))
    done <<< "$prunable"
  fi

  if [ "$issues" -eq 0 ] && [ "$extras" -eq 0 ]; then
    ui_ok "Mise dev tools match packages/mise/dev.toml"
  elif [ "$issues" -eq 0 ]; then
    ui_ok "No missing mise tools ($extras prunable)"
  fi

  if [ "${DOCTOR_STRICT:-false}" = "true" ] && [ "$extras" -gt 0 ]; then
    issues=$((issues + extras))
  fi
  return "$issues"
}

mise_prune() {
  ui_step "Mise extras"

  if ! profile_active dev && [ -e "$MISE_DEV_DEST" ]; then
    if ui_confirm "Remove inactive $MISE_DEV_DEST?" no; then
      rm -f "$MISE_DEV_DEST"
      ui_ok "Removed $MISE_DEV_DEST"
    fi
  fi

  if ! command -v mise >/dev/null 2>&1; then
    ui_info "mise is not installed; skipping."
    return 0
  fi

  local prunable
  prunable="$(mise ls --prunable 2>/dev/null || true)"
  if [ -z "$prunable" ]; then
    ui_ok "No prunable mise tool versions"
    return 0
  fi

  printf '%s\n' "$prunable"
  if ui_confirm "Run 'mise prune --yes' to remove unused tool versions?" no; then
    mise prune --yes
  fi
}
