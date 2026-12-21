#!/usr/bin/env bash
# User-space apps and credentials:
# - core: Kitty & xdg-terminal-exec (desktop sessions), Hermes Agent + Desktop
# - dev:  ed25519 SSH keys (interactive) + global agent skills via pnx

KITTY_INSTALL_URL="https://sw.kovidgoyal.net/kitty/installer.sh"
KITTY_APP_DIR="$HOME/.local/kitty.app"
KITTY_DESKTOP_FILE="$HOME/.local/share/applications/kitty.desktop"

XDG_TERMINAL_EXEC_VERSION="v0.14.4"
XDG_TERMINAL_EXEC_URL="https://raw.githubusercontent.com/Vladimir-csp/xdg-terminal-exec/${XDG_TERMINAL_EXEC_VERSION}/xdg-terminal-exec"
XDG_TERMINAL_EXEC_BIN="$HOME/.local/bin/xdg-terminal-exec"

HERMES_INSTALL_URL="https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.sh"
HERMES_DESKTOP_FILE="$HOME/.local/share/applications/com.nousresearch.hermes.desktop"

_APPS_AGENT_SKILLS=(
  "find-skills:vercel-labs/skills@find-skills"
  "find-docs:upstash/context7@find-docs"
)

_APPS_SSH_KEYS=(
  "github_personal:github-personal"
  "gitlab_personal:gitlab-personal"
)

_apps_sync_kitty() {
  if [ "${SKIP_DESKTOP_APPS:-false}" = "true" ]; then
    ui_info "Skipping Kitty (--skip-desktop-apps)."
    return 0
  fi

  if ! has_desktop_session; then
    ui_info "Skipping Kitty (no desktop session detected)."
    return 0
  fi

  if [ ! -x "$KITTY_APP_DIR/bin/kitty" ]; then
    if command -v kitty >/dev/null 2>&1; then
      ui_ok "Kitty already installed ($(command -v kitty))"
      return 0
    fi

    ui_step "Install Kitty ($KITTY_APP_DIR)"
    if ! curl -fsSL "$KITTY_INSTALL_URL" | sh /dev/stdin launch=n; then
      ui_err "Kitty installer failed"
      return 1
    fi
  else
    ui_ok "Kitty already installed"
  fi

  if [ -x "$KITTY_APP_DIR/bin/kitty" ]; then
    local app_dir
    app_dir="$(readlink -f "$KITTY_APP_DIR" 2>/dev/null || printf '%s' "$KITTY_APP_DIR")"

    mkdir -p "$HOME/.local/bin"
    ln -sf "$app_dir/bin/kitty" "$HOME/.local/bin/kitty"
    ln -sf "$app_dir/bin/kitten" "$HOME/.local/bin/kitten"

    local src_desktop="$app_dir/share/applications/kitty.desktop"
    if [ -f "$src_desktop" ]; then
      if [ ! -f "$KITTY_DESKTOP_FILE" ] || ! grep -Fqx "Exec=${app_dir}/bin/kitty --single-instance" "$KITTY_DESKTOP_FILE"; then
        ui_step "Install Kitty desktop entry ($KITTY_DESKTOP_FILE)"
        mkdir -p "$(dirname "$KITTY_DESKTOP_FILE")"
        cp "$src_desktop" "$KITTY_DESKTOP_FILE"
        sed -i "s|^Icon=kitty$|Icon=${app_dir}/share/icons/hicolor/256x256/apps/kitty.png|" "$KITTY_DESKTOP_FILE"
        sed -i "s|^TryExec=kitty$|TryExec=${app_dir}/bin/kitty|" "$KITTY_DESKTOP_FILE"
        sed -i "s|^Exec=kitty$|Exec=${app_dir}/bin/kitty --single-instance|" "$KITTY_DESKTOP_FILE"
        if command -v update-desktop-database >/dev/null 2>&1; then
          update-desktop-database "$(dirname "$KITTY_DESKTOP_FILE")" 2>/dev/null || true
        fi
      fi
    fi
  fi

  return 0
}

