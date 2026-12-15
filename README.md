# dotfiles

Personal Linux dotfiles and distro-agnostic machine setup managed with [chezmoi](https://www.chezmoi.io/).

## Layout

- `home/` — Managed `$HOME` dotfiles and chezmoi lifecycle scripts (`.chezmoiroot`).
- `packages/` — Declarative package manifests:
  - `Brewfile` — Distro-agnostic CLI tools, runtime managers (`mise`, `uv`, `pnpm`, `chezmoi`), and Nerd Fonts (Homebrew / Linuxbrew).
  - `flatpaks.txt` — GUI applications from Flathub (grouped into verified vs community-maintained).
  - `gnome-extensions.txt` — Portable GNOME Shell extensions (Ubuntu-bundled extensions map to vanilla equivalents on non-Ubuntu distros).
- `hardware/hp-envy-x360/` — Hardware-specific configs (`keyd`, `nbfc`) applied **only** when DMI product name matches `HP Envy x360 2-in-1 Laptop 16-ac0xxx`.
- `desktop/gnome/dconf/` — Curated, distro-portable GNOME `dconf` subtrees.

## Bootstrap on a Fresh Linux Distro

Because this repository is **private**, authenticate with GitHub first (either via `gh auth login` over HTTPS, or by adding a personal SSH key):

```sh
# Option 1: Bootstrap via chezmoi over HTTPS (with gh or GitHub PAT)
sh -c "$(curl -fsLS get.chezmoi.io)" -- init --apply https://github.com/carlosreyesdev/dotfiles.git

# Option 2: Once SSH key is added to GitHub (`github-personal`)
chezmoi init --apply ssh://github-personal/carlosreyesdev/dotfiles.git
```

During `chezmoi init`, you will be prompted once for machine-level toggles (saved to `~/.config/chezmoi/chezmoi.toml`):

- `hardware` — Auto-detected from `/sys/devices/virtual/dmi/id/product_name` (`hp-envy-x360` or `generic`).
- `install_system` — Install base system packages (`apt`/`dnf`/`pacman`), Docker and Tailscale (official install scripts on `apt`/`dnf`, native packages on `pacman`), enable `docker`/`tailscaled`, set `zsh` as default shell, and apply hardware configs.
- `install_flatpaks` — Install GUI apps from `packages/flatpaks.txt`.
- `apply_gnome` — Install GNOME extensions (`gext`) and load curated `dconf` settings (when GNOME is detected via `XDG_CURRENT_DESKTOP` or `gnome-shell`).
- `manage_brew` — Apply `packages/Brewfile` and rebuild the `bat` theme cache.
- `manage_mise` — Install runtimes (`node`, `go`, `java`, `python`), `rustup`, global `pnpm`/`go` tools, global agent skills (`find-skills`, `find-docs`), and official `acli` binary.
- `generate_ssh_keys` — Generate missing `ed25519` SSH keys (`github_personal`, `gitlab_personal`) without overwriting existing keys.

## Manual / Distro-Specific Extras

A few tools depend on external PPAs, Copr repos, or manual builds on non-Arch distros and are intentionally left out of automated package scripts:

- **Ghostty** — Installed via `pacman` on Arch; install via your distro's preferred package/repo on Ubuntu or Fedora (`~/.config/ghostty/config.ghostty` is already managed).
- **`keyd` & `nbfc-linux`** (`hp-envy-x360` only) — `keyd` is installed via `pacman` on Arch; on Ubuntu/Fedora build/install them separately before applying hardware configs.
- **Chrome PWA (`run-or-raise`)** — `~/.config/run-or-raise/shortcuts.conf` binds `<Super>c` to a specific Chrome PWA desktop entry if present.

## Local Secrets & Exclusions

The following files are intentionally **excluded** from git/chezmoi:

- `~/.config/shell/secrets.sh` — Local API keys (e.g. `FIRECRAWL_API_KEY`), sourced automatically by `~/.config/shell/env.sh` if present.
- `~/.config/git/local.gitconfig` — Machine/work-specific Git overrides (e.g. employer `includeIf` rules), included automatically by `~/.gitconfig` if present.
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
```
