#!/usr/bin/env bash
# Flatpak GUI applications (--user, Flathub) per active profile.

JUNCTION_FLATPAK_ID="re.sonny.Junction"
JUNCTION_DESKTOP_FILE="re.sonny.Junction.desktop"
OPENDECK_FLATPAK_ID="me.amankhanna.opendeck"
OPENDECK_DISCORD_FS_OVERRIDE="xdg-run/app/com.discordapp.Discord:create"

_flatpak_declared_apps() {
  local profile file app
  local seen=""
  for profile in "${ACTIVE_PROFILES[@]}"; do
    file="$REPO_ROOT/packages/flatpak/${profile}.txt"
    [ -f "$file" ] || continue
    while IFS= read -r app; do
      case " $seen " in
        *" $app "*) ;;
        *)
          seen="$seen $app"
          printf '%s\n' "$app"
          ;;
      esac
    done < <(read_manifest "$file")
  done
}

_flatpak_is_declared() {
  local target="$1" app found=1
  while IFS= read -r app; do
    [ "$app" = "$target" ] && found=0
  done < <(_flatpak_declared_apps)
  return "$found"
}

_flatpak_installed_user_apps() {
  flatpak list --user --app --columns=application 2>/dev/null | sed '/^[[:space:]]*$/d'
}

# Ensure user/system Flatpak desktop exports are visible to xdg-settings even
# during an initial bootstrap before logging out and back in.
_flatpak_with_xdg_data_dirs() {
  local xdg_dirs="${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
  local export_dir="${XDG_DATA_HOME:-$HOME/.local/share}/flatpak/exports/share"
  if [ -d /var/lib/flatpak/exports/share ]; then
    case ":$xdg_dirs:" in
      *":/var/lib/flatpak/exports/share:"*) ;;
      *) xdg_dirs="/var/lib/flatpak/exports/share:$xdg_dirs" ;;
    esac
  fi
  case ":$xdg_dirs:" in
    *":$export_dir:"*) ;;
    *) xdg_dirs="$export_dir:$xdg_dirs" ;;
  esac
  XDG_DATA_DIRS="$xdg_dirs" "$@"
}

_FLATPAK_GTK_OVERRIDES=(
  "xdg-config/gtk-3.0:ro"
  "xdg-config/gtk-4.0:ro"
)

_flatpak_fs_override_line() {
  local app="${1:-}" fs_line
  if [ -n "$app" ]; then
    fs_line="$(flatpak override --user --show "$app" 2>/dev/null | sed -n 's/^filesystems=//p' | head -n1 || true)"
  else
    fs_line="$(flatpak override --user --show 2>/dev/null | sed -n 's/^filesystems=//p' | head -n1 || true)"
  fi
  printf '%s\n' "$fs_line"
}

_flatpak_has_fs_override() {
  local entry="$1" app="${2:-}" fs_line
  fs_line="$(_flatpak_fs_override_line "$app")"
  case ";${fs_line};" in
    *";${entry};"*) return 0 ;;
    *) return 1 ;;
  esac
}

_flatpak_sync_opendeck_overrides() {
  _flatpak_is_declared "$OPENDECK_FLATPAK_ID" || return 0
  if ! flatpak info --user "$OPENDECK_FLATPAK_ID" >/dev/null 2>&1; then
    return 0
  fi
  if _flatpak_has_fs_override "$OPENDECK_DISCORD_FS_OVERRIDE" "$OPENDECK_FLATPAK_ID"; then
    ui_ok "OpenDeck Discord IPC access already configured"
    return 0
  fi
  ui_step "Allow OpenDeck to access Discord IPC socket (--user, $OPENDECK_FLATPAK_ID)"
  flatpak override --user --filesystem="$OPENDECK_DISCORD_FS_OVERRIDE" "$OPENDECK_FLATPAK_ID"
}

_flatpak_sync_gtk_overrides() {
  local entry missing=()
  for entry in "${_FLATPAK_GTK_OVERRIDES[@]}"; do
    _flatpak_has_fs_override "$entry" || missing+=("--filesystem=${entry}")
  done
  if [ "${#missing[@]}" -eq 0 ]; then
    ui_ok "Flatpak GTK theme overrides already configured"
    return 0
  fi
  ui_step "Expose GTK theme configs to Flatpak apps (--user)"
  flatpak override --user "${missing[@]}"
}