_apps_sync_xdg_terminal_exec() {
  if [ "${SKIP_DESKTOP_APPS:-false}" = "true" ]; then
    ui_info "Skipping xdg-terminal-exec (--skip-desktop-apps)."
    return 0
  fi

  if ! has_desktop_session; then
    ui_info "Skipping xdg-terminal-exec (no desktop session detected)."
    return 0
  fi

  if [ -x "$XDG_TERMINAL_EXEC_BIN" ]; then
    ui_ok "xdg-terminal-exec already installed ($XDG_TERMINAL_EXEC_BIN)"
    return 0
  fi

  if command -v xdg-terminal-exec >/dev/null 2>&1; then
    ui_ok "xdg-terminal-exec already installed ($(command -v xdg-terminal-exec))"
    return 0
  fi

  ui_step "Install xdg-terminal-exec ${XDG_TERMINAL_EXEC_VERSION} ($XDG_TERMINAL_EXEC_BIN)"
  mkdir -p "$(dirname "$XDG_TERMINAL_EXEC_BIN")"
  local tmp_file
  tmp_file="$(mktemp "${XDG_TERMINAL_EXEC_BIN}.tmp.XXXXXX")" || {
    ui_err "Failed to create temporary file for xdg-terminal-exec"
    return 1
  }
  if curl -fsSL "$XDG_TERMINAL_EXEC_URL" -o "$tmp_file" && head -n1 "$tmp_file" | grep -q '^#!/bin/sh'; then
    chmod 755 "$tmp_file"
    mv -f "$tmp_file" "$XDG_TERMINAL_EXEC_BIN"
  else
    rm -f "$tmp_file"
    ui_err "Failed to download xdg-terminal-exec (${XDG_TERMINAL_EXEC_VERSION})"
    return 1
  fi

  return 0
}

_apps_sync_hermes() {
  if [ "${SKIP_DESKTOP_APPS:-false}" = "true" ]; then
    ui_info "Skipping Hermes Agent & Desktop (--skip-desktop-apps)."
    return 0
  fi

  # Explicitly export HERMES_HOME because environment.d/hermes.conf is only
  # loaded on GUI session login (not in fresh/SSH shells before re-login).
  export HERMES_HOME="${HERMES_HOME:-$HOME/.local/share/hermes}"

  local want_desktop=false
  if has_desktop_session; then
    want_desktop=true
  fi

  if ! command -v hermes >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/hermes" ]; then
    local args=(--non-interactive --hermes-home "$HERMES_HOME")
    [ "$want_desktop" = true ] && args+=(--include-desktop)

    ui_step "Install Hermes Agent${want_desktop:+ + Desktop} ($HERMES_HOME)"
    if ! curl -fsSL "$HERMES_INSTALL_URL" | bash -s -- "${args[@]}"; then
      ui_err "Hermes Agent installer failed"
      return 1
    fi

    # Hermes install.sh appends a PATH block to shell rc files when it does not
    # see ~/.local/bin directly in ~/.zshrc/.bashrc. Restore managed dotfiles so
    # chezmoi status stays clean (env.sh already puts ~/.local/bin on PATH).
    if command -v chezmoi >/dev/null 2>&1; then
      chezmoi apply --force \
        "$HOME/.zshrc" "$HOME/.zprofile" "$HOME/.bashrc" "$HOME/.profile" 2>/dev/null || true
    fi
  else
    ui_ok "Hermes Agent already installed"
  fi

  if [ "$want_desktop" = true ]; then
    if [ -f "$HERMES_DESKTOP_FILE" ]; then
      ui_ok "Hermes Desktop already installed"
    elif command -v hermes >/dev/null 2>&1 || [ -x "$HOME/.local/bin/hermes" ]; then
      local hermes_bin
      hermes_bin="$(command -v hermes 2>/dev/null || echo "$HOME/.local/bin/hermes")"
      ui_step "Build Hermes Desktop app (hermes desktop --build-only)"
      if ! "$hermes_bin" desktop --build-only; then
        ui_err "Failed to build Hermes Desktop"
        return 1
      fi
    fi
  fi

  return 0
}

