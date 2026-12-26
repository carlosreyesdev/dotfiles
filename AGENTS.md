# AGENTS.md

Repo-specific guidance for `dotfiles`.

## Architecture & Boundaries

- **Strict chezmoi / convergence split**: `.chezmoiroot` is `home/`. `chezmoi apply` must stay pure dotfiles with zero package-install side effects (do not add `run_*` scripts under `home/`). All package installs, services, and system mutations belong in `bin/dotfiles` and `scripts/lib/*.sh`.
- **Entrypoint & module contract**: `bin/dotfiles` (symlinked at `~/.local/bin/dotfiles` via `home/dot_local/bin/symlink_dotfiles.tmpl`) resolves `REPO_ROOT` through symlinks and sources `scripts/ui.sh` + `scripts/lib/*.sh`. Each module exposes `<name>_sync`, `<name>_doctor`, and (where extras can be removed: `brew`, `mise`, `flatpak`, `appimage`, `gnome`) `<name>_prune`, consuming globals set by `bin/dotfiles` (`REPO_ROOT`, `ACTIVE_PROFILES`, `NON_INTERACTIVE`, `SKIP_*`, `DOCTOR_STRICT`, `ENABLE_DOCKER`). `cmd_doctor` and `cmd_prune` invoke every module unconditionally, so profile-scoped logic must self-guard with `profile_active` / `SKIP_*` inside the module (e.g. `dev` in `mise.sh`/`apps.sh`, `gnome` in `gnome.sh`).
- **Strict `sync` order**: `system` → `chezmoi` → `brew` → `mise` (`dev`) → `apps` → `flatpak` → `appimage` → `gnome` (`gnome`). Downstream steps depend on upstream outputs:
  - `mise` (`dev`) requires `mise` from `packages/brew/dev.Brewfile` (minimum version pinned by `MISE_MIN_VERSION` in `scripts/lib/mise.sh`) and copies `packages/mise/dev.toml` to `~/.config/mise/conf.d/dev.toml` (not chezmoi-managed so it stays inactive when `dev` is off).
  - `apps` (`dev`) requires `pnx` from `mise`'s `pnpm` to install global agent skills into `~/.agents/skills/`.
  - `appimage` requires `it.mijorus.gearlever` from `packages/flatpak/core.txt`.
  - `gnome` requires `uv` from `packages/brew/core.Brewfile` to install `gext`.
- **Profiles**: Valid profiles are defined in `bin/dotfiles` (`ALL_PROFILES=(core dev gaming cc gnome)` and `optional_profiles` in `cmd_profiles`). `core` is always active.

## Conventions & Gotchas

- **Host safety**: This checkout is typically live on the host via `~/.local/bin/dotfiles` and chezmoi's `sourceDir`. Do not run `dotfiles sync` or `chezmoi apply` against the host to test changes; use read-only checks or `./tests/e2e.sh`.
- **Idempotency & zero drift**: CI runs `dotfiles sync` twice, then `dotfiles doctor --strict` and requires empty `chezmoi status`. If an external installer mutates managed dotfiles (for example appending to shell rc files), restore them with `chezmoi apply --force`.
- **Cross-distro support**: `scripts/lib/system.sh` supports `apt`, `dnf`, and `pacman`—keep package name mappings aligned across all three. In `scripts/lib/gnome.sh`, `dash-to-dock@micxgx.gmail.com` and `appindicatorsupport@rgcjonas.gmail.com` are added dynamically when `/etc/os-release` `ID != ubuntu`; do not add Ubuntu-bundled extensions to `packages/gnome/extensions.txt`.
- **POSIX shell env**: `home/private_dot_config/shell/env.sh` is sourced by both `bash` and `zsh` (`emulate sh -c`). Keep it POSIX `sh`-compliant and idempotent on `PATH`.
- **Environment variables**: Add new environment variables to `home/private_dot_config/shell/env.sh`, not to shell rc files. When an external installer appends a `PATH` or env block to managed shell rc files, restore those files with `chezmoi apply --force` so `chezmoi status` stays clean.
- **Keep E2E assertions in sync**: Adding or removing packages/tools/dotfiles in `packages/`, `scripts/lib/system.sh`, or `scripts/lib/apps.sh` may require updating `system_doctor` and the hardcoded `required_cmds`/`required_paths` lists in `tests/e2e.sh`.
- **Hardware-agnostic & secret-free**: Never commit machine-specific hardware configs (monitors, GPU/hardware `dconf` keys) or intentionally excluded local files (`~/.config/dotfiles/{profiles,config}`, `~/.config/shell/secrets.sh`, `~/.config/git/local.gitconfig`, `~/.ssh/config.local`, `~/.ssh/id_*`, `~/.config/opencode/service.json`, `~/.config/gita/`).
- **ShellCheck**: Scripts maintain `# shellcheck disable=...` directives; keep new shell code ShellCheck-clean.

## Verification & Testing

Fast host-safe checks (no host mutations):

```sh
bash -n bin/dotfiles scripts/ui.sh scripts/lib/*.sh tests/e2e.sh
sh -n home/private_dot_config/shell/env.sh home/dot_profile
shellcheck bin/dotfiles scripts/ui.sh scripts/lib/*.sh tests/e2e.sh   # if installed
shfmt -d -i 2 -ci bin/dotfiles scripts/ui.sh scripts/lib/*.sh tests/e2e.sh home/private_dot_config/shell/env.sh home/dot_profile
chezmoi diff --source="$PWD"                                        # preview dotfile changes
dotfiles doctor                                                     # read-only host check (--strict fails on extras)
```

Ephemeral Docker E2E tests (mounts repo `:ro`, host untouched, requires Docker):

```sh
./tests/e2e.sh ubuntu --ci --cache   # core,dev sync x2 + doctor --strict + smoke checks (cached Linuxbrew)
./tests/e2e.sh ubuntu --core-only    # verify standalone core profile without dev
./tests/e2e.sh all --ci              # run CI checks across ubuntu, debian, fedora, arch
./tests/e2e.sh --clean-cache         # remove cached Linuxbrew Docker volumes
```

- **E2E coverage gap**: `tests/e2e.sh` passes `--skip-gnome --skip-desktop-apps`, so Flatpak apps, AppImages, GNOME extensions/`dconf`, and Kitty are not exercised in Docker.
- **CI**: `.github/workflows/lint.yml` runs syntax, ShellCheck, and `shfmt` checks on pushes to `main` and PRs. `.github/workflows/e2e.yml` is `workflow_dispatch` only (does not run automatically on push or PR).
