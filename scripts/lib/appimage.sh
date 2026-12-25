#!/usr/bin/env bash
# AppImage GUI applications integrated via Gear Lever (~/AppImages) per active profile.

GEARLEVER_FLATPAK_ID="it.mijorus.gearlever"

_appimage_gearlever_installed() {
  command -v flatpak >/dev/null 2>&1 || return 1
  flatpak info --user "$GEARLEVER_FLATPAK_ID" >/dev/null 2>&1 ||
    flatpak info "$GEARLEVER_FLATPAK_ID" >/dev/null 2>&1
}

# Print declared AppImage entries in the format "<id>|<url_x86_64>|<url_arm64>".
_appimage_declared_entries() {
  local profile file line id url_x86_64 url_arm64 _rest
  local seen=""
  for profile in "${ACTIVE_PROFILES[@]}"; do
    file="$REPO_ROOT/packages/appimage/${profile}.txt"
    [ -f "$file" ] || continue
    while IFS= read -r line || [ -n "$line" ]; do
      line="${line%%#*}"
      id="" url_x86_64="" url_arm64="" _rest=""
      read -r id url_x86_64 url_arm64 _rest <<<"$line" || true
      [ -n "$id" ] && [ -n "$url_x86_64" ] || continue
      case " $seen " in
        *" $id "*) ;;
        *)
          seen="$seen $id"
          printf '%s|%s|%s\n' "$id" "$url_x86_64" "$url_arm64"
          ;;
      esac
    done <"$file"
  done
}

_appimage_url_for_arch() {
  local url_x86_64="$1" url_arm64="$2" arch
  arch="$(uname -m)"
  case "$arch" in
    x86_64 | amd64) printf '%s\n' "$url_x86_64" ;;
    aarch64 | arm64) printf '%s\n' "$url_arm64" ;;
    *) return 1 ;;
  esac
}

