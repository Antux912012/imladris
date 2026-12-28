# AGENTS.md — Imladris Engineering Guide

This file provides authoritative guidance for AI coding agents and contributors working in **Imladris** (a native Vala / GTK4 / Libadwaita polyglot scientific workbench for Quarto, R, Python, Julia, LaTeX, Mermaid, and Elrond AI).

---

## 1. Tech Stack & Layout

- **Language & Toolkit:** Vala (`valac >= 0.56`), GTK4 (`>= 4.18`), Libadwaita (`>= 1.8`), GtkSourceView 5, WebKitGTK 6.0, libsoup 3, libsecret, json-glib, gee-0.8, SQLite3, Cairo/Pango, Meson & Ninja.
- **Key Entry Points:**
  - `src/Application.vala` — `Adw.Application`, `APP_ACTIONS`, global keyboard accelerators (`set_accels_for_action`).
  - `src/Window.vala` — Main workbench window, ribbons, menus, status bar, `show_shortcuts_window()`, `sync_document_ui_toggles()`.
  - `src/DocumentPage.vala` — Per-tab editor, source buffer, dock layout state, kernel bindings.
  - `src/ExecutionEngine.vala` — Subprocess execution with timeouts and cancellation.
  - `src/core/` — `ChunkParser.vala`, `QuartoExportEngine.vala`, `ExecutionRouter.vala`, `MermaidFlowEngine.vala`, `MallornManager.vala`, `SettingsManager.vala`.
  - `src/ui/` — `RStudioDockGrid.vala`, `EnvironmentController.vala`, `ElrondChatPanel.vala`, `DataGridViewer.vala`, `PackagesRibbonBar.vala`, `GitPanel.vala`, `TerminalPanel.vala`, `PreferencesDialog.vala`, `CommandPaletteDialog.vala`, `MermaidFlowStudioDialog.vala`, `OnboardingTourDialog.vala`.
  - `data/style.css` — Application stylesheet (Libadwaita CSS custom properties only).
  - `tests/` — 19 Meson test suites covering core engines, security, dock/environment, AI, plugins, and qualitative biostatistics.

---

## 2. Build, Test & Search Commands

### Searching
- `rg` may not be installed on the host. Use `grep -rn` scoped to `src/`, `data/`, and `tests/` (never grep `build*`, `flatpak-build-dir`, or `repo-*`).

### Building & Testing (Offline Podman)
When running `podman run` on this host, **always** pass `--network=none` for offline builds (or `--network=host` for Snapcraft/networked builds) to avoid `pasta` `/dev/net/tun` failures.

```bash
# Configure & build main binary (Fedora Vala/GTK4 builder)
podman run --rm --network=none \
  -v /run/media/antonio/DevDisk/Projects/imladris:/workspace -w /workspace \
  localhost/imladris-fedora-builder:latest \
  bash -c "meson setup /tmp/imladris-build /workspace && ninja -C /tmp/imladris-build imladris"

# Build & run unit test suites
podman run --rm --network=none \
  -v /run/media/antonio/DevDisk/Projects/imladris:/workspace -w /workspace \
  localhost/imladris-fedora-builder:latest \
  bash -c "meson setup /tmp/imladris-build /workspace && ninja -C /tmp/imladris-build && meson test -C /tmp/imladris-build --print-errorlogs"
```

---

## 3. GTK4 & Libadwaita 1.8 Invariants

1. **Pango Markup Safety:** `Adw.ActionRow`, `Adw.PreferencesGroup`, `Adw.SwitchRow`, and `Adw.StatusPage` enable Pango markup by default. Whenever displaying dynamic strings (error messages, filenames, usernames, emails, status text), either set `use_markup = false` or wrap text in `GLib.Markup.escape_text (...)`.
2. **Modern Dialogs & Widgets Only:** Use `Adw.Dialog`, `Adw.AlertDialog`, `Adw.PreferencesDialog`, `Adw.ShortcutsDialog`, and `Gtk.FileDialog`. Never introduce deprecated `Gtk.Dialog`, `Gtk.MessageDialog`, `Gtk.FileChooserDialog`, or `Gtk.ShortcutsWindow`.
3. **Always Catch `Adw.AlertDialog.choose.end()`:** Dismissing an alert dialog throws a `GLib.Error`; always wrap `choose.end (r)` in `try/catch (GLib.Error e)`.
4. **CSS Custom Properties Only:** Use `var(--window-bg-color)`, `var(--card-bg-color)`, `var(--view-bg-color)`, `var(--border-color)`, `var(--accent-color)`, `var(--shade-color)`. Never use deprecated `@define-color` / `@theme_*` tokens, and never manually add internal GTK4 CSS nodes (e.g., `undershoot-start`/`undershoot-end`) via `add_css_class()`.
5. **Non-Blocking Main Thread:**
   - Never call `libsecret` / disk credential writes synchronously on every `notify["text"]` keystroke — debounce with `GLib.Timeout.add` and flush/remove the timer on dialog `closed`.
   - Never share a single `GLib.Cancellable` between read-only UI refreshes (diff, status) and mutating operations (commit, push, pull, stage, discard).
   - Always remove `GLib.Source` timeout IDs in `finally` / `dispose` / `closed` blocks.
