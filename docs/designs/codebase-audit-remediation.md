# Imladris Codebase Audit & Remediation Plan

- **Status:** Approved / Implementing
- **Owner:** Antonio De Gaetano (`@Antux912012`)
- **Affected Components:** `meson.build`, `data/style.css`, `data/elrond-chat.css`, `src/Application.vala`, `src/Window.vala`, `src/McpServer.vala`, `src/core/*`, `src/services/*`, `src/bridges/*`, `src/runners/*`, `src/ui/*`

## 1. Problem Statement & Goal
Audit Imladris (`v0.46.3`) across security, bugs/async safety, GTK4/Libadwaita library modernization, dormant/duplicated code, and ASD-STE100 documentation compliance, then apply verified fixes without regressing existing functionality.

## 2. Non-Goals & Scope Boundaries
- No breaking changes to `.mallorn` archive format, GxP lockfile schema, or MCP tool signatures.
- No removal of `test_mallorn_sandbox` test coverage.

## 3. Remediation Matrix
1. **Security:** HTTPS enforcement for non-loopback `WebSyncClient` & `PackagesRibbonBar.install_from_github`; `-no-shell-escape` on all `LatexBuildRunner` / `ExportService` TeX invocations; `LayoutSerializer.load_layout` path sanitization; `SandboxController` `Json.Builder` for `kernel.json`; `ToolchainManager` SHA-256 verification before extraction.
2. **Bugs, Signal Leaks & Performance:** `GalaxyPanel` & `AiSettingsDialog` singleton handler cleanup; `PersistentPanelRegistry` post-`yield` `doc_page` null guard & `GLib.File` null guards across `Window`/`dialogs`; `filter_packages_ui` row-visibility optimization; async `MallornManager` pack/unpack offloading in `Window`.
3. **GTK4 / Libadwaita Modernization:** Bump `meson.build` to `gtk4 >= 4.18` & `libadwaita-1 >= 1.8`; replace `get_style_context().add_provider()` in `PaletteSelectorWidget`; migrate `@define-color`, `@*_color`, `alpha()`, `shade()`, `mix()` in `style.css`, `elrond-chat.css`, and `SettingsManager.vala` to CSS custom properties (`--*`) and `color-mix(in srgb, ...)`.
4. **Duplication, Stale Constants & ASD-STE100 Docs:** Sync `APP_VERSION`/`MCP_VERSION` to `0.46.3`; deduplicate `CyRestClient.bytes_to_utf8` and `clear_listbox`; add/tighten ASD-STE100 docstrings (`<= 25` words/sentence, active voice).

## 4. Verification Criteria
- `meson compile -C build-audit` and `meson test -C build-audit --print-errorlogs` pass cleanly in `localhost/imladris-fedora-builder:latest`.
- `glib-compile-schemas --strict --dry-run data/` and `appstreamcli validate` pass.
