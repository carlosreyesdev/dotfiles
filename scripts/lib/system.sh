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

_system_aur_helper() {
  if command -v paru >/dev/null 2>&1; then
    echo "paru"
  elif command -v yay >/dev/null 2>&1; then
    echo "yay"
  else
    return 1
  fi
}

_system_browser_arch() {
  case "$(uname -m)" in
    x86_64|amd64)  echo "amd64" ;;
    aarch64|arm64) echo "arm64" ;;
    *)             echo "unsupported" ;;
  esac
}

_system_dnf_repo_exists() {
  local repo_id="$1" out
  out="$(dnf repolist --all 2>/dev/null || true)"
  grep -Eq "^${repo_id}[[:space:]]" <<< "$out"
}

_system_dnf_enable_repo() {
  local repo_id="$1" out ver
  out="$(dnf repolist --enabled 2>/dev/null || true)"
  if grep -Eq "^${repo_id}[[:space:]]" <<< "$out"; then
    return 0
  fi
  ver="$(dnf --version 2>/dev/null || true)"
  case "${ver,,}" in
    *dnf5*)
      sudo dnf config-manager setopt "${repo_id}.enabled=1"
      ;;
    *)
      sudo dnf config-manager --set-enabled "$repo_id"
      ;;
  esac
}

_system_sync_browsers() {
  if [ "${SKIP_DESKTOP_APPS:-false}" = "true" ]; then
    return 0
  fi

  local pm="$1"
  local arch
  arch="$(_system_browser_arch)"
  if [ "$arch" = "unsupported" ]; then
    ui_warn "Skipping native browsers (unsupported architecture: $(uname -m))"
    return 0
  fi

  local failed=0
  case "$pm" in
    apt)
      local desired=(brave-browser)
      if [ "$arch" = "amd64" ]; then
        desired=(google-chrome-stable microsoft-edge-stable brave-browser)
      fi

      local missing=() pkg
      for pkg in "${desired[@]}"; do
        if ! _system_apt_installed "$pkg"; then
          missing+=("$pkg")
        fi
      done

      if [ "${#missing[@]}" -eq 0 ]; then
        ui_ok "Native browsers already installed (${desired[*]})"
        return 0
      fi

      sudo install -d -m 755 /usr/share/keyrings || return 1

      for pkg in "${missing[@]}"; do
        case "$pkg" in
          google-chrome-stable)
            if [ ! -f /etc/apt/sources.list.d/google-chrome.list ] && [ ! -f /etc/apt/sources.list.d/google-chrome.sources ]; then
              ui_step "Add Google Chrome apt repository"
              if curl -fsSL https://dl.google.com/linux/linux_signing_key.pub \
                | sudo gpg --batch --yes --dearmor -o /usr/share/keyrings/google-chrome.gpg; then
                sudo chmod 644 /usr/share/keyrings/google-chrome.gpg
                printf 'deb [arch=amd64 signed-by=/usr/share/keyrings/google-chrome.gpg] https://dl.google.com/linux/chrome/deb/ stable main\n' \
                  | sudo tee /etc/apt/sources.list.d/google-chrome.list >/dev/null
                sudo chmod 644 /etc/apt/sources.list.d/google-chrome.list
              else
                ui_err "Failed to configure Google Chrome apt repository"
                failed=1
              fi
            fi
            ;;
          microsoft-edge-stable)
            if [ ! -f /etc/apt/sources.list.d/microsoft-edge.list ] && [ ! -f /etc/apt/sources.list.d/microsoft-edge.sources ]; then
              ui_step "Add Microsoft Edge apt repository"
              if curl -fsSL https://packages.microsoft.com/keys/microsoft.asc \
                | sudo gpg --batch --yes --dearmor -o /usr/share/keyrings/microsoft-edge.gpg; then
                sudo chmod 644 /usr/share/keyrings/microsoft-edge.gpg
                printf 'deb [arch=amd64 signed-by=/usr/share/keyrings/microsoft-edge.gpg] https://packages.microsoft.com/repos/edge stable main\n' \
                  | sudo tee /etc/apt/sources.list.d/microsoft-edge.list >/dev/null
                sudo chmod 644 /etc/apt/sources.list.d/microsoft-edge.list
              else
                ui_err "Failed to configure Microsoft Edge apt repository"
                failed=1
              fi
            fi
            ;;
          brave-browser)
            if [ ! -f /etc/apt/sources.list.d/brave-browser-release.sources ] && [ ! -f /etc/apt/sources.list.d/brave-browser-release.list ]; then
              ui_step "Add Brave Browser apt repository"
              if sudo curl -fsSLo /usr/share/keyrings/brave-browser-archive-keyring.gpg \
                  https://brave-browser-apt-release.s3.brave.com/brave-browser-archive-keyring.gpg \
                && sudo curl -fsSLo /etc/apt/sources.list.d/brave-browser-release.sources \
                  https://brave-browser-apt-release.s3.brave.com/brave-browser.sources; then
                sudo chmod 644 /usr/share/keyrings/brave-browser-archive-keyring.gpg \
                  /etc/apt/sources.list.d/brave-browser-release.sources
              else
                ui_err "Failed to configure Brave Browser apt repository"
                failed=1
              fi
            fi
            ;;
        esac
      done

      [ "$failed" -eq 0 ] || return 1

      ui_step "Install native browsers (${missing[*]})"
      if ! sudo apt-get update || ! sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "${missing[@]}"; then
        ui_err "Failed to install native browsers (${missing[*]})"
        return 1
      fi
      ;;

    dnf)
      local desired=(brave-browser)
      if [ "$arch" = "amd64" ]; then
        desired=(google-chrome-stable microsoft-edge-stable brave-browser)
      fi

      local missing=() pkg
      for pkg in "${desired[@]}"; do
        if ! rpm -q "$pkg" >/dev/null 2>&1; then
          missing+=("$pkg")
        fi
      done

      if [ "${#missing[@]}" -eq 0 ]; then
        ui_ok "Native browsers already installed (${desired[*]})"
        return 0
      fi

      for pkg in "${missing[@]}"; do
        case "$pkg" in
          google-chrome-stable)
            if _system_dnf_repo_exists google-chrome; then
              if ! _system_dnf_enable_repo google-chrome; then
                ui_err "Failed to enable Google Chrome dnf repository"
                failed=1
              fi
            else
              ui_step "Add Google Chrome dnf repository"
              if sudo tee /etc/yum.repos.d/google-chrome.repo >/dev/null <<'EOF'
