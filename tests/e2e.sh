#!/usr/bin/env bash
set -euo pipefail

# End-to-end bootstrap test runner using ephemeral Docker containers.
# Mounts this repository read-only into a fresh distro container so the host
# machine and working tree are never modified.

ALL_DISTROS=(ubuntu debian fedora arch)

usage() {
  cat <<'EOF'
Usage:
  ./tests/e2e.sh <ubuntu|debian|fedora|arch|all> [--ci] [--core-only] [--cache]
  ./tests/e2e.sh --clean-cache

Modes:
  (default)       Interactive: launches `dotfiles` TUI and drops into zsh -l.
  --ci            Non-interactive: runs `dotfiles sync` twice (idempotency check),
                  `dotfiles doctor --strict`, and smoke checks.
  --core-only     Test only the `core` profile instead of `core,dev` (implies --ci).
  --cache         Reuse a per-distro Docker volume for /home/linuxbrew across runs.
  --clean-cache   Remove cached Docker volumes created by --cache.
EOF
}

image_for_distro() {
  case "$1" in
    ubuntu) echo "ubuntu:latest" ;;
    debian) echo "debian:latest" ;;
    fedora) echo "fedora:latest" ;;
    arch)   echo "archlinux:latest" ;;
    *)
      echo "Unsupported distro: $1 (expected: ubuntu, debian, fedora, arch, all)" >&2
      return 1
      ;;
  esac
}

run_in_container() {
  local distro="$1"
  local mode="$2"
  local profiles="$3"

  echo "[e2e:$distro] Installing container prerequisites..."
  case "$distro" in
    ubuntu)
      export DEBIAN_FRONTEND=noninteractive
      apt-get update
      apt-get install -y sudo curl ca-certificates git locales
      locale-gen en_US.UTF-8
      ;;
    debian)
      export DEBIAN_FRONTEND=noninteractive
      apt-get update
      apt-get install -y sudo curl ca-certificates git locales
      sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen
      locale-gen
      ;;
    fedora)
      dnf install -y sudo git glibc-langpack-en
      ;;
    arch)
      pacman -Syu --noconfirm sudo git
      sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen
      locale-gen
      ;;
    *)
      echo "[e2e] Unknown distro inside container: $distro" >&2
      exit 1
      ;;
  esac

  if ! id -u tester >/dev/null 2>&1; then
    useradd -m -s /bin/bash tester
  fi
  echo "tester ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/tester
  chmod 440 /etc/sudoers.d/tester

  if [ -d /home/linuxbrew ]; then
    chown -R tester:tester /home/linuxbrew
  fi

  exec sudo -u tester -H env LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 \
    bash /dotfiles/tests/e2e.sh --as-user "$distro" "$mode" "$profiles"
}

run_smoke_checks() {
  local distro="$1"
  local profiles="$2"
  local chezmoi_bin="$HOME/.local/bin/chezmoi"

  # shellcheck disable=SC1091
  . "$HOME/.config/shell/env.sh"

  echo "[e2e:$distro] Verifying default shell..."
  local user_shell
  user_shell="$(getent passwd "$(id -un)" | cut -d: -f7)"
  case "$user_shell" in
    */zsh) ;;
    *)
      echo "[e2e:$distro] FAIL: expected default shell to be zsh, got '$user_shell'" >&2
      return 1
      ;;
  esac

  echo "[e2e:$distro] Verifying installed commands (${profiles})..."
  local required_cmds=(
    dotfiles zsh git ssh-keygen tailscale flatpak xdg-settings
    brew gum uv
    atuin bat btop eza fastfetch fd fzf glow nvim rg starship tree-sitter zoxide delta
  )
  local required_paths=(
    "$HOME/.local/bin/dotfiles"
    "$HOME/.zshrc"
    "$HOME/.config/git/config"
    "$HOME/.config/git/delta.gitconfig"
    "$HOME/.ssh/config"
    "$HOME/.config/shell/env.sh"
    "$HOME/.config/fontconfig/fonts.conf"
    "$HOME/.antidote/antidote.zsh"
  )

  case ",$profiles," in
    *,dev,*)
      required_cmds+=(
        docker mise pnpm pnx
        gh gita lazydocker lazygit
        node go java python3 rustc cargo opencode pi agy copilot
      )
      required_paths+=(
        "$HOME/.config/mise/conf.d/dev.toml"
        "$HOME/.agents/AGENTS.md"
        "$HOME/.agents/skills/find-skills"
        "$HOME/.agents/skills/find-docs"
        "$HOME/.config/opencode/AGENTS.md"
        "$HOME/.pi/agent/AGENTS.md"
        "$HOME/.pi/agent/settings.json"
      )
      ;;
  esac

  local missing_cmds=() cmd
  for cmd in "${required_cmds[@]}"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      missing_cmds+=("$cmd")
    fi
  done
  if [ "${#missing_cmds[@]}" -gt 0 ]; then
    echo "[e2e:$distro] FAIL: missing commands in PATH: ${missing_cmds[*]}" >&2
    return 1
  fi

  echo "[e2e:$distro] Verifying managed dotfiles and externals..."
  local missing_paths=() path
  for path in "${required_paths[@]}"; do
    if [ ! -e "$path" ]; then
      missing_paths+=("$path")
    fi
  done
  if [ "${#missing_paths[@]}" -gt 0 ]; then
    echo "[e2e:$distro] FAIL: missing paths: ${missing_paths[*]}" >&2
    return 1
  fi

  echo "[e2e:$distro] Verifying default fontconfig aliases..."
  local sans_match mono_match
  sans_match="$(fc-match -f '%{family}' sans-serif 2>/dev/null || true)"
  mono_match="$(fc-match -f '%{family}' monospace 2>/dev/null || true)"
  case "$sans_match" in
    *"Geist"*) ;;
    *)
      echo "[e2e:$distro] FAIL: sans-serif resolves to '${sans_match:-<none>}' (expected Geist)" >&2
      return 1
      ;;
  esac
  case "$mono_match" in
    *"CommitMono Nerd Font Mono"*) ;;
    *)
      echo "[e2e:$distro] FAIL: monospace resolves to '${mono_match:-<none>}' (expected CommitMono Nerd Font Mono)" >&2
      return 1
      ;;
  esac

  echo "[e2e:$distro] Verifying interactive zsh startup (antidote + plugins)..."
  zsh -ic 'exit 0'

  echo "[e2e:$distro] Verifying dotfiles doctor (--strict)..."
  dotfiles doctor --strict --profiles "$profiles" --skip-gnome --skip-desktop-apps

  echo "[e2e:$distro] Verifying clean chezmoi status..."
  local status_out
  status_out="$("$chezmoi_bin" status --source=/dotfiles)"
  if [ -n "$status_out" ]; then
    echo "[e2e:$distro] FAIL: unexpected chezmoi drift after apply:" >&2
    echo "$status_out" >&2
    return 1
  fi

  echo "[e2e:$distro] All checks passed (${profiles})!"
}