_flatpak_sync_default_browser() {
  _flatpak_is_declared "$JUNCTION_FLATPAK_ID" || return 0

  if ! has_desktop_session; then
    ui_info "Skipping default web browser setup (no desktop session detected)."
    return 0
  fi

  if ! flatpak info --user "$JUNCTION_FLATPAK_ID" >/dev/null 2>&1; then
    return 0
  fi

  if ! command -v xdg-settings >/dev/null 2>&1; then
    ui_err "xdg-settings is not installed (expected from xdg-utils)"
    return 1
  fi

  local check_out
  check_out="$(_flatpak_with_xdg_data_dirs xdg-settings check default-web-browser "$JUNCTION_DESKTOP_FILE" 2>/dev/null || true)"
  if [ "$check_out" = "yes" ]; then
    ui_ok "Default web browser is already Junction ($JUNCTION_DESKTOP_FILE)"
    return 0
  fi

  ui_step "Set default web browser to Junction ($JUNCTION_DESKTOP_FILE)"
  if ! _flatpak_with_xdg_data_dirs xdg-settings set default-web-browser "$JUNCTION_DESKTOP_FILE"; then
    ui_err "Failed to set default web browser to $JUNCTION_DESKTOP_FILE"
    return 1
  fi
  return 0
}

flatpak_sync() {
  if [ "${SKIP_DESKTOP_APPS:-false}" = "true" ]; then
    ui_info "Skipping Flatpak apps (--skip-desktop-apps)."
    return 0
  fi

  ui_section "Flatpak Apps"

  if ! command -v flatpak >/dev/null 2>&1; then
    ui_err "flatpak is not installed"
    return 1
  fi

  ui_step "Ensure Flathub remote (--user)"
  flatpak remote-add --if-not-exists --user flathub https://dl.flathub.org/repo/flathub.flatpakrepo

  local apps=() app
  while IFS= read -r app; do
    [ -n "$app" ] && apps+=("$app")
  done < <(_flatpak_declared_apps)

  if [ "${#apps[@]}" -eq 0 ]; then
    ui_info "No Flatpak apps declared for active profiles."
    return 0
  fi

  local installed_count=0 failed=()
  for app in "${apps[@]}"; do
    if flatpak info --user "$app" >/dev/null 2>&1; then
      installed_count=$((installed_count + 1))
      continue
    fi
    ui_step "Install Flatpak: $app"
    if ! flatpak install --user -y --noninteractive flathub "$app"; then
      ui_err "Failed to install Flatpak '$app'"
      failed+=("$app")
    fi
  done

  if [ "$installed_count" -eq "${#apps[@]}" ]; then
    ui_ok "All ${#apps[@]} declared Flatpak apps already installed"
  fi

  local rc=0
  _flatpak_sync_gtk_overrides || rc=1
  _flatpak_sync_opendeck_overrides || rc=1
  _flatpak_sync_default_browser || rc=1

  if [ "${#failed[@]}" -gt 0 ]; then
    ui_err "Failed Flatpak installs: ${failed[*]}"
    rc=1
  fi
  return "$rc"
}

