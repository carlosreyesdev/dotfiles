# dotfiles

Personal Linux dotfiles and distro-agnostic machine setup managed with [chezmoi](https://www.chezmoi.io/).

## Layout

- `home/` — Managed `$HOME` dotfiles, external repos (`.chezmoiexternal.toml`), and chezmoi lifecycle scripts (`.chezmoiroot`).
- `packages/` — Declarative package manifests:
  - `Brewfile` — Distro-agnostic CLI tools, runtime managers (`mise`, `uv`, `pnpm`), and Nerd Fonts (Homebrew / Linuxbrew).
  - `flatpaks.txt` — GUI applications from Flathub (grouped into verified vs community-maintained).
  - `gnome-extensions.txt` — Portable GNOME Shell extensions (Ubuntu-bundled extensions map to vanilla equivalents on non-Ubuntu distros).
- `hardware/hp-envy-x360/` — Hardware-specific configs (`keyd`, `nbfc`) applied **only** when DMI product name matches `HP Envy x360 2-in-1 Laptop 16-ac0xxx`.
- `desktop/gnome/dconf/` — Curated, distro-portable GNOME `dconf` subtrees.
- `scripts/` — Shared helpers used by lifecycle scripts (`ui.sh` for section headers and visual dividers).
- `tests/` — Ephemeral Docker E2E bootstrap test runner (`e2e.sh`).

## Bootstrap on a Fresh Linux Distro

Install `chezmoi` into `~/.local/bin` and apply the setup in a single command:

```sh
sh -c "$(curl -fsLS https://get.chezmoi.io)" -- -b "$HOME/.local/bin" init --apply carlosreyesdev
```

*(To push changes back from a new machine, upload the generated `~/.ssh/id_ed25519_github_personal.pub` key to GitHub and switch the repo remote to `ssh://github-personal/carlosreyesdev/dotfiles.git`.)*

During `chezmoi init`, you will be prompted once for machine-level toggles (saved to `~/.config/chezmoi/chezmoi.toml`) in the same order they execute:

- `install_system` — Install base system packages (`apt`/`dnf`/`pacman`), Docker and Tailscale (official install scripts on `apt`/`dnf`, native packages on `pacman`), enable `docker`/`tailscaled`, set `zsh` as default shell, and apply hardware configs.
- `hardware` — Auto-detected from `/sys/devices/virtual/dmi/id/product_name` (`hp-envy-x360` or `generic`).
- `generate_ssh_keys` — Generate missing `ed25519` SSH keys (`github_personal`, `gitlab_personal`) without overwriting existing keys.
- `manage_brew` — Install Homebrew (Linuxbrew) if missing, apply `packages/Brewfile`, and rebuild the `bat` theme cache.
- `manage_toolchains` — Install runtimes (`node`, `go`, `java`, `python`) via `mise`, global agent skills (`find-skills`, `find-docs`), `rustup`, and OpenCode CLI (v2).
- `apply_gnome` — Install GNOME extensions (`gext`) and load curated `dconf` settings (when GNOME is detected via `XDG_CURRENT_DESKTOP` or `gnome-shell`).
- `install_flatpaks` — Install GUI apps from `packages/flatpaks.txt`.

## Execution Order

Lifecycle scripts are grouped so interactive / `sudo` steps run first and unattended downloads run last:

1. **Before dotfiles (`sudo` + interactive):** `10-system` → `15-hardware-hp-envy-x360` → `20-ssh-keys`
2. **Apply dotfiles & externals:** `$HOME` configs (including `~/.config/shell/env.sh`) and `~/.antidote` via `.chezmoiexternal.toml`
3. **After dotfiles (unattended, sourcing `~/.config/shell/env.sh`):** `30-brew` → `35-bat-cache` → `40-toolchains` → `50-gnome` → `60-flatpaks`

## Manual / Distro-Specific Extras

A few tools depend on external PPAs, Copr repos, or manual builds on non-Arch distros and are intentionally left out of automated package scripts:

- **Ghostty** — Installed via `pacman` on Arch; install via your distro's preferred package/repo on Ubuntu or Fedora (`~/.config/ghostty/config.ghostty`, `~/.config/ghostty/opencode-floating.{conf,css}`, and `~/.config/xdg-terminals.list` are already managed). On GNOME distros, install `xdg-terminal-exec` for default terminal resolution and `nautilus-python` to enable Ghostty's "Open in Ghostty" context menu in Files.
- **`keyd` & `nbfc-linux`** (`hp-envy-x360` only) — `keyd` is installed via `pacman` on Arch; on Ubuntu/Fedora build/install them separately before applying hardware configs.
- **Shortcuts (`run-or-raise`)** — `~/.config/run-or-raise/shortcuts.conf` is managed across all machines (binds `<Super>c` to the floating OpenCode Ghostty window `dev.opencode.floating.desktop`, also triggered by the Copilot key via `keyd` on `hp-envy-x360`).

## Local Secrets & Exclusions

The following files are intentionally **excluded** from git/chezmoi:

- `~/.config/shell/secrets.sh` — Local API keys (e.g. `FIRECRAWL_API_KEY`), sourced automatically by `~/.config/shell/env.sh` if present.
- `~/.config/git/local.gitconfig` (and any work-specific `*.gitconfig` files it includes) — Machine/work-specific Git overrides (e.g. employer `includeIf` rules), included automatically at the end of `~/.config/git/config` (which sets personal defaults and includes `delta.gitconfig`).
- `~/.ssh/config.local` — Machine/work-specific SSH hosts, included automatically at the top of `~/.ssh/config` if present.
- `~/.ssh/id_*` — Private SSH keys.
- `~/.config/opencode/service.json` — Contains local service password/hostname.
- `~/.config/opencode/tui.json`, `~/.config/opencode/plugins/`, and Orca skills (`~/.agents/skills/orca-*`, `orchestration`) — Managed automatically by Orca.
- `~/.config/gita/` — Machine/work-specific repository paths.

## Day-to-Day Usage

```sh
chezmoi status          # See pending changes
chezmoi diff            # Preview changes before applying
chezmoi apply           # Apply dotfiles and run updated lifecycle scripts
chezmoi add <file>      # Track a new dotfile
chezmoi re-add          # Pull local edits back into the repo
chezmoi upgrade         # Update the chezmoi binary itself
```

## Testing

Test the full CLI/toolchain bootstrap end-to-end in an ephemeral Docker container (repo mounted read-only, host untouched):

```sh
./tests/e2e.sh ubuntu         # Interactive bootstrap + drops into zsh (ubuntu, debian, fedora, arch)
./tests/e2e.sh fedora --ci    # Non-interactive bootstrap + idempotency check + smoke tests
./tests/e2e.sh all --ci       # Run CI checks sequentially across all supported distros
./tests/e2e.sh ubuntu --cache # Reuse a per-distro Docker volume for /home/linuxbrew
./tests/e2e.sh --clean-cache  # Remove cached Docker volumes
```

*(Note: Docker tests skip `50-gnome` and `60-flatpaks`; use a KVM VM with snapshots to test desktop GNOME settings and Flatpaks end-to-end.)*

You can also run the same `--ci` matrix on demand from GitHub Actions via the **E2E Bootstrap** (`workflow_dispatch`) workflow.
