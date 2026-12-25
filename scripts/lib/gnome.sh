#!/usr/bin/env bash
# GNOME desktop profile: gext, portable extensions, curated dconf (hardware-agnostic).

GNOME_USER_EXT_DIR="$HOME/.local/share/gnome-shell/extensions"

_gnome_declared_extensions() {
  read_manifest "$REPO_ROOT/packages/gnome/extensions.txt"

  local distro_id=""
  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    distro_id="$(. /etc/os-release && printf '%s' "${ID:-}")"
  fi
  if [ "$distro_id" != "ubuntu" ]; then
    printf '%s\n' "dash-to-dock@micxgx.gmail.com"
    printf '%s\n' "appindicatorsupport@rgcjonas.gmail.com"
  fi
}

_gnome_user_installed_extensions() {
  [ -d "$GNOME_USER_EXT_DIR" ] || return 0
  local d
  for d in "$GNOME_USER_EXT_DIR"/*; do
    [ -d "$d" ] && basename "$d"
  done
}

_gnome_ext_installed() {
  local uuid="$1"
  [ -d "$GNOME_USER_EXT_DIR/$uuid" ] && return 0
  command -v gnome-extensions >/dev/null 2>&1 && gnome-extensions info "$uuid" >/dev/null 2>&1
}

_gnome_ext_enabled() {
  local uuid="$1"
  if command -v gnome-extensions >/dev/null 2>&1; then
    gnome-extensions list --enabled 2>/dev/null | grep -Fxq "$uuid"
    return
  fi
  if command -v gext >/dev/null 2>&1; then
    gext list --enabled 2>/dev/null | grep -Fxq "$uuid"
    return
  fi
  return 1
}

_gnome_schema_has_key() {
  local schema="$1" key="$2"
  command -v gsettings >/dev/null 2>&1 || return 1
  gsettings list-keys "$schema" 2>/dev/null | grep -Fxq "$key"
}

_gnome_kitty_bin() {
  local bin=""
  bin="$(command -v kitty 2>/dev/null || true)"
  if [ -n "$bin" ] && [ -x "$bin" ]; then
    printf '%s\n' "$bin"
    return 0
  fi
  if [ -x "$HOME/.local/bin/kitty" ]; then
    printf '%s\n' "$HOME/.local/bin/kitty"
    return 0
  fi
  return 1
}

_gnome_shadowing_xdg_terminal_lists() {
  local raw="${XDG_CURRENT_DESKTOP:-GNOME}" desktop candidate path
  local seen=":"
  local -a desktops=()
  IFS=':' read -ra desktops <<<"$raw"
  for desktop in "${desktops[@]}"; do
    [ -n "$desktop" ] || continue
    for candidate in "$desktop" "${desktop,,}"; do
      case "$seen" in
        *":$candidate:"*) continue ;;
      esac
      seen="${seen}${candidate}:"
      path="$HOME/.config/${candidate}-xdg-terminals.list"
      [ -f "$path" ] && printf '%s\n' "$path"
    done
  done
}

_gnome_is_gnome_terminal_xdg_override() {
  local file="$1" content
  [ -f "$file" ] && [ ! -L "$file" ] || return 1
  content="$(grep -v '^[[:space:]]*\(#\|$\)' "$file" 2>/dev/null || true)"
  [ "$content" = "org.gnome.Terminal.desktop" ]
}

# Detect the Vitals GPU utilization/usage sensor following Vitals' own precedence:
# 1. NVIDIA proprietary driver (nvidia-smi active -> ignores sysfs DRM -> _gpu#1_utilization_)
# 2. AMD amdgpu via sysfs DRM (vendor 0x1002 + gpu_busy_percent -> _gpu#<n>_usage_)
# 3. Intel (0x8086) and other drivers have no GPU usage sensor in Vitals -> empty output
_gnome_vitals_gpu_sensor() {
  if command -v nvidia-smi >/dev/null 2>&1; then
    local nvidia_out
    if nvidia_out="$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null)"; then
      nvidia_out="$(printf '%s\n' "$nvidia_out" | head -n1 | tr -d '[:space:]')"
      if [ -n "$nvidia_out" ]; then
        printf '%s\n' "_gpu#1_utilization_"
        return 0
      fi
    fi
  fi

  local drm_root="${GNOME_DRM_SYSFS_ROOT:-/sys/class/drm}"
  local i drm_index=0 vendor_file busy_file vendor
  for i in 0 1 2 3 4 5 6 7 8 9; do
    vendor_file="$drm_root/card${i}/device/vendor"
    [ -r "$vendor_file" ] || continue
    drm_index=$((drm_index + 1))
    vendor="$(tr -d '[:space:]' <"$vendor_file" 2>/dev/null || true)"
    busy_file="$drm_root/card${i}/device/gpu_busy_percent"
    if [ "${vendor,,}" = "0x1002" ] && [ -r "$busy_file" ]; then
      printf '%s\n' "_gpu#${drm_index}_usage_"
      return 0
    fi
  done
  return 0
}

_gnome_expected_gtk_theme() {
  if [ -d /usr/share/themes/Yaru-dark ]; then
    printf '%s\n' "Yaru-dark"
  elif [ -d /usr/share/themes/Adwaita-dark ]; then
    printf '%s\n' "Adwaita-dark"
  fi
}

_gnome_wallpaper_paths() {
  local dir="$HOME/.local/share/backgrounds"
  printf '%s\n' \
    "$dir/ayu-dark-01.jpg" \
    "$dir/ayu-dark-02.jpg" \
    "$dir/ayu-dark-03.jpg"
}

_gnome_wallpaper_path() {
  printf '%s\n' "$HOME/.local/share/backgrounds/ayu-dark-slideshow.xml"
}

_gnome_wallpaper_uri() {
  printf 'file://%s\n' "$(_gnome_wallpaper_path)"
}

_gnome_vitals_expected_hot_sensors() {
  local gpu_sensor="${1:-}"
  if [ -n "$gpu_sensor" ]; then
    printf "['_processor_usage_', '%s', '_memory_usage_', '_temperature_processor_0_', '__network-rx_max__']\n" "$gpu_sensor"
  else
    printf "['_processor_usage_', '_memory_usage_', '_temperature_processor_0_', '__network-rx_max__']\n"
  fi
}

gnome_sync() {
  profile_active gnome || return 0
  if [ "${SKIP_GNOME:-false}" = "true" ]; then
    ui_info "Skipping GNOME setup (--skip-gnome)."
    return 0
  fi
  if ! is_gnome_env || ! has_dbus_session; then
    ui_info "GNOME or DBus session not active; skipping GNOME setup."
    return 0
  fi

  ui_section "GNOME Desktop"
  local rc=0

  # 1. Install gext via uv
  if ! command -v gext >/dev/null 2>&1; then
    if command -v uv >/dev/null 2>&1; then
      ui_step "Install gnome-extensions-cli (gext)"
      if uv tool install gnome-extensions-cli; then
        export PATH="$HOME/.local/bin:$PATH"
      else
        ui_err "Failed to install gnome-extensions-cli via uv"
        return 1
      fi
    else
      ui_err "uv is not installed (required for gext)"
      return 1
    fi
  else
    ui_ok "gext already installed"
  fi

  # 2. Install & enable extensions
  local declared=() uuid failed=()
  while IFS= read -r uuid; do
    [ -n "$uuid" ] && declared+=("$uuid")
  done < <(_gnome_declared_extensions)

  ui_step "Install & enable GNOME Shell extensions (${#declared[@]})"
  for uuid in "${declared[@]}"; do
    if ! _gnome_ext_installed "$uuid"; then
      printf '  -> install %s\n' "$uuid"
      if ! gext install "$uuid"; then
        ui_err "Failed to install GNOME extension: $uuid"
        failed+=("$uuid")
        continue
      fi
    fi
    if ! _gnome_ext_enabled "$uuid"; then
      printf '  -> enable %s\n' "$uuid"
      if ! gext enable "$uuid"; then
        ui_err "Failed to enable GNOME extension: $uuid"
        failed+=("$uuid")
      fi
    fi
  done
  [ "${#failed[@]}" -eq 0 ] || rc=1

  # 3. Clear distro-specific built-in terminal shortcut and reset custom-keybindings
  #    before loading dconf so gsd-media-keys re-grabs <Control><Alt>t live without
  #    requiring a service restart (gsd-media-keys sets RefuseManualStart/Stop=true).
  if _gnome_schema_has_key org.gnome.settings-daemon.plugins.media-keys terminal; then
    local current_binding
    current_binding="$(gsettings get org.gnome.settings-daemon.plugins.media-keys terminal 2>/dev/null || true)"
    if [ "$current_binding" != "@as []" ] && [ "$current_binding" != "[]" ]; then
      ui_step "Disable built-in GNOME terminal shortcut"
      gsettings set org.gnome.settings-daemon.plugins.media-keys terminal "[]" || rc=1
    fi
  fi

  if _gnome_schema_has_key org.gnome.settings-daemon.plugins.media-keys custom-keybindings; then
    gsettings set org.gnome.settings-daemon.plugins.media-keys custom-keybindings "[]" || rc=1
  fi

  # 4. Load curated hardware-agnostic dconf subtrees and GPU-dependent Vitals settings
  local vitals_changed=false
  if command -v dconf >/dev/null 2>&1; then
    local dconf_dir="$REPO_ROOT/desktop/gnome/dconf"
    ui_step "Apply curated GNOME dconf settings"
    dconf load /org/gnome/desktop/interface/ <"$dconf_dir/interface.dconf" || rc=1
    dconf load /org/gnome/desktop/wm/preferences/ <"$dconf_dir/wm-preferences.dconf" || rc=1
    dconf load /org/gnome/shell/extensions/ <"$dconf_dir/extensions.dconf" || rc=1
    dconf load /org/gnome/settings-daemon/plugins/media-keys/ <"$dconf_dir/media-keys.dconf" || rc=1

    local gpu_sensor expected_show_gpu expected_hot_sensors cur_show_gpu cur_hot_sensors
    gpu_sensor="$(_gnome_vitals_gpu_sensor)"
    if [ -n "$gpu_sensor" ]; then
      expected_show_gpu="true"
    else
      expected_show_gpu="false"
    fi
    expected_hot_sensors="$(_gnome_vitals_expected_hot_sensors "$gpu_sensor")"
    cur_show_gpu="$(dconf read /org/gnome/shell/extensions/vitals/show-gpu 2>/dev/null || true)"
    cur_hot_sensors="$(dconf read /org/gnome/shell/extensions/vitals/hot-sensors 2>/dev/null || true)"
    if [ "$cur_hot_sensors" != "$expected_hot_sensors" ] || [ "$cur_show_gpu" != "$expected_show_gpu" ]; then
      if [ -n "$gpu_sensor" ]; then
        ui_step "Configure Vitals GPU sensor ($gpu_sensor)"
      else
        ui_step "Disable Vitals GPU sensor (no supported GPU utilization sensor)"
      fi
      dconf write /org/gnome/shell/extensions/vitals/hot-sensors "$expected_hot_sensors" || rc=1
      dconf write /org/gnome/shell/extensions/vitals/show-gpu "$expected_show_gpu" || rc=1
      vitals_changed=true
    fi

    local expected_gtk_theme cur_gtk_theme
    expected_gtk_theme="$(_gnome_expected_gtk_theme)"
    if [ -n "$expected_gtk_theme" ] && _gnome_schema_has_key org.gnome.desktop.interface gtk-theme; then
      cur_gtk_theme="$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null || true)"
      if [ "$cur_gtk_theme" != "'${expected_gtk_theme}'" ]; then
        ui_step "Set GNOME GTK theme ($expected_gtk_theme)"
        gsettings set org.gnome.desktop.interface gtk-theme "$expected_gtk_theme" || rc=1
      fi
    fi

    if _gnome_schema_has_key org.gnome.desktop.interface accent-color; then
      local cur_accent
      cur_accent="$(gsettings get org.gnome.desktop.interface accent-color 2>/dev/null || true)"
      if [ "$cur_accent" != "'yellow'" ]; then
        ui_step "Set GNOME accent color (yellow)"
        gsettings set org.gnome.desktop.interface accent-color yellow || rc=1
      fi
    fi

    if [ -f "$HOME/.local/share/themes/Ayu-Dark/gnome-shell/gnome-shell.css" ]; then
      local cur_shell_theme
      cur_shell_theme="$(dconf read /org/gnome/shell/extensions/user-theme/name 2>/dev/null || true)"
      if [ "$cur_shell_theme" != "'Ayu-Dark'" ]; then
        ui_step "Set GNOME Shell user-theme (Ayu-Dark)"
        dconf write /org/gnome/shell/extensions/user-theme/name "'Ayu-Dark'" || rc=1
      fi
    fi

    local wp_path wp_uri cur_bg cur_bg_dark cur_bg_opts cur_ss
    wp_path="$(_gnome_wallpaper_path)"
    if [ -f "$wp_path" ]; then
      wp_uri="$(_gnome_wallpaper_uri)"
      cur_bg="$(gsettings get org.gnome.desktop.background picture-uri 2>/dev/null || true)"
      cur_bg_dark="$(gsettings get org.gnome.desktop.background picture-uri-dark 2>/dev/null || true)"
      cur_bg_opts="$(gsettings get org.gnome.desktop.background picture-options 2>/dev/null || true)"
      if [ "$cur_bg" != "'${wp_uri}'" ] || [ "$cur_bg_dark" != "'${wp_uri}'" ] || [ "$cur_bg_opts" != "'zoom'" ]; then
        ui_step "Set GNOME wallpaper slideshow ($wp_path)"
        gsettings set org.gnome.desktop.background picture-uri "$wp_uri" || rc=1
        gsettings set org.gnome.desktop.background picture-uri-dark "$wp_uri" || rc=1
        gsettings set org.gnome.desktop.background picture-options zoom || rc=1
      fi

      if _gnome_schema_has_key org.gnome.desktop.screensaver picture-uri; then
        cur_ss="$(gsettings get org.gnome.desktop.screensaver picture-uri 2>/dev/null || true)"
        if [ "$cur_ss" != "'${wp_uri}'" ]; then
          ui_step "Set GNOME lockscreen wallpaper ($wp_path)"
          gsettings set org.gnome.desktop.screensaver picture-uri "$wp_uri" || rc=1
        fi
      fi
    fi
  else
    ui_err "dconf is not installed"
    rc=1
  fi

  # 5. Align legacy GNOME default terminal and prevent gnome-terminal from overriding XDG list
  local kitty_bin=""
  if kitty_bin="$(_gnome_kitty_bin)" && _gnome_schema_has_key org.gnome.desktop.default-applications.terminal exec; then
    local cur_exec cur_arg
    cur_exec="$(gsettings get org.gnome.desktop.default-applications.terminal exec 2>/dev/null || true)"
    cur_arg="$(gsettings get org.gnome.desktop.default-applications.terminal exec-arg 2>/dev/null || true)"
    if [ "$cur_exec" != "'${kitty_bin}'" ] || [ "$cur_arg" != "'--'" ]; then
      ui_step "Set GNOME default terminal ($kitty_bin)"
      gsettings set org.gnome.desktop.default-applications.terminal exec "$kitty_bin" || rc=1
      gsettings set org.gnome.desktop.default-applications.terminal exec-arg "--" || rc=1
    fi
  fi

  if _gnome_schema_has_key org.gnome.Terminal.Legacy.Settings always-check-default-terminal; then
    local check_default
    check_default="$(gsettings get org.gnome.Terminal.Legacy.Settings always-check-default-terminal 2>/dev/null || true)"
    if [ "$check_default" != "false" ]; then
      ui_step "Disable GNOME Terminal default-terminal check"
      gsettings set org.gnome.Terminal.Legacy.Settings always-check-default-terminal false || rc=1
    fi
  fi

  local override_file
  while IFS= read -r override_file; do
    [ -n "$override_file" ] || continue
    if _gnome_is_gnome_terminal_xdg_override "$override_file"; then
      ui_step "Remove GNOME Terminal XDG override ($override_file)"
      rm -f "$override_file" || rc=1
    fi
  done < <(_gnome_shadowing_xdg_terminal_lists)

  # 6. Refresh desktop entries and reload run-or-raise shortcuts
  if command -v update-desktop-database >/dev/null 2>&1 && [ -d "$HOME/.local/share/applications" ]; then
    ui_step "Update desktop database"
    update-desktop-database "$HOME/.local/share/applications" || rc=1
  fi

  if command -v gnome-extensions >/dev/null 2>&1 && gnome-extensions info run-or-raise@edvard.cz >/dev/null 2>&1; then
    ui_step "Reload run-or-raise shortcuts"
    gnome-extensions disable run-or-raise@edvard.cz || true
    gnome-extensions enable run-or-raise@edvard.cz || rc=1
  fi

  if [ "$vitals_changed" = true ] && command -v gnome-extensions >/dev/null 2>&1 && _gnome_ext_enabled Vitals@CoreCoding.com; then
    ui_step "Reload Vitals panel sensors"
    gnome-extensions disable Vitals@CoreCoding.com || true
    gnome-extensions enable Vitals@CoreCoding.com || rc=1
  fi

  return "$rc"
}

gnome_doctor() {
  profile_active gnome || return 0
  if [ "${SKIP_GNOME:-false}" = "true" ]; then
    ui_info "GNOME checks skipped (--skip-gnome)."
    return 0
  fi
  if ! is_gnome_env || ! has_dbus_session; then
    ui_info "GNOME or DBus session not active; skipping GNOME checks."
    return 0
  fi

  ui_step "GNOME Desktop"
  local issues=0 extras=0

  if ! command -v gext >/dev/null 2>&1; then
    ui_err "gext is not installed"
    issues=$((issues + 1))
  fi

  local declared=() installed=() uuid inst found
  while IFS= read -r uuid; do [ -n "$uuid" ] && declared+=("$uuid"); done < <(_gnome_declared_extensions)
  while IFS= read -r uuid; do [ -n "$uuid" ] && installed+=("$uuid"); done < <(_gnome_user_installed_extensions)

  for uuid in "${declared[@]}"; do
    if ! _gnome_ext_installed "$uuid"; then
      ui_err "Missing GNOME extension: $uuid"
      issues=$((issues + 1))
    elif ! _gnome_ext_enabled "$uuid"; then
      ui_err "Disabled GNOME extension: $uuid"
      issues=$((issues + 1))
    fi
  done

  for inst in "${installed[@]}"; do
    found=false
    for uuid in "${declared[@]}"; do
      [ "$inst" = "$uuid" ] && {
        found=true; break
      }
    done
    if [ "$found" = false ]; then
      ui_extra "gnome extension (user): $inst"
      extras=$((extras + 1))
    fi
  done

  if command -v dconf >/dev/null 2>&1; then
    local gpu_sensor expected_show_gpu expected_hot_sensors cur_show_gpu cur_hot_sensors
    gpu_sensor="$(_gnome_vitals_gpu_sensor)"
    if [ -n "$gpu_sensor" ]; then
      expected_show_gpu="true"
    else
      expected_show_gpu="false"
    fi
    expected_hot_sensors="$(_gnome_vitals_expected_hot_sensors "$gpu_sensor")"
    cur_show_gpu="$(dconf read /org/gnome/shell/extensions/vitals/show-gpu 2>/dev/null || true)"
    cur_hot_sensors="$(dconf read /org/gnome/shell/extensions/vitals/hot-sensors 2>/dev/null || true)"
    if [ "$cur_show_gpu" != "$expected_show_gpu" ] || [ "$cur_hot_sensors" != "$expected_hot_sensors" ]; then
      ui_err "Vitals GPU sensors do not match detected GPU (show-gpu=${cur_show_gpu:-unset}, expected=${expected_show_gpu}; hot-sensors=${cur_hot_sensors:-unset}, expected=${expected_hot_sensors})"
      issues=$((issues + 1))
    fi

    local expected_gtk_theme cur_gtk_theme
    expected_gtk_theme="$(_gnome_expected_gtk_theme)"
    if [ -n "$expected_gtk_theme" ] && _gnome_schema_has_key org.gnome.desktop.interface gtk-theme; then
      cur_gtk_theme="$(gsettings get org.gnome.desktop.interface gtk-theme 2>/dev/null || true)"
      if [ "$cur_gtk_theme" != "'${expected_gtk_theme}'" ]; then
        ui_err "GNOME GTK theme is ${cur_gtk_theme:-unset} (expected '${expected_gtk_theme}')"
        issues=$((issues + 1))
      fi
    fi

    if _gnome_schema_has_key org.gnome.desktop.interface accent-color; then
      local cur_accent
      cur_accent="$(gsettings get org.gnome.desktop.interface accent-color 2>/dev/null || true)"
      if [ "$cur_accent" != "'yellow'" ]; then
        ui_err "GNOME accent color is ${cur_accent:-unset} (expected 'yellow')"
        issues=$((issues + 1))
      fi
    fi

    local font_spec schema key expected cur_font
    for font_spec in \
      "org.gnome.desktop.interface|font-name|'Geist 11'" \
      "org.gnome.desktop.interface|document-font-name|'Geist 11'" \
      "org.gnome.desktop.interface|monospace-font-name|'CommitMono Nerd Font Mono 12'" \
      "org.gnome.desktop.wm.preferences|titlebar-font|'Geist Bold 11'"; do
      IFS='|' read -r schema key expected <<<"$font_spec"
      if _gnome_schema_has_key "$schema" "$key"; then
        cur_font="$(gsettings get "$schema" "$key" 2>/dev/null || true)"
        if [ "$cur_font" != "$expected" ]; then
          ui_err "GNOME font ${key} is ${cur_font:-unset} (expected ${expected})"
          issues=$((issues + 1))
        fi
      fi
    done

    if [ -f "$HOME/.local/share/themes/Ayu-Dark/gnome-shell/gnome-shell.css" ]; then
      local cur_shell_theme
      cur_shell_theme="$(dconf read /org/gnome/shell/extensions/user-theme/name 2>/dev/null || true)"
      if [ "$cur_shell_theme" != "'Ayu-Dark'" ]; then
        ui_err "GNOME Shell user-theme is ${cur_shell_theme:-unset} (expected 'Ayu-Dark')"
        issues=$((issues + 1))
      fi
    fi

    local wp_path wp_uri bg_path cur_bg cur_bg_dark cur_bg_opts cur_ss
    wp_path="$(_gnome_wallpaper_path)"
    if [ ! -f "$wp_path" ]; then
      ui_err "Missing GNOME wallpaper slideshow: $wp_path"
      issues=$((issues + 1))
    else
      while IFS= read -r bg_path; do
        [ -n "$bg_path" ] || continue
        if [ ! -f "$bg_path" ]; then
          ui_err "Missing GNOME wallpaper image: $bg_path"
          issues=$((issues + 1))
        fi
      done < <(_gnome_wallpaper_paths)

      wp_uri="$(_gnome_wallpaper_uri)"
      cur_bg="$(gsettings get org.gnome.desktop.background picture-uri 2>/dev/null || true)"
      cur_bg_dark="$(gsettings get org.gnome.desktop.background picture-uri-dark 2>/dev/null || true)"
      cur_bg_opts="$(gsettings get org.gnome.desktop.background picture-options 2>/dev/null || true)"
      if [ "$cur_bg" != "'${wp_uri}'" ] || [ "$cur_bg_dark" != "'${wp_uri}'" ] || [ "$cur_bg_opts" != "'zoom'" ]; then
        ui_err "GNOME wallpaper does not match $wp_uri"
        issues=$((issues + 1))
      fi
      if _gnome_schema_has_key org.gnome.desktop.screensaver picture-uri; then
        cur_ss="$(gsettings get org.gnome.desktop.screensaver picture-uri 2>/dev/null || true)"
        if [ "$cur_ss" != "'${wp_uri}'" ]; then
          ui_err "GNOME lockscreen wallpaper does not match $wp_uri"
          issues=$((issues + 1))
        fi
      fi
    fi
  fi

  if _gnome_schema_has_key org.gnome.settings-daemon.plugins.media-keys terminal; then
    local current_binding
    current_binding="$(gsettings get org.gnome.settings-daemon.plugins.media-keys terminal 2>/dev/null || true)"
    if [ "$current_binding" != "@as []" ] && [ "$current_binding" != "[]" ]; then
      ui_err "Built-in GNOME terminal shortcut is active ($current_binding; conflicts with custom terminal keybinding)"
      issues=$((issues + 1))
    fi
  fi

  local kitty_bin=""
  if kitty_bin="$(_gnome_kitty_bin)" && _gnome_schema_has_key org.gnome.desktop.default-applications.terminal exec; then
    local cur_exec cur_arg
    cur_exec="$(gsettings get org.gnome.desktop.default-applications.terminal exec 2>/dev/null || true)"
    cur_arg="$(gsettings get org.gnome.desktop.default-applications.terminal exec-arg 2>/dev/null || true)"
    if [ "$cur_exec" != "'${kitty_bin}'" ] || [ "$cur_arg" != "'--'" ]; then
      ui_err "GNOME default terminal does not match Kitty (exec=${cur_exec}, exec-arg=${cur_arg})"
      issues=$((issues + 1))
    fi
  fi

  if _gnome_schema_has_key org.gnome.Terminal.Legacy.Settings always-check-default-terminal; then
    local check_default
    check_default="$(gsettings get org.gnome.Terminal.Legacy.Settings always-check-default-terminal 2>/dev/null || true)"
    if [ "$check_default" != "false" ]; then
      ui_err "GNOME Terminal default-terminal check is enabled (always-check-default-terminal=$check_default)"
      issues=$((issues + 1))
    fi
  fi

  local override_file first_entry
  while IFS= read -r override_file; do
    [ -n "$override_file" ] || continue
    if _gnome_is_gnome_terminal_xdg_override "$override_file"; then
      ui_err "GNOME Terminal XDG override shadows ~/.config/xdg-terminals.list: $override_file"
      issues=$((issues + 1))
    else
      first_entry="$(grep -v '^[[:space:]]*\(#\|$\)' "$override_file" 2>/dev/null | head -n1 || true)"
      if [ "$first_entry" != "kitty.desktop" ]; then
        ui_warn "Desktop XDG terminal list overrides ~/.config/xdg-terminals.list: $override_file"
      fi
    fi
  done < <(_gnome_shadowing_xdg_terminal_lists)

  if [ "$issues" -eq 0 ] && [ "$extras" -eq 0 ]; then
    ui_ok "GNOME extensions and terminal defaults match active profile"
  elif [ "$issues" -eq 0 ]; then
    ui_ok "All ${#declared[@]} GNOME extensions installed & enabled and terminal defaults configured ($extras extra)"
  fi

  if [ "${DOCTOR_STRICT:-false}" = "true" ] && [ "$extras" -gt 0 ]; then
    issues=$((issues + extras))
  fi
  return "$issues"
}

gnome_prune() {
  profile_active gnome || return 0
  if ! is_gnome_env || ! has_dbus_session; then
    ui_info "GNOME or DBus session not active; skipping GNOME prune."
    return 0
  fi

  ui_step "GNOME user extension extras"
  if ! command -v gext >/dev/null 2>&1; then
    ui_info "gext is not installed; skipping."
    return 0
  fi

  local declared=() installed=() extras=() uuid inst found
  while IFS= read -r uuid; do [ -n "$uuid" ] && declared+=("$uuid"); done < <(_gnome_declared_extensions)
  while IFS= read -r uuid; do [ -n "$uuid" ] && installed+=("$uuid"); done < <(_gnome_user_installed_extensions)

  for inst in "${installed[@]}"; do
    found=false
    for uuid in "${declared[@]}"; do
      [ "$inst" = "$uuid" ] && {
        found=true; break
      }
    done
    [ "$found" = false ] && extras+=("$inst")
  done

  if [ "${#extras[@]}" -eq 0 ]; then
    ui_ok "No undeclared user GNOME extensions to prune"
    return 0
  fi

  local selected=() item
  while IFS= read -r item; do
    [ -n "$item" ] && selected+=("$item")
  done < <(ui_choose_multi "Select user GNOME extensions to uninstall" "${extras[@]}")

  if [ "${#selected[@]}" -eq 0 ]; then
    ui_info "No GNOME extensions selected."
    return 0
  fi

  local rc=0
  for item in "${selected[@]}"; do
    gext uninstall "$item" || rc=1
  done
  return "$rc"
}