flatpak_doctor() {
  if [ "${SKIP_DESKTOP_APPS:-false}" = "true" ]; then
    ui_info "Flatpak checks skipped (--skip-desktop-apps)."
    return 0
  fi

  ui_step "Flatpak apps (--user)"
  local issues=0 extras=0

  if ! command -v flatpak >/dev/null 2>&1; then
    ui_err "flatpak is not installed"
    return 1
  fi

  local declared=() installed=() app
  while IFS= read -r app; do [ -n "$app" ] && declared+=("$app"); done < <(_flatpak_declared_apps)
  while IFS= read -r app; do [ -n "$app" ] && installed+=("$app"); done < <(_flatpak_installed_user_apps)

  local inst found
  for app in "${declared[@]}"; do
    found=false
    for inst in "${installed[@]}"; do
      [ "$inst" = "$app" ] && { found=true; break; }
    done
    if [ "$found" = false ]; then
      ui_err "Missing Flatpak app: $app"
      issues=$((issues + 1))
    fi
  done

  for inst in "${installed[@]}"; do
    found=false
    for app in "${declared[@]}"; do
      [ "$inst" = "$app" ] && { found=true; break; }
    done
    if [ "$found" = false ]; then
      ui_extra "flatpak $inst"
      extras=$((extras + 1))
    fi
  done

  local entry
  for entry in "${_FLATPAK_GTK_OVERRIDES[@]}"; do
    if ! _flatpak_has_fs_override "$entry"; then
      ui_err "Missing Flatpak filesystem override: $entry (run 'dotfiles sync')"
      issues=$((issues + 1))
    fi
  done

  if _flatpak_is_declared "$OPENDECK_FLATPAK_ID" \
    && flatpak info --user "$OPENDECK_FLATPAK_ID" >/dev/null 2>&1 \
    && ! _flatpak_has_fs_override "$OPENDECK_DISCORD_FS_OVERRIDE" "$OPENDECK_FLATPAK_ID"; then
    ui_err "Missing OpenDeck Discord IPC override: $OPENDECK_DISCORD_FS_OVERRIDE (run 'dotfiles sync')"
    issues=$((issues + 1))
  fi

  if _flatpak_is_declared "$JUNCTION_FLATPAK_ID" \
    && flatpak info --user "$JUNCTION_FLATPAK_ID" >/dev/null 2>&1 \
    && has_desktop_session; then
    if ! command -v xdg-settings >/dev/null 2>&1; then
      ui_err "xdg-settings is not installed (cannot verify Junction default web browser)"
      issues=$((issues + 1))
    else
      local check_out current_browser
      check_out="$(_flatpak_with_xdg_data_dirs xdg-settings check default-web-browser "$JUNCTION_DESKTOP_FILE" 2>/dev/null || true)"
      if [ "$check_out" != "yes" ]; then
        current_browser="$(_flatpak_with_xdg_data_dirs xdg-settings get default-web-browser 2>/dev/null || true)"
        ui_err "Default web browser is '${current_browser:-unset}' (expected $JUNCTION_DESKTOP_FILE)"
        issues=$((issues + 1))
      fi
    fi
  fi

  if [ "$issues" -eq 0 ] && [ "$extras" -eq 0 ]; then
    ui_ok "All ${#declared[@]} Flatpak apps match active profiles"
  elif [ "$issues" -eq 0 ]; then
    ui_ok "All ${#declared[@]} declared Flatpak apps installed ($extras extra)"
  fi

  if [ "${DOCTOR_STRICT:-false}" = "true" ] && [ "$extras" -gt 0 ]; then
    issues=$((issues + extras))
  fi
  return "$issues"
}

flatpak_prune() {
  ui_step "Flatpak extras (--user)"
  if ! command -v flatpak >/dev/null 2>&1; then
    ui_info "flatpak is not installed; skipping."
    return 0
  fi

  local declared=() installed=() extras=() app inst found
  while IFS= read -r app; do [ -n "$app" ] && declared+=("$app"); done < <(_flatpak_declared_apps)
  while IFS= read -r app; do [ -n "$app" ] && installed+=("$app"); done < <(_flatpak_installed_user_apps)

  for inst in "${installed[@]}"; do
    found=false
    for app in "${declared[@]}"; do
      [ "$inst" = "$app" ] && { found=true; break; }
    done
    [ "$found" = false ] && extras+=("$inst")
  done

  if [ "${#extras[@]}" -eq 0 ]; then
    ui_ok "No undeclared user Flatpak apps to prune"
    return 0
  fi

  local selected=() item
  while IFS= read -r item; do
    [ -n "$item" ] && selected+=("$item")
  done < <(ui_choose_multi "Select Flatpak apps to uninstall (--user)" "${extras[@]}")

  if [ "${#selected[@]}" -eq 0 ]; then
    ui_info "No Flatpak apps selected."
    return 0
  fi

  local rc=0
  for item in "${selected[@]}"; do
    flatpak uninstall --user -y "$item" || rc=1
  done
  return "$rc"
}