_apps_sync_ssh_keys() {
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"

  local entry name comment ed_key generated=()
  for entry in "${_APPS_SSH_KEYS[@]}"; do
    name="${entry%%:*}"
    comment="${entry#*:}"
    ed_key="$HOME/.ssh/id_ed25519_${name}"

    if [ -f "$ed_key" ]; then
      continue
    fi

    if [ "${NON_INTERACTIVE:-false}" = "true" ] || ! has_tty; then
      ui_warn "Skipping SSH key generation for $ed_key (non-interactive; run 'dotfiles sync' in a terminal to set a passphrase)."
      continue
    fi

    ui_step "Generate ed25519 SSH key (${name})"
    ssh-keygen -t ed25519 -a 100 -C "${comment}@$(hostname)" -f "$ed_key"
    generated+=("${ed_key}.pub")
  done

  if [ "${#generated[@]}" -gt 0 ]; then
    ui_step "New SSH public keys generated — add them to GitHub/GitLab"
    local pub
    for pub in "${generated[@]}"; do
      printf '\n--- %s ---\n' "$(basename "$pub")"
      cat "$pub"
    done
  elif [ -f "$HOME/.ssh/id_ed25519_github_personal" ] && [ -f "$HOME/.ssh/id_ed25519_gitlab_personal" ]; then
    ui_ok "SSH keys already present"
  fi
}

_apps_sync_agent_skills() {
  if ! command -v pnx >/dev/null 2>&1; then
    ui_err "pnx is not installed (expected from mise pnpm)"
    return 1
  fi

  local entry skill_name skill_pkg failed=() installed=0
  for entry in "${_APPS_AGENT_SKILLS[@]}"; do
    skill_name="${entry%%:*}"
    skill_pkg="${entry#*:}"
    if [ -d "$HOME/.agents/skills/${skill_name}" ]; then
      installed=$((installed + 1))
      continue
    fi
    ui_step "Install agent skill (${skill_name})"
    if ! pnx skills add "${skill_pkg}" -g -y; then
      ui_err "Failed to install agent skill '${skill_name}'"
      failed+=("$skill_name")
    fi
  done

  if [ "$installed" -eq "${#_APPS_AGENT_SKILLS[@]}" ]; then
    ui_ok "Global agent skills already installed"
  fi

  if [ "${#failed[@]}" -gt 0 ]; then
    ui_err "Failed agent skills: ${failed[*]}"
    return 1
  fi
  return 0
}

apps_sync() {
  ui_section "Apps, Keys & Agent Skills"
  local rc=0

  _apps_sync_kitty || rc=1
  _apps_sync_xdg_terminal_exec || rc=1
  _apps_sync_hermes || rc=1

  if profile_active dev; then
    _apps_sync_ssh_keys || rc=1
    _apps_sync_agent_skills || rc=1
  fi

  return "$rc"
}

apps_doctor() {
  ui_step "Apps, keys & agent skills"
  local issues=0

  if [ "${SKIP_DESKTOP_APPS:-false}" != "true" ]; then
    if has_desktop_session; then
      if ! command -v kitty >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/kitty" ]; then
        ui_err "Missing core app: kitty"
        issues=$((issues + 1))
      elif [ -x "$KITTY_APP_DIR/bin/kitty" ] && [ ! -f "$KITTY_DESKTOP_FILE" ]; then
        ui_err "Missing Kitty desktop entry: $KITTY_DESKTOP_FILE"
        issues=$((issues + 1))
      fi

      if ! command -v xdg-terminal-exec >/dev/null 2>&1 && [ ! -x "$XDG_TERMINAL_EXEC_BIN" ]; then
        ui_err "Missing core desktop tool: xdg-terminal-exec"
        issues=$((issues + 1))
      fi
    fi

    if ! command -v hermes >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/hermes" ]; then
      ui_err "Missing core app: hermes"
      issues=$((issues + 1))
    elif has_desktop_session && [ ! -f "$HERMES_DESKTOP_FILE" ]; then
      ui_err "Missing Hermes Desktop entry: $HERMES_DESKTOP_FILE"
      issues=$((issues + 1))
    fi
  fi

  if profile_active dev; then
    local entry name ed_key
    for entry in "${_APPS_SSH_KEYS[@]}"; do
      name="${entry%%:*}"
      ed_key="$HOME/.ssh/id_ed25519_${name}"
      if [ ! -f "$ed_key" ]; then
        ui_warn "Missing SSH key: $ed_key (generate interactively with 'dotfiles sync')"
      fi
    done

    local skill_name
    for entry in "${_APPS_AGENT_SKILLS[@]}"; do
      skill_name="${entry%%:*}"
      if [ ! -d "$HOME/.agents/skills/${skill_name}" ]; then
        ui_err "Missing global agent skill: $skill_name"
        issues=$((issues + 1))
      fi
    done
  fi

  if [ "$issues" -eq 0 ]; then
    ui_ok "Apps and agent skills look good"
  fi
  return "$issues"
}
