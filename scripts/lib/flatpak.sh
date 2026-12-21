#!/usr/bin/env bash
# Flatpak GUI applications (--user, Flathub) per active profile.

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

_flatpak_installed_user_apps() {
  flatpak list --user --app --columns=application 2>/dev/null | sed '/^[[:space:]]*$/d'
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

  if [ "${#failed[@]}" -gt 0 ]; then
    ui_err "Failed Flatpak installs: ${failed[*]}"
    return 1
  fi
  return 0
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
