# HP Envy x360 16-ac0xxx

Hardware-specific configs applied **only** when DMI product name matches
`HP Envy x360 2-in-1 Laptop 16-ac0xxx` (or `hardware = "hp-envy-x360"` in `~/.config/chezmoi/chezmoi.toml`).

- `keyd/default.conf` — Installed to `/etc/keyd/default.conf`. Silences spurious `rfkill` key events and remaps the Copilot key (`f23+leftshift+leftmeta`) to `Super+c` (used by `run-or-raise`).
- `nbfc/nbfc.json` — Installed to `/etc/nbfc/nbfc.json`. Fan-control profile (`HP 250 G8 Notebook PC`) for `nbfc-linux`.
