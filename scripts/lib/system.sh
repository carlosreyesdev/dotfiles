#!/usr/bin/env bash
# System packages, services (Tailscale, Docker), Ghostty (best-effort), and default shell.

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

_system_install_ghostty_best_effort() {
  local pm="$1"
  if command -v ghostty >/dev/null 2>&1; then
    ui_ok "ghostty already installed"
    return 0
  fi

  case "$pm" in
    pacman)
      ui_step "Install ghostty (pacman, best-effort)"
      if ! sudo pacman -S --noconfirm --needed ghostty; then
        ui_warn "Could not install ghostty via pacman; install manually if desired."
      fi
      ;;
    apt)
      if apt-cache show ghostty >/dev/null 2>&1; then
        ui_step "Install ghostty (apt, best-effort)"
        if ! sudo DEBIAN_FRONTEND=noninteractive apt-get install -y ghostty; then
          ui_warn "Could not install ghostty via apt; install manually if desired."
        fi
      else
        ui_warn "ghostty is not available in configured apt repositories; install manually if desired."
      fi
      ;;
    dnf)
      if dnf info ghostty >/dev/null 2>&1; then
        ui_step "Install ghostty (dnf, best-effort)"
        if ! sudo dnf install -y ghostty; then
          ui_warn "Could not install ghostty via dnf; install manually if desired."
        fi
      else
        ui_warn "ghostty is not available in configured dnf repositories; install manually if desired."
      fi
      ;;
    *)
      ui_warn "ghostty auto-install unsupported on this distro; install manually if desired."
      ;;
  esac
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
        build-essential cmake pkg-config flatpak fontconfig unzip zip
      )
      local missing=() pkg
      for pkg in "${req_pkgs[@]}"; do
        if ! _system_apt_installed "$pkg"; then
          missing+=("$pkg")
        fi
      done
      if [ "${#missing[@]}" -gt 0 ]; then
        ui_step "Install missing apt packages (${#missing[@]})"
        sudo apt-get update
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
        cmake pkgconf-pkg-config flatpak fontconfig unzip zip
      )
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
        cmake pkgconf flatpak fontconfig unzip zip tailscale
      )
      if profile_active dev; then
        req_pkgs+=(docker docker-compose)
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

  # Best-effort native ghostty install (core)
  _system_install_ghostty_best_effort "$pm"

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

  if ! command -v ghostty >/dev/null 2>&1; then
    ui_warn "Optional terminal not installed: ghostty (best-effort)"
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
