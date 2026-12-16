<!--
SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
SPDX-License-Identifier: Apache-2.0
-->

# Contributing to Imladris

Thank you for your interest in contributing to **Imladris**!

## License & Contribution Policy (Inbound = Outbound)

- All contributions to the Imladris core repository are licensed under the **Apache License, Version 2.0 (`Apache-2.0`)**, matching [`LICENSE`](LICENSE).
- Submitting a Pull Request grants the project and all downstream users the same `Apache-2.0` license (with explicit patent grant); **no Contributor License Agreement (CLA)** is required for core contributions.
- Please include SPDX headers at the top of new source files:
  ```vala
  // SPDX-FileCopyrightText: 2026 Your Name <your.email@example.com>
  // SPDX-License-Identifier: Apache-2.0
  ```
- Do not add `GPL-3.0-or-later` assets into `data/imladris.gresource.xml`; standalone GPLv3 icon-theme files belong in `data/icons/papirus/` and are installed separately under `datadir/imladris/icons/`.

## Development Setup & Testing

### Local Meson Build
Requires `valac >= 0.56`, `meson >= 0.60`, `ninja`, `gtk4 >= 4.18`, `libadwaita-1 >= 1.8`, `gtksourceview-5 >= 5.10`, `webkitgtk-6.0 >= 2.40`, `javascriptcoregtk-6.0`, `libsoup-3.0`, `json-glib-1.0`, `libsecret-1`, `sqlite3`, `libgee-0.8`, `zlib`, `cairo`, and `pangocairo`:

```bash
meson setup build-dev --buildtype=debugoptimized
meson compile -C build-dev
GSETTINGS_BACKEND=memory meson test -C build-dev --print-errorlogs
```

### Reproducible Podman Container Build
```bash
podman build -t localhost/imladris-fedora-builder:latest -f Dockerfile .
podman run --rm --network=none --security-opt label=disable \
  -v "$PWD:/workspace:Z" -w /workspace localhost/imladris-fedora-builder:latest \
  bash -c "meson setup build-verify --buildtype=release && meson compile -C build-verify && meson test -C build-verify --print-errorlogs"
```

## Coding & Review Guidelines

- Keep UI controls accessible: set `Gtk.AccessibleProperty` / `tooltip_text`, preserve `F6` pane-cycling, and avoid breaking Orca/AT-SPI focus.
- Never interpolate user strings into shell commands (`sh -c`); always use `GLib.SubprocessLauncher` argument vectors.
- Respect `SettingsManager.get_default ().is_airgapped ()` and `phi_data_lock` in any network or AI code path.
- For community plugins under `community-plugins/plugins/`, follow `docs/wiki/Plugin-Development-Guide.md` and avoid third-party trademarks in plugin IDs or names.