6. **PTY / Terminal UTF-8 Integrity:** In `TerminalPanel.vala`, buffer trailing incomplete multi-byte UTF-8 sequences (0–3 bytes) across `read_async` chunks and skip NUL bytes (`0x00`) before converting to Vala strings.

---

## 4. Actions, Shortcuts & Command Palette Discipline

- **Single Source of Truth for Shortcuts:** Every accelerator in `src/Application.vala` (`set_accels_for_action`) must match `src/Window.vala` (`show_shortcuts_window()`) and `src/ui/CommandPaletteDialog.vala` verbatim.
- **No Silent No-Ops:** Window actions that require an active document (`get_active_document ()`) must show a helpful `show_toast (...)` when `d == null` rather than failing silently.
- **Undocked Panel Focus:** All `win.focus_*` actions (`editor`, `console`, `terminal`, `ai`) must check `dock_manager.is_panel_undocked (...)` and call `focus_undocked_panel (...)` before falling back to `dock_layout_state.activate_panel (...)`.
- **Toggle Synchronization:** All View ribbon toggles (`chk_line_no`, `chk_syntax`, `chk_wrap`, `chk_console`) must null-guard `d.source_view` / `d.source_buffer` and synchronize inside `sync_document_ui_toggles ()` while `syncing_ui_toggles = true`.

---

## 5. Scientific Execution & Polyglot Invariants

- **Python 3.9–3.14 Compatibility:** All injected Python snippets (e.g., `DataGridViewer.vala`, environment probes) must avoid Python 3.12+ f-string backslashes (PEP 701) and use positional `.iloc[...]` indexing on pandas `Series`/`DataFrame` objects.
- **R / `renv` & `BiocManager` Safety:** Never assume `renv` is installed just because a project has a Python `.venv`. Guard every `renv::` call with `if (requireNamespace('renv', quietly = TRUE))` and provide a clean fallback. Normalize `bioc:<pkg>` → `bioc::<pkg>` when passing mixed specs to `pak`/`renv`.
- **Strict Sandbox Integrity:** Never silently fall back to `uv pip install --system` when `is_sandboxed == true`; fail loudly with an actionable status message instead.
- **Quarto & Chunk Parsing:**
  - Preserve relative subdirectories under root `_quarto.yml` `output-dir:` when resolving expected output paths (`QuartoExportEngine.vala`).
  - Only consume `#|` chunk options inside executable chunks when they match `key: value`, and strip trailing unquoted `# comments` before assigning `output`, `fig-cap`/`fig.cap`, and `label`.
  - Respect quotes and whitespace around `=` in RMarkdown chunk headers (`{r, fig.cap = "My Plot", eval = FALSE}`).
  - Emit `{lang}` + `#| echo: true` only for executable engines (`r`, `python`, `julia`, `bash`, `sql`); emit plain fenced blocks for `json`, `yaml`, `typescript`.

---

## 6. UI Craft & Anti-Slop Rules

- **No Internal Jargon or Raw Syntax in Labels:** Never expose upstream hobby-app names (`Rewaita`, `Ptyxis`, `draw.io`) or parser syntax (`[ ]`, `{ }`, `[/ /]`) in user-facing labels. Put syntax hints in `tooltip_text` only.
- **No Blank Empty Panes:** Use a `Gtk.Stack` with a compact `Adw.StatusPage` (`css_classes = { "compact" }`) for empty states (`Environment`, `Elrond AI`, `Console`) instead of rendering empty `boxed-list` frames.
- **Semantic Color Honesty:** Reserve `--warning-color` for genuine warnings or missing runtimes—never for healthy default states like `System Environment`.
- **Minimum Pane Heights:** Clamp vertical `Gtk.Paned` splits (e.g., `Q2_BOTTOM_LEFT >= 240px` when `total_h >= 480`) and wrap welcome `StatusPage`s in `Gtk.ScrolledWindow` so composers and icons never clip.

---

## 7. Packaging & Release Checklist

- Keep version numbers synchronized across `meson.build`, `data/io.github.Antux912012.Imladris.metainfo.xml`, `snap/snapcraft.yaml`, `packaging/`, `flake.nix`, and Flatpak manifests.
- Validate AppStream metadata (`appstreamcli validate --no-net`) before tagging.
- Verify `.snap` squashfs archives (`unsquashfs -l`, `meta/snap.yaml`, `meta/gui/icon.png`, `.desktop`, `usr/bin/imladris`) before publishing.
- Never commit untracked build outputs (`build*`, `*.deb`, `*.rpm`, `*.snap`, `*.flatpak`, `*.AppImage`, `repo-*`).
