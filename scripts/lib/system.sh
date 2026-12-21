#!/usr/bin/env bash
# System packages, services (Tailscale, Docker), and default shell.

_system_detect_pm() {
  if command -v apt-get >/dev/null 2>&1; then
    echo "apt"
  elif command -v dnf >/dev/null 2>&1; then
    echo "dnf"
  elif command -v pacman >/dev/null 2>&1; then
    echo "pacman"
  else
    echo "unknown"
  fi
}

_system_apt_installed() {
  local status
  status="$(dpkg-query -W -f='${Status}\n' "$1" 2>/dev/null || true)"
  [ "$status" = "install ok installed" ]
}

_system_has_libfuse2() {
  local ldconfig_bin="" out
  if command -v ldconfig >/dev/null 2>&1; then
    ldconfig_bin="$(command -v ldconfig)"
  elif [ -x /sbin/ldconfig ]; then
    ldconfig_bin="/sbin/ldconfig"
  elif [ -x /usr/sbin/ldconfig ]; then
    ldconfig_bin="/usr/sbin/ldconfig"
  fi
  [ -n "$ldconfig_bin" ] || return 1
  out="$("$ldconfig_bin" -p 2>/dev/null || true)"
  case "$out" in
    *libfuse.so.2*) return 0 ;;
    *) return 1 ;;
  esac
}

_system_find_udevadm() {
  if command -v udevadm >/dev/null 2>&1; then
    command -v udevadm
  elif [ -x /sbin/udevadm ]; then
    echo "/sbin/udevadm"
  elif [ -x /usr/sbin/udevadm ]; then
    echo "/usr/sbin/udevadm"
  else
    return 1
  fi
}

_system_sync_udev_rules() {
  if [ "${SKIP_DESKTOP_APPS:-false}" = "true" ]; then
    return 0
  fi

  local src="$REPO_ROOT/system/udev/20-hw1.rules"
  local dst="/etc/udev/rules.d/20-hw1.rules"
  if [ ! -f "$src" ]; then
    ui_err "Missing udev rules template: $src"
    return 1
  fi

  if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
    ui_ok "Ledger udev rules already installed"
    return 0
  fi

  ui_step "Install Ledger USB udev rules ($dst)"
  if ! sudo install -D -m 644 "$src" "$dst"; then
    ui_err "Failed to install Ledger udev rules to $dst"
    return 1
  fi

  local udevadm_bin=""
  if [ -S /run/udev/control ] && udevadm_bin="$(_system_find_udevadm)"; then
    if ! sudo "$udevadm_bin" control --reload-rules || ! sudo "$udevadm_bin" trigger; then
      ui_warn "Failed to reload udev rules (a reboot or replug may be required)"
    fi
  fi
  return 0
}