[google-chrome]
name=Google Chrome
baseurl=https://dl.google.com/linux/chrome/rpm/stable/x86_64
enabled=1
gpgcheck=1
gpgkey=https://dl.google.com/linux/linux_signing_key.pub
EOF
              then
                sudo chmod 644 /etc/yum.repos.d/google-chrome.repo
              else
                ui_err "Failed to configure Google Chrome dnf repository"
                failed=1
              fi
            fi
            ;;
          microsoft-edge-stable)
            if _system_dnf_repo_exists microsoft-edge; then
              if ! _system_dnf_enable_repo microsoft-edge; then
                ui_err "Failed to enable Microsoft Edge dnf repository"
                failed=1
              fi
            elif _system_dnf_repo_exists edge-yum; then
              if ! _system_dnf_enable_repo edge-yum; then
                ui_err "Failed to enable Microsoft Edge dnf repository (edge-yum)"
                failed=1
              fi
            else
              ui_step "Add Microsoft Edge dnf repository"
              if sudo rpm --import https://packages.microsoft.com/keys/microsoft.asc \
                && sudo tee /etc/yum.repos.d/microsoft-edge.repo >/dev/null <<'EOF'
[microsoft-edge]
name=Microsoft Edge
baseurl=https://packages.microsoft.com/yumrepos/edge
enabled=1
gpgcheck=1
gpgkey=https://packages.microsoft.com/keys/microsoft.asc
EOF
              then
                sudo chmod 644 /etc/yum.repos.d/microsoft-edge.repo
              else
                ui_err "Failed to configure Microsoft Edge dnf repository"
                failed=1
              fi
            fi
            ;;
          brave-browser)
            if _system_dnf_repo_exists brave-browser; then
              if ! _system_dnf_enable_repo brave-browser; then
                ui_err "Failed to enable Brave Browser dnf repository"
                failed=1
              fi
            else
              ui_step "Add Brave Browser dnf repository"
              if sudo curl -fsSLo /etc/yum.repos.d/brave-browser.repo \
                https://brave-browser-rpm-release.s3.brave.com/brave-browser.repo; then
                sudo chmod 644 /etc/yum.repos.d/brave-browser.repo
              else
                ui_err "Failed to configure Brave Browser dnf repository"
                failed=1
              fi
            fi
            ;;
        esac
      done

      [ "$failed" -eq 0 ] || return 1

      ui_step "Install native browsers (${missing[*]})"
      if ! sudo dnf install -y "${missing[@]}"; then
        ui_err "Failed to install native browsers (${missing[*]})"
        return 1
      fi
      ;;

    pacman)
      local desired=(brave-bin)
      if [ "$arch" = "amd64" ]; then
        desired=(google-chrome microsoft-edge-stable-bin brave-bin)
      fi

      local missing=() pkg
      for pkg in "${desired[@]}"; do
        if ! pacman -Qq "$pkg" >/dev/null 2>&1; then
          missing+=("$pkg")
        fi
      done

      if [ "${#missing[@]}" -eq 0 ]; then
        ui_ok "Native browsers already installed (${desired[*]})"
        return 0
      fi

      local aur_helper=""
      if aur_helper="$(_system_aur_helper)"; then
        ui_step "Install native browsers via ${aur_helper} (${missing[*]})"
        if ! "$aur_helper" -S --noconfirm --needed "${missing[@]}"; then
          ui_err "Failed to install native browsers via ${aur_helper} (${missing[*]})"
          return 1
        fi
      else
        ui_warn "No AUR helper (paru/yay) found; install native browsers manually from AUR: ${missing[*]}"
      fi
      ;;
  esac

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
        build-essential cmake pkg-config flatpak fontconfig unzip zip xz-utils xdg-utils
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
        cmake pkgconf-pkg-config flatpak fuse-libs fontconfig unzip zip xz xdg-utils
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
        cmake pkgconf flatpak fuse2 fontconfig unzip zip tailscale xdg-utils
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

  # Native desktop browsers (Chrome, Edge, Brave)
  _system_sync_browsers "$pm" || failed=1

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

  local core_cmds=(zsh git curl ssh-keygen flatpak tailscale fc-cache gcc make cmake xdg-settings)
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
    local browser_arch pm
    browser_arch="$(_system_browser_arch)"
    pm="$(_system_detect_pm)"
    local missing_browsers=()
    if [ "$browser_arch" = "amd64" ]; then
      if ! command -v google-chrome-stable >/dev/null 2>&1 && ! command -v google-chrome >/dev/null 2>&1; then
        missing_browsers+=("google-chrome-stable")
      fi
      if ! command -v microsoft-edge-stable >/dev/null 2>&1 && ! command -v microsoft-edge >/dev/null 2>&1; then
        missing_browsers+=("microsoft-edge-stable")
      fi
    fi
    if [ "$browser_arch" = "amd64" ] || [ "$browser_arch" = "arm64" ]; then
      if ! command -v brave-browser >/dev/null 2>&1 && ! command -v brave >/dev/null 2>&1; then
        missing_browsers+=("brave-browser")
      fi
    fi
    if [ "${#missing_browsers[@]}" -gt 0 ]; then
      if [ "$pm" = "pacman" ] && ! _system_aur_helper >/dev/null 2>&1; then
        ui_warn "Missing AUR browsers (no paru/yay installed): ${missing_browsers[*]}"
      else
        local b
        for b in "${missing_browsers[@]}"; do
          ui_err "Missing native browser: $b"
          issues=$((issues + 1))
        done
      fi
    fi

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
