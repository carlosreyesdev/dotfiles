# dotfiles

Personal Linux dotfiles and hardware-agnostic, profile-based machine setup managed with [chezmoi](https://www.chezmoi.io/) and `bin/dotfiles`.

## Layout

- `bin/dotfiles` — Profile-driven CLI and `gum`-powered TUI (`profiles`, `sync`, `doctor`, `prune`), symlinked into `~/.local/bin/dotfiles`.
- `home/` — Pure `$HOME` dotfiles, templates, and `.chezmoiexternal.toml` (`.chezmoiroot`). `chezmoi apply` has zero package-install side effects.
- `packages/` — Declarative per-profile package manifests:
  - `brew/` — Distro-agnostic CLI tools and fonts (`core.Brewfile`, `dev.Brewfile`) via Homebrew (Linuxbrew).
  - `mise/` — Development runtimes and CLIs (`dev.toml`, synced to `~/.config/mise/conf.d/dev.toml`).
  - `flatpak/` — GUI applications from Flathub (`core.txt`, `dev.txt`, `gaming.txt`, `cc.txt`).
  - `appimage/` — AppImage applications integrated via Gear Lever (`core.txt`, `dev.txt`).
  - `gnome/` — Portable GNOME Shell extensions (`extensions.txt`).
- `system/` — System-wide configuration templates (such as Ledger USB `udev` rules in `system/udev/20-hw1.rules`).
- `desktop/gnome/dconf/` — Curated, hardware-agnostic GNOME `dconf` subtrees.
- `scripts/` — Shared UI helpers (`ui.sh`) and idempotent convergence modules (`scripts/lib/*.sh`).
- `tests/` — Ephemeral Docker E2E bootstrap test runner (`e2e.sh`).

## Profiles

Active profiles are stored in `~/.config/dotfiles/profiles` (one per line; `core` is always enabled). Optional settings (such as `ENABLE_DOCKER=true|false`) live in `~/.config/dotfiles/config`.

| Profile | Included |
| --- | --- |
| `core` | Base system packages (`apt`/`dnf`/`pacman`), Tailscale, native browsers (`Chrome`, `Edge`, `Brave`), Proton VPN (GUI + CLI), Ledger USB `udev` rules, `zsh` default shell, core Brew CLIs & fonts (`Geist`, `Commit Mono Nerd Font`, `gum`, `uv`, `neovim`, `starship`, `atuin`, `bat`, `git-delta`, etc.), Kitty (desktop), Hermes Agent + Desktop, core Flatpaks (`Junction` set as default browser), core AppImages (`Ledger Wallet`) |
| `dev` | Docker + `docker` group, dev Brew CLIs (`mise`, `gh`, `gita`, `lazygit`, `lazydocker`), `mise` toolchains (`node`, `go`, `java`, `python`, `rust`, `pnpm`, `opencode`, `pi`, `agy`, `copilot`), shared global `AGENTS.md` (`~/.agents/AGENTS.md` symlinked for OpenCode and Pi), SSH keys, global agent skills (`find-skills`, `find-docs`), dev Flatpaks (`Bruno`, `Beekeeper Studio`), dev AppImages (`Orca`) |
| `gaming` | Gaming Flatpaks (`Steam`, `Heroic`, `Prism Launcher`) |
| `cc` | Content creation Flatpaks (`OBS Studio`) |
| `gnome` | `gext`, portable GNOME extensions (auto-mapping Ubuntu-bundled extensions on non-Ubuntu distros), Nautilus "Open in Terminal" extension (`nautilus-python`), curated `dconf` settings |

## Bootstrap on a Fresh Linux Distro

1. Install `chezmoi` into `~/.local/bin` and clone this repository:

```sh
sh -c "$(curl -fsLS https://get.chezmoi.io)" -- -b "$HOME/.local/bin" init carlosreyesdev
```

2. Launch the interactive setup menu (select profiles and run **Sync**):

```sh
~/.local/share/chezmoi/bin/dotfiles
```

Or run non-interactively:

```sh
~/.local/share/chezmoi/bin/dotfiles sync --profiles core,dev,gnome --yes
```

*(To push changes back from a new machine, upload the generated `~/.ssh/id_ed25519_github_personal.pub` key to GitHub and switch the repo remote to `ssh://github-personal/carlosreyesdev/dotfiles.git`.)*

## Sync Order

`dotfiles sync` converges state in strict order so prerequisites are ready before downstream steps:

1. **`system`** — Missing native packages (`apt`/`dnf`/`pacman`), Tailscale, Docker (`dev`), native desktop browsers (`Chrome`, `Edge`, `Brave`), Proton VPN (GUI + CLI), Ledger USB `udev` rules, and default `zsh` shell.
2. **`chezmoi apply`** — Managed dotfiles, `~/.config/shell/env.sh`, `~/.antidote`, and `~/.local/bin/dotfiles` symlink.
3. **`brew`** — Linuxbrew bootstrap, active `*.Brewfile`s, font cache, and `bat` theme cache.
4. **`mise`** (`dev`) — Sync `~/.config/mise/conf.d/dev.toml` and install language runtimes + dev CLIs (OpenCode v2, Pi, agy, copilot).
5. **`apps`** — Kitty (`core`, desktop sessions), Hermes Agent + Desktop (`core`), interactive `ed25519` SSH keys and global agent skills (`dev`).
6. **`flatpak`** — Flathub `--user` remote, active profile Flatpak apps, and `Junction` as default web browser (`xdg-settings`).
7. **`appimage`** — Active profile AppImage apps integrated via Gear Lever (`~/AppImages`).
8. **`gnome`** (`gnome`) — `gext`, GNOME extensions, and curated `dconf` settings when GNOME + DBus are active.

## Day-to-Day Usage

```sh
dotfiles                # Open interactive TUI (Profiles, Sync, Doctor, Prune)
dotfiles profiles       # Toggle active profiles
dotfiles sync           # Converge system, dotfiles, and packages
dotfiles doctor         # Read-only check for missing items, drift, and extras
dotfiles prune          # Interactively uninstall selected undeclared extras

chezmoi status          # See pending dotfile changes
chezmoi diff            # Preview dotfile changes
chezmoi apply           # Apply dotfiles only (fast, no package installs)
chezmoi re-add          # Pull local dotfile edits back into the repo
```

## Local Secrets & Exclusions

The following files are intentionally **excluded** from git/chezmoi:

- `~/.config/dotfiles/profiles` and `~/.config/dotfiles/config` — Machine-local active profiles and toggles.
- `~/.config/shell/secrets.sh` — Local API keys (e.g. `FIRECRAWL_API_KEY`), sourced automatically by `~/.config/shell/env.sh` if present.
- `~/.config/git/local.gitconfig` (and any work-specific `*.gitconfig` files it includes) — Machine/work-specific Git overrides.
- `~/.ssh/config.local` — Machine/work-specific SSH hosts, included automatically at the top of `~/.ssh/config` if present.
- `~/.ssh/id_*` — Private SSH keys.
- `~/.config/opencode/service.json` — Contains local service password/hostname.
- `~/.config/gita/` — Machine/work-specific repository paths.

## Testing

Test the full CLI/toolchain bootstrap end-to-end in ephemeral Docker containers (repo mounted read-only, host untouched):

```sh
./tests/e2e.sh ubuntu              # Interactive TUI + drops into zsh (ubuntu, debian, fedora, arch)
./tests/e2e.sh fedora --ci         # Non-interactive core,dev sync (x2) + strict doctor + smoke checks
./tests/e2e.sh ubuntu --core-only  # Verify standalone core profile without dev
./tests/e2e.sh all --ci            # Run CI checks sequentially across all supported distros
./tests/e2e.sh ubuntu --cache      # Reuse a per-distro Docker volume for /home/linuxbrew
./tests/e2e.sh --clean-cache       # Remove cached Docker volumes
```

*(Note: Docker tests pass `--skip-gnome --skip-desktop-apps`; use a KVM VM with snapshots to test desktop GNOME settings, Flatpaks, AppImages, Kitty, and Hermes Desktop end-to-end.)*

You can also run the same `--ci` matrix on demand from GitHub Actions via the **E2E Bootstrap** (`workflow_dispatch`) workflow.