# Print Gear Lever integrated AppImages in the format "<id>|<path>".
_appimage_installed_entries() {
  local line path base id
  while IFS= read -r line; do
    case "$line" in
      *"]"*) ;;
      *) continue ;;
    esac
    path="$(printf '%s\n' "$line" | sed -E 's/^.*\] +//; s/[[:space:]]+$//')"
    case "$path" in
      /*)
        base="$(basename "$path")"
        id="${base%.appimage}"
        id="${id%.AppImage}"
        [ -n "$id" ] && printf '%s|%s\n' "$id" "$path"
        ;;
    esac
  done < <(flatpak run "$GEARLEVER_FLATPAK_ID" --list-installed 2>/dev/null || true)
}

_appimage_install_one() {
  local id="$1" url="$2"
  local tmp_dir tmp_file
  tmp_dir="$(mktemp -d "/tmp/dotfiles-appimage-${id}.XXXXXX")"
  tmp_file="${tmp_dir}/${id}.AppImage"

  ui_step "Install AppImage: $id"
  if ! curl -fsSL -o "$tmp_file" "$url"; then
    rm -rf "$tmp_dir"
    ui_err "Failed to download AppImage '$id' from $url"
    return 1
  fi

  chmod +x "$tmp_file"
  if ! flatpak run "$GEARLEVER_FLATPAK_ID" --integrate "$tmp_file" --replace -y; then
    rm -rf "$tmp_dir"
    ui_err "Gear Lever failed to integrate AppImage '$id'"
    return 1
  fi

  rm -rf "$tmp_dir"
  return 0
}

appimage_sync() {
  if [ "${SKIP_DESKTOP_APPS:-false}" = "true" ]; then
    ui_info "Skipping AppImage apps (--skip-desktop-apps)."
    return 0
  fi

  ui_section "AppImage Apps"

  local entries=() entry
  while IFS= read -r entry; do
    [ -n "$entry" ] && entries+=("$entry")
  done < <(_appimage_declared_entries)

  if [ "${#entries[@]}" -eq 0 ]; then
    ui_info "No AppImage apps declared for active profiles."
    return 0
  fi

  if ! _appimage_gearlever_installed; then
    ui_err "Gear Lever ($GEARLEVER_FLATPAK_ID) is not installed (expected from core Flatpak profile)"
    return 1
  fi

  local installed_ids=() inst_id _inst_path
  while IFS='|' read -r inst_id _inst_path; do
    [ -n "$inst_id" ] && installed_ids+=("$inst_id")
  done < <(_appimage_installed_entries)

  local installed_count=0 failed=()
  local id url_x86_64 url_arm64 url inst found
  for entry in "${entries[@]}"; do
    IFS='|' read -r id url_x86_64 url_arm64 <<<"$entry"
    found=false
    for inst in "${installed_ids[@]}"; do
      [ "$inst" = "$id" ] && {
        found=true; break
      }
    done
    if [ "$found" = true ]; then
      installed_count=$((installed_count + 1))
      continue
    fi

    url="$(_appimage_url_for_arch "$url_x86_64" "$url_arm64" || true)"
    if [ -z "$url" ]; then
      ui_warn "Skipping AppImage '$id' (no download URL for architecture $(uname -m))"
      continue
    fi

    if ! _appimage_install_one "$id" "$url"; then
      failed+=("$id")
    fi
  done

  if [ "$installed_count" -eq "${#entries[@]}" ]; then
    ui_ok "All ${#entries[@]} declared AppImage apps already installed"
  fi

  if [ "${#failed[@]}" -gt 0 ]; then
    ui_err "Failed AppImage installs: ${failed[*]}"
    return 1
  fi
  return 0
}

appimage_doctor() {
  if [ "${SKIP_DESKTOP_APPS:-false}" = "true" ]; then
    ui_info "AppImage checks skipped (--skip-desktop-apps)."
    return 0
  fi

  ui_step "AppImage apps (Gear Lever)"
  local issues=0 extras=0

  local declared_ids=() entry id u64 uarm url
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    IFS='|' read -r id u64 uarm <<<"$entry"
    url="$(_appimage_url_for_arch "$u64" "$uarm" || true)"
    [ -n "$url" ] || continue
    declared_ids+=("$id")
  done < <(_appimage_declared_entries)

  if ! _appimage_gearlever_installed; then
    if [ "${#declared_ids[@]}" -eq 0 ]; then
      ui_info "Gear Lever is not installed and no AppImage apps declared."
      return 0
    fi
    ui_err "Gear Lever ($GEARLEVER_FLATPAK_ID) is not installed"
    return 1
  fi

  local installed_ids=() inst_id _inst_path
  while IFS='|' read -r inst_id _inst_path; do
    [ -n "$inst_id" ] && installed_ids+=("$inst_id")
  done < <(_appimage_installed_entries)

  local inst found
  for id in "${declared_ids[@]}"; do
    found=false
    for inst in "${installed_ids[@]}"; do
      [ "$inst" = "$id" ] && {
        found=true; break
      }
    done
    if [ "$found" = false ]; then
      ui_err "Missing AppImage app: $id"
      issues=$((issues + 1))
    fi
  done

  for inst in "${installed_ids[@]}"; do
    found=false
    for id in "${declared_ids[@]}"; do
      [ "$inst" = "$id" ] && {
        found=true; break
      }
    done
    if [ "$found" = false ]; then
      ui_extra "appimage $inst"
      extras=$((extras + 1))
    fi
  done

  if [ "$issues" -eq 0 ] && [ "$extras" -eq 0 ]; then
    ui_ok "All ${#declared_ids[@]} AppImage apps match active profiles"
  elif [ "$issues" -eq 0 ]; then
    ui_ok "All ${#declared_ids[@]} declared AppImage apps installed ($extras extra)"
  fi

  if [ "${DOCTOR_STRICT:-false}" = "true" ] && [ "$extras" -gt 0 ]; then
    issues=$((issues + extras))
  fi
  return "$issues"
}

appimage_prune() {
  ui_step "AppImage extras (Gear Lever)"
  if ! _appimage_gearlever_installed; then
    ui_info "Gear Lever is not installed; skipping."
    return 0
  fi

  local declared_ids=() entry id _u64 _uarm
  while IFS= read -r entry; do
    [ -n "$entry" ] || continue
    IFS='|' read -r id _u64 _uarm <<<"$entry"
    declared_ids+=("$id")
  done < <(_appimage_declared_entries)

  local extra_ids=() extra_paths=() inst_id inst_path found
  while IFS='|' read -r inst_id inst_path; do
    [ -n "$inst_id" ] || continue
    found=false
    for id in "${declared_ids[@]}"; do
      [ "$inst_id" = "$id" ] && {
        found=true; break
      }
    done
    if [ "$found" = false ]; then
      extra_ids+=("$inst_id")
      extra_paths+=("$inst_path")
    fi
  done < <(_appimage_installed_entries)

  if [ "${#extra_ids[@]}" -eq 0 ]; then
    ui_ok "No undeclared AppImage apps to prune"
    return 0
  fi

  local selected=() item
  while IFS= read -r item; do
    [ -n "$item" ] && selected+=("$item")
  done < <(ui_choose_multi "Select AppImage apps to remove (Gear Lever)" "${extra_ids[@]}")

  if [ "${#selected[@]}" -eq 0 ]; then
    ui_info "No AppImage apps selected."
    return 0
  fi

  local rc=0 i
  for item in "${selected[@]}"; do
    for i in "${!extra_ids[@]}"; do
      if [ "${extra_ids[$i]}" = "$item" ]; then
        flatpak run "$GEARLEVER_FLATPAK_ID" --remove "${extra_paths[$i]}" -y || rc=1
        break
      fi
    done
  done
  return "$rc"
}