_system_find_zsh() {
  local raw resolved candidate
  raw="$(command -v zsh 2>/dev/null || true)"
  resolved="$(readlink -f "$raw" 2>/dev/null || true)"
  for candidate in /usr/bin/zsh /bin/zsh "$resolved" "$raw"; do
    if [ -n "$candidate" ] && [ -x "$candidate" ] && grep -qx "$candidate" /etc/shells 2>/dev/null; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

system_sync() {
  ui_section "System Packages & Services"

  local pm current_user failed=0
  pm="$(_system_detect_pm)"
  current_user="${USER:-$(id -un)}"

  case "$pm" in
    apt)
      local req_pkgs=(
        zsh git curl wget ca-certificates gnupg openssh-client
        build-essential cmake pkg-config flatpak fontconfig unzip zip xz-utils
      )
      if profile_active gnome && [ "${SKIP_GNOME:-false}" != "true" ]; then
        req_pkgs+=(python3-nautilus)
      fi
      local missing=() pkg need_libfuse2=false
      for pkg in "${req_pkgs[@]}"; do
        if ! _system_apt_installed "$pkg"; then
          missing+=("$pkg")
        fi
      done
      if ! _system_apt_installed libfuse2t64 && ! _system_apt_installed libfuse2; then
        need_libfuse2=true
      fi
      if [ "${#missing[@]}" -gt 0 ] || [ "$need_libfuse2" = true ]; then
        sudo apt-get update
        if [ "$need_libfuse2" = true ]; then
          if apt-cache show libfuse2t64 >/dev/null 2>&1; then
            missing+=(libfuse2t64)
          else
            missing+=(libfuse2)
          fi
        fi
        ui_step "Install missing apt packages (${#missing[@]})"
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing[@]}"
      else
        ui_ok "Base apt packages already installed"
      fi

      if ! command -v tailscale >/dev/null 2>&1; then
        ui_step "Install Tailscale (tailscale.com)"
        curl -fsSL https://tailscale.com/install.sh | sh
      else
        ui_ok "tailscale already installed"
      fi

      if profile_active dev; then
        if ! command -v docker >/dev/null 2>&1; then
          ui_step "Install Docker (get.docker.com)"
          curl -fsSL https://get.docker.com | sudo sh
        else
          ui_ok "docker already installed"
        fi
      fi
      ;;

    dnf)
      local req_pkgs=(
        zsh git curl wget ca-certificates gnupg2 openssh-clients
        cmake pkgconf-pkg-config flatpak fuse-libs fontconfig unzip zip xz
      )
      if profile_active gnome && [ "${SKIP_GNOME:-false}" != "true" ]; then
        req_pkgs+=(nautilus-python)
      fi
      local missing=() pkg
      for pkg in "${req_pkgs[@]}"; do
        if ! rpm -q --whatprovides "$pkg" >/dev/null 2>&1; then
          missing+=("$pkg")
        fi
      done
      if ! command -v gcc >/dev/null 2>&1 || ! command -v make >/dev/null 2>&1; then
        missing+=("@development-tools")
      fi
      if [ "${#missing[@]}" -gt 0 ]; then
        ui_step "Install missing dnf packages (${#missing[@]})"
        sudo dnf install -y "${missing[@]}"
      else
        ui_ok "Base dnf packages already installed"
      fi

      if ! command -v tailscale >/dev/null 2>&1; then
        ui_step "Install Tailscale (tailscale.com)"
        curl -fsSL https://tailscale.com/install.sh | sh
      else
        ui_ok "tailscale already installed"
      fi

      if profile_active dev; then
        if ! command -v docker >/dev/null 2>&1; then
          ui_step "Install Docker (get.docker.com)"
          curl -fsSL https://get.docker.com | sudo sh
        else
          ui_ok "docker already installed"
        fi
      fi
      ;;

    pacman)
      local req_pkgs=(
        zsh git curl wget ca-certificates gnupg openssh
        cmake pkgconf flatpak fuse2 fontconfig unzip zip tailscale
      )
      if profile_active dev; then
        req_pkgs+=(docker docker-compose)
      fi
      if profile_active gnome && [ "${SKIP_GNOME:-false}" != "true" ]; then
        req_pkgs+=(python-nautilus)
      fi
      local missing=() pkg
      for pkg in "${req_pkgs[@]}"; do
        if ! pacman -Qq "$pkg" >/dev/null 2>&1; then
          missing+=("$pkg")
        fi
      done
      if ! pacman -Qq base-devel >/dev/null 2>&1 && { ! command -v gcc >/dev/null 2>&1 || ! command -v make >/dev/null 2>&1; }; then
        missing+=(base-devel)
      fi
      if [ "${#missing[@]}" -gt 0 ]; then
        ui_step "Install missing pacman packages (${#missing[@]})"
        sudo pacman -Syu --noconfirm --needed "${missing[@]}"
      else
        ui_ok "Base pacman packages already installed"
      fi
      ;;

    *)
      ui_err "Unsupported package manager (expected apt-get, dnf, or pacman)."
      return 1
      ;;
  esac

  # Services & groups
  if has_systemd && systemctl list-unit-files tailscaled.service >/dev/null 2>&1; then
    if ! systemctl is-enabled tailscaled.service >/dev/null 2>&1; then
      ui_step "Enable tailscaled.service"
      sudo systemctl enable --now tailscaled.service || failed=1
    fi
  fi

  if profile_active dev && command -v docker >/dev/null 2>&1; then
    if getent group docker >/dev/null 2>&1 && ! id -nG "$current_user" | grep -qw docker; then
      ui_step "Add $current_user to docker group (re-login required)"
      sudo usermod -aG docker "$current_user" || failed=1
    fi
    if has_systemd && systemctl list-unit-files docker.service >/dev/null 2>&1; then
      if [ "${ENABLE_DOCKER:-true}" = "true" ]; then
        if ! systemctl is-enabled docker.service >/dev/null 2>&1; then
          ui_step "Enable docker.service"
          sudo systemctl enable --now docker.service || failed=1
        fi
      else
        ui_info "ENABLE_DOCKER=false; leaving docker.service unchanged."
      fi
    fi
  fi

  # Ledger USB udev rules
  _system_sync_udev_rules || failed=1

  # Default shell -> zsh
  if command -v zsh >/dev/null 2>&1; then
    local zsh_path current_shell
    if zsh_path="$(_system_find_zsh)"; then
      current_shell="$(getent passwd "$current_user" | cut -d: -f7)"
      case "$current_shell" in
        */zsh)
          ui_ok "Default shell is already $current_shell"
          ;;
        *)
          ui_step "Set default shell to $zsh_path"
          if ! sudo usermod -s "$zsh_path" "$current_user" && ! sudo chsh -s "$zsh_path" "$current_user"; then
            ui_err "Failed to change default shell to $zsh_path"
            failed=1
          fi
          ;;
      esac
    else
      ui_err "zsh is installed, but no executable zsh path is listed in /etc/shells"
      failed=1
    fi
  else
    ui_err "zsh is not installed"
    failed=1
  fi

  return "$failed"
}