run_as_user() {
  local distro="$1"
  local mode="$2"
  local profiles="$3"

  echo "[e2e:$distro] Installing chezmoi into ~/.local/bin..."
  sh -c "$(curl -fsLS https://get.chezmoi.io)" -- -b "$HOME/.local/bin"

  if [ "$mode" = "ci" ]; then
    echo "[e2e:$distro] Running first dotfiles sync (--profiles ${profiles})..."
    /dotfiles/bin/dotfiles sync \
      --profiles "$profiles" \
      --yes \
      --skip-gnome \
      --skip-desktop-apps

    echo "[e2e:$distro] Running second dotfiles sync (idempotency check)..."
    /dotfiles/bin/dotfiles sync \
      --profiles "$profiles" \
      --yes \
      --skip-gnome \
      --skip-desktop-apps

    run_smoke_checks "$distro" "$profiles"
  else
    /dotfiles/bin/dotfiles
    if command -v zsh >/dev/null 2>&1; then
      exec zsh -l
    else
      exec bash -l
    fi
  fi
}

run_distro_host() {
  local distro="$1"
  local mode="$2"
  local profiles="$3"
  local use_cache="$4"
  local repo_root="$5"

  local image
  image="$(image_for_distro "$distro")"

  local docker_args=(run --rm)
  if [ "$mode" = "interactive" ]; then
    docker_args+=(-it)
  fi
  if [ "$use_cache" = "true" ]; then
    docker_args+=(-v "dotfiles-e2e-brew-${distro}:/home/linuxbrew")
  fi
  docker_args+=(-v "${repo_root}:/dotfiles:ro")

  echo "[e2e] Starting ${distro} (${image}) in ${mode} mode (profiles: ${profiles})..."
  docker "${docker_args[@]}" "$image" \
    bash /dotfiles/tests/e2e.sh --in-container "$distro" "$mode" "$profiles"
}

clean_cache() {
  for distro in "${ALL_DISTROS[@]}"; do
    local vol="dotfiles-e2e-brew-${distro}"
    if docker volume inspect "$vol" >/dev/null 2>&1; then
      echo "[e2e] Removing Docker volume: $vol"
      docker volume rm "$vol" >/dev/null
    fi
  done
}

# Internal container entrypoints
case "${1:-}" in
  --in-container)
    run_in_container "$2" "$3" "$4"
    exit 0
    ;;
  --as-user)
    run_as_user "$2" "$3" "$4"
    exit 0
    ;;
esac

# Host CLI parsing
if [ $# -eq 0 ]; then
  usage
  exit 1
fi

target=""
mode="interactive"
profiles="core,dev"
use_cache="false"
do_clean="false"

for arg in "$@"; do
  case "$arg" in
    -h|--help)
      usage
      exit 0
      ;;
    --ci)
      mode="ci"
      ;;
    --core-only)
      mode="ci"
      profiles="core"
      ;;
    --cache)
      use_cache="true"
      ;;
    --clean-cache)
      do_clean="true"
      ;;
    ubuntu|debian|fedora|arch|all)
      if [ -n "$target" ]; then
        echo "Multiple distros specified: '$target' and '$arg'" >&2
        exit 1
      fi
      target="$arg"
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      usage
      exit 1
      ;;
  esac
done

if ! command -v docker >/dev/null 2>&1; then
  echo "Error: docker is required to run E2E tests." >&2
  exit 1
fi

if [ "$do_clean" = "true" ]; then
  clean_cache
  exit 0
fi

if [ -z "$target" ]; then
  echo "Error: specify a distro (ubuntu, debian, fedora, arch, or all)." >&2
  usage
  exit 1
fi

if [ "$target" = "all" ] && [ "$mode" != "ci" ]; then
  echo "Error: 'all' requires --ci mode." >&2
  exit 1
fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ "$target" = "all" ]; then
  for d in "${ALL_DISTROS[@]}"; do
    run_distro_host "$d" "$mode" "$profiles" "$use_cache" "$REPO_ROOT"
  done
else
  run_distro_host "$target" "$mode" "$profiles" "$use_cache" "$REPO_ROOT"
fi