system_doctor() {
  ui_step "System packages & services"
  local issues=0 current_user
  current_user="${USER:-$(id -un)}"

  local core_cmds=(zsh git curl ssh-keygen flatpak tailscale fc-cache gcc make cmake)
  local cmd
  for cmd in "${core_cmds[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      ui_err "Missing core command: $cmd"
      issues=$((issues + 1))
    fi
  done

  if ! _system_has_libfuse2; then
    ui_err "Missing FUSE2 library: libfuse.so.2 (required for AppImages)"
    issues=$((issues + 1))
  fi

  if [ "${SKIP_DESKTOP_APPS:-false}" != "true" ]; then
    local udev_src="$REPO_ROOT/system/udev/20-hw1.rules"
    local udev_dst="/etc/udev/rules.d/20-hw1.rules"
    if [ ! -f "$udev_dst" ]; then
      ui_err "Missing Ledger udev rules: $udev_dst"
      issues=$((issues + 1))
    elif [ -f "$udev_src" ] && ! cmp -s "$udev_src" "$udev_dst"; then
      ui_err "Ledger udev rules drift: $udev_dst"
      issues=$((issues + 1))
    fi
  fi

  local current_shell
  current_shell="$(getent passwd "$current_user" | cut -d: -f7)"
  case "$current_shell" in
    */zsh) ;;
    *)
      ui_err "Default shell is '$current_shell' (expected zsh)"
      issues=$((issues + 1))
      ;;
  esac

  if has_systemd && systemctl list-unit-files tailscaled.service >/dev/null 2>&1; then
    if ! systemctl is-enabled tailscaled.service >/dev/null 2>&1; then
      ui_err "tailscaled.service is not enabled"
      issues=$((issues + 1))
    fi
  fi

  if profile_active dev; then
    if ! command -v docker >/dev/null 2>&1; then
      ui_err "Missing dev command: docker"
      issues=$((issues + 1))
    else
      if getent group docker >/dev/null 2>&1 && ! id -nG "$current_user" | grep -qw docker; then
        ui_err "User '$current_user' is not in the docker group"
        issues=$((issues + 1))
      fi
      if has_systemd && [ "${ENABLE_DOCKER:-true}" = "true" ] && systemctl list-unit-files docker.service >/dev/null 2>&1; then
        if ! systemctl is-enabled docker.service >/dev/null 2>&1; then
          ui_err "docker.service is not enabled"
          issues=$((issues + 1))
        fi
      fi
    fi
  fi

  if [ "$issues" -eq 0 ]; then
    ui_ok "System packages and services look good"
  fi
  return "$issues"
}
