Name:           imladris
Version:        0.60.0
Release:        1%{?dist}
Summary:        Native scientific notebook studio for Quarto, R, Python, and Jupyter

License:        Apache-2.0
URL:            https://antux912012.github.io/imladris/
Source0:        %{name}-%{version}.tar.gz

BuildRequires:  gcc
BuildRequires:  gcc-c++
BuildRequires:  meson >= 0.60
%if 0%{?suse_version}
BuildRequires:  ninja
BuildRequires:  appstream-glib
%else
BuildRequires:  ninja-build
BuildRequires:  libappstream-glib
%endif
BuildRequires:  vala >= 0.56
BuildRequires:  desktop-file-utils
BuildRequires:  pkgconfig(gtk4) >= 4.18
BuildRequires:  pkgconfig(libadwaita-1) >= 1.8
BuildRequires:  pkgconfig(gtksourceview-5) >= 5.10
BuildRequires:  pkgconfig(webkitgtk-6.0)
BuildRequires:  pkgconfig(javascriptcoregtk-6.0)
BuildRequires:  pkgconfig(vte-2.91-gtk4) >= 0.76
BuildRequires:  pkgconfig(libcrypto) >= 3.0
BuildRequires:  pkgconfig(cairo)
BuildRequires:  pkgconfig(pangocairo)
BuildRequires:  pkgconfig(zlib)
BuildRequires:  pkgconfig(libsecret-1) >= 0.20
BuildRequires:  pkgconfig(libsoup-3.0)
BuildRequires:  pkgconfig(json-glib-1.0)
BuildRequires:  pkgconfig(gee-0.8)
BuildRequires:  pkgconfig(sqlite3)
BuildRequires:  pkgconfig(gio-2.0)
BuildRequires:  pkgconfig(glib-2.0)

Requires:       hicolor-icon-theme
Requires:       python3
Requires:       curl
Requires:       bzip2
Requires:       tar
Requires:       R-core
Requires:       python3-pip
Requires:       pandoc
Requires:       git
Recommends:     libreoffice-writer
Recommends:     texlive-scheme-basic
Recommends:     llama-cpp
Provides:       imladris-toolchain = %{version}-%{release}
Obsoletes:      imladris-toolchain < %{version}-%{release}

%description
Imladris is a native Linux polyglot document studio and scientific workbench
built with Vala, GTK4, Libadwaita, GtkSourceView 5, and WebKitGTK 6.0.
Featuring an adaptive ribbon interface and 4-quadrant RStudio-style docking,
Imladris provides a sub-second, distraction-free environment for technical authors,
biostatisticians, and data scientists. Includes Direct Editor Writing with local
and free-tier AI quota failover, GitHub Copilot OAuth, reproducible sandboxes,
and the integrated scientific runtime toolchain (R, Python, Pandoc, curl, bzip2, git).

%post
echo "=== Imladris Toolchain Dependency Check ==="
for cmd in Rscript python3 pandoc uv quarto pdflatex; do
    if command -v "$cmd" >/dev/null 2>&1; then
        echo "  [OK] $cmd -> $(command -v "$cmd")"
    else
        echo "  [OPTIONAL] $cmd not found on PATH"
    fi
done

%prep
%autosetup -n %{name}-%{version}

%build
%meson
%meson_build

%install
%meson_install

%check
export GSETTINGS_BACKEND=memory
%meson_test

%files
%license LICENSE COPYING NOTICE
%doc README.md
%{_bindir}/imladris
%{_libexecdir}/imladris-palantir-agent
%{_datadir}/applications/io.github.Antux912012.Imladris.desktop
%{_datadir}/metainfo/io.github.Antux912012.Imladris.metainfo.xml
%{_datadir}/glib-2.0/schemas/io.github.Antux912012.Imladris.gschema.xml
%{_datadir}/icons/hicolor/*/*/*
%{_datadir}/imladris/

%changelog
* Mon Dec 28 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.50.0-1
- UI/UX overhaul: Elrond AI pane clamping & compact welcome, Environment empty-state Stack, Mermaid Studio clean labels, neutral status badge
- IDE fixes: Focus Mode toggle, F1 help binding, Comment shortcut sync, View toggle guards, GitPanel split cancellables, debounced Galaxy saves
- Scientific fixes: DataGridViewer Py<3.12 & pandas .iloc, renv/sandbox guards, ChunkParser quote/comment handling, Quarto output-dir subdirs, PTY UTF-8/NUL buffering
- Add AGENTS.md and Alpine Linux packaging/APKBUILD

* Fri Dec 25 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.49.9-1
- Fix missing icons in Flatpak and startup tour (lowercase papirus theme, Adwaita fallback, git-branch-symbolic)
- Fix remaining Pango markup and use_markup ordering warnings

* Fri Dec 25 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.49.8-1
- Fix Flatpak manifests pinning stale tag v0.49.6 and make release-flatpak.yml always build the checked-out release tag

* Fri Dec 25 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.49.7-1
- Urgent fix for startup SIGSEGV on GTK 4.24 caused by missing NULL terminator in Gtk.Accessible.update_relation(LABELLED_BY, ...)
- Set use_markup = false before assigning title/subtitle on Adw.ActionRow/Adw.SwitchRow to eliminate Pango markup warnings

* Fri Dec 25 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.49.6-1
- BelfalasExportBridge, QA P0 audit/data/exec fixes, Secret portal, aarch64 AUR, COMPLIANCE.md

* Fri Dec 25 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.49.5-1
- CSS custom properties cleanup and GNOME 51 packaging refresh

* Thu Dec 24 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.49.4-1
- GNOME 51 / Python 3.14 runtime migration and version harmonization

* Thu Dec 24 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.49.3-1
- Switch default AI provider off removed Sulimo stub; atomic 0600 ai_config.json writes
- Fix GDPR --purge-user-data keyring schemas (GalaxyApiKey, WebSyncSession)
- Parallelize HarnessAndServerDetector probes; harden CyRestClient and native PDF BibTeX/math/table/Mermaid renderer
- Fix keyboard shortcut collisions, PTY hidden output loss, ExportService cleanup, and UI/CSS consistency
* Thu Dec 24 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.49.2-1
- Remove bundled in-process Sulimo C/Vulkan engine and obsolete vulkan-headers dependency
- Add HarnessAndServerDetector for local OpenAI-compatible servers and CLI harnesses
- Expand Cytoscape CyREST bridge with network listing, pull CX2, fit content, and node selection sync
- Add WebKitGTK DMA-BUF guard and org.freedesktop.secrets support for strict confinement

* Fri Dec 18 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.49.1-1
- Release 0.49.1: Deep security & stability fixes (JSC plugin sandbox hardening, SQLite/WebView/Mallorn/MCP/Copilot fixes) and multi-distro packaging updates.

* Mon Dec 07 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.47.0-1
- Release 0.47.0: Sulimo (v0.4.0) in-process local inference engine integration and Elrond-mini-test-llm support.

* Sun Dec 06 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.46.4-1
- Release 0.46.4: Security hardening, bug fixes, GTK4/Libadwaita 4.18/1.8 modernization, ASD-STE100 documentation, and Snap/Flatpak manifest optimizations.

* Sat Nov 28 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.45.0-1
- Release 0.45.0: Qualitative Analysis Engine, Bidirectional Cytoscape Bridge, 11-Domain Help Hub, security hardening, and Haswell-to-modern optimizations.

* Thu Nov 26 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.44.0-1
- Release 0.44.0: Multi-screen popouts, packaging, and UI refinements.

* Wed Nov 25 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.43.2-1
- Release 0.43.2: Strict in-sandbox Flatpak toolchain isolation (no host flatpak-spawn escape, bundled micromamba/uv/quarto/pandoc, hidden Host toggle in Flatpak).

* Mon Nov 23 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.43.1-1
- Release 0.43.1: RTF creation crash fix, EGM security & thread-safety audit fixes, and Apache-2.0 packaging alignment.

* Sun Nov 22 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.42.0-1
- Release 0.42.0: Elrond AI Hardware Auto-Optimizer, Flatpak Host Bridge & Kernel Routing, and Redesigned Native Chat UI:
  * Elrond AI Hardware Auto-Optimizer: Added ElrondHardwareProbe (llama-server --list-devices, 5-tier GPU/iGPU/CPU classification), ElrondOptimizer flag profiles, elrond-auto-optimize/elrond-compute-mode GSettings, 15s /health monitoring with automatic CPU fallback and toast notice, and active hardware profile badge in Preferences.
  * Flatpak Host Bridge & Kernel Routing: Added HostBridge (flatpak-spawn --host --watch-bus), single-shot EnvDiscovery (uv, Conda, venv, rig/Host R, Quarto), ExecutionRouter with Quarto/R/Python kernel selector and Host/Sandbox scope toggle, and unpinned latest R/CRAN toolchain support.
  * Redesigned Elrond AI Chat Panel: Native Adw.ToolbarView layout, searchable session popover, Adw.StatusPage empty state, tactile ElrondComposer with removable context chips and @ attachment, 30ms throttled streaming Markdown, collapsible thinking row, and GtkSource.View code blocks.

* Sat Nov 14 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.25.0-1
- Release 0.25.0: Free-Tier AI APIs, Automatic Quota Failover, GitHub Copilot OAuth, Positron-Style Direct Editing & Security Hardening:
  * Functions Added: Free-tier AI providers (Groq, Cerebras, OpenRouter Free, GitHub Models, FreeLLMAPI Local) with HTTP 429 automatic failover and privacy opt-in (free_api_consent_accepted).
  * Functions Added: GitHub Copilot OAuth Device Flow authentication (CopilotAuthService) with libsecret storage and OpenAI-compatible chat completions.
  * Functions Added: Positron/RStudio-style Direct Editor Writing (AiBufferEditHelper & ElrondChatPanel: Apply to Selection, Update Active Chunk preserving #| options, Improve Writing, Refactor Code, Fix Syntax) with single-step Ctrl+Z undo.
  * Improvements: Replaced legacy inline editing popover with unified direct-buffer Elrond workflow; PackageIndexCache zero-phone-home on-demand loading; updated About dialog, AppStream metadata, desktop keywords, and packaging descriptions.
  * Bugs Fixed: MCP execute_code disabled by default behind IMLADRIS_MCP_ALLOW_EXEC=1 with strict binary allowlist; GALAXY_API_KEY isolated in subprocesses; Mallorn Zip Slip path validation; shell-free micromamba download via Soup.Session + libarchive; \uFFFC anchor stripping on save; dock popout widget stealing & tab-close window leak fixes; CommandPaletteDialog action prefix fixes; DocumentAdapter static race condition fix.

* Fri Nov 13 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.24.2-1
- Release 0.24.2: Complete bundled Papirus symbolic icon pack via GResource (following 0.24.0/0.24.1 scientific bridges & toolchain setup).

* Fri Nov 13 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.23.0-1
- Release 0.23.0: GNOME/Libadwaita Interface Overhaul, Elrond AI Redesign, and WebKitGTK 6.0 Preview Stability:
  * Progressive-disclosure Welcome screen with Quick Start actions and expandable templates row.
  * Zero-chrome empty state automatically hiding toolbar ribbons, tab bar, and status bar when idle.
  * Redesigned Elrond AI Copilot with active provider pill, selection context chip, and rich Pango formatting.
  * Preview-first inline assistance popover with one-click code generation, regeneration, and replacement.
  * Decluttered 4-pane workbench headers into maximize and view-more popover controls.
  * Consolidated preferences with new Workspace & Editor customization controls and compact zoom popover.
  * Fixed WebKitGTK 6.0 preview rendering across Wayland, Flatpak, and GTK 4.18+ with zero-leak lifecycle.

* Thu Nov 12 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.22.0-1
- Release 0.22.0: GTK4 GSK Hardware Acceleration, Animation Physics & Command Palette:
  * Configures GTK4 GSK hardware acceleration (OpenGL NGL and Vulkan SPIR-V pipelines) with Cairo CPU fallback.
  * Adds configurable animation physics: Alacritty Crisp (65ms), PuTTY Instant (0ms), and Libadwaita Smooth (180ms).
  * Introduces steady non-blinking cursor mode across code editor and REPL terminals.
  * Implements Universal Command Palette (Ctrl+Shift+P / Ctrl+K) with fuzzy action discovery.
  * Integrates inline code chunk execution runtime duration telemetry HUD (Out [n]: ✔ ms/s).
  * Adds Quarto slide deck (RevealJS, Beamer) and symposium poster (Typst) scaffolding templates and export.

* Thu Nov 12 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.21.0-1
- Release 0.21.0: VS Code-grade Offline Polyglot IntelliSense & Bracket Auto-Pairing:
  * Non-AI deterministic completion engine (CodeIntelliSenseEngine) for R, Python, Quarto #| options, YAML, and LaTeX.
  * Live buffer variable and function AST scanning and active REPL session variable introspection.
  * Real-time DataFrame column completion ($) and R package namespace navigation (::).
  * BracketAutoPairController for smart auto-closure of (), [], {}, "", \'\', ``, overtype skip-over, and selection wrapping.
  * Manual completion invocation via Ctrl+Space and preference toggles in SettingsManager.

* Thu Nov 12 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.18.0-1
- Release 0.18.0: Arekyer Galaxy-to-Quarto Provenance Bridge & MathChemStudio:
  * Implement Arekyer (Imladris.Bridges.Arekyer) Galaxy-to-Quarto provenance bridge.
  * Standardize reproducible httr2 (R) and pandas (Python) data loaders.
  * Integrate libsecret-1 system keyring for secure credentials and isolated subprocess injection.
  * Introduce MathChemStudio for natural mathematical and chemical formula input with LaTeX/Markdown export.
  * Implement .Rproj project file creation and management.
  * Enhance Jupyter Notebook (.ipynb) source structures for full feature parity.

* Mon Nov 09 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.17.0-1
- Release 0.17.0: Galaxy Project API & BioBlend Integration:
  * Add native Galaxy REST API client for histories, datasets, and user authentication.
  * Add dedicated Galaxy History Inspector in Quadrant 3 with live execution state tracking.
  * Implement single-click reproducible R and Python Quarto code chunk generator.
  * Add Libadwaita Galaxy authentication preferences dialog with instant server validation.
  * Secure credential storage adhering to GDPR Article 25 and CRA standards.

* Mon Nov 09 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.16.0-1
- Release 0.16.0: Codebase Deduplication, Performance Optimization & Stability Update:
  * Eliminate duplicated inline chunk output widget and dead export pipeline methods.
  * Optimize DocumentPage buffer change debounce and snapshot serialization.
  * Pre-compile regular expressions for Markdown styling and Shiny stream parsing.
  * Optimize Flatpak host runtime resolution to prevent duplicate IPC roundtrips.
  * Guard DataGridViewer column removal against infinite UI thread blocking.
  * Expand fenced chunk parser detection for polyglot languages.

* Sun Nov 08 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.15.0-1
- Release 0.15.0: RStudio Functional Parity across 4-Quadrant Workbench:
  * Add HistoryManager service with .Rhistory sync, readline Up/Down navigation, and export.
  * Add dedicated History (Quadrant 3) and Packages (Quadrant 4) dock panels.
  * Upgrade Plots panel to multi-plot gallery deck with zoom popout, image/PDF export, and clipboard texture copy.
  * Upgrade Files panel with New Folder, New File, Delete, Rename, and Set Working Directory.
  * Integrate Help documentation browser with R Rd2HTML pipeline.
  * Categorize Environment into Data (with 1-click View), Values, and Functions with live search.
  * Implement Run Chunks Above and Clear Console execution actions.

* Wed Oct 28 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.14.1-1
- Release 0.14.1: Live Preview Stability, Pandoc Export, and Crash Fixes:
  * Implement GLib.ApplicationFlags.HANDLES_OPEN and application open hooks to resolve file opening crash.
  * Resolve Gtk.IconTheme display singleton assertion crash.
  * Resolve WebKit WebProcess crash loop and squashed live preview pane sizing on laptop screens.
  * Enable Pandoc HTML (standalone + embedded resources) and PDF export pipeline with fallback renderers.
  * Sanitize Pango markup across preferences and plugin descriptions.

* Wed Oct 28 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.14.0-1
- Release 0.14.0: Environment Management & Dataframe Viewer, Detachable Dynamic Docking, and Integrated Elrond AI Copilot Tab:
  * Global Environment toolbar with broom variable cleanup (Adw.AlertDialog confirmation) and dynamic REPL inspection.
  * Interactive virtualized Matrix & Dataframe Viewer (Gtk.ColumnView + Gio.ListStore) with column sorting, filtering, and R View(x) hooks.
  * Customizable detachable panel layout engine with 2x2 Quad, Left Tall, and Right Tall topologies, floating window undocking/redocking, and ~/.config/imladris/layouts/ preset persistence.
  * Integrated Elrond AI Copilot tab in bottom-left quadrant with context chips (+Active File, +Dataframe Schemas, +Last Error), and one-click 'Insert at Cursor' and 'Run in Console' code actions.

* Wed Oct 28 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.13.1-1
- Release 0.13.1: Security hardening and live preview fix: resolve WebKitGTK inner sandbox credential handshake abort in Flatpak, provide directory base URI resolution for relative images/assets, add WebProcess crash recovery, sanitize plugin IDs and block symlinks in archive extraction, protect workspace files against path traversal, optimize real-time buffer word count to streaming zero-allocation, clean deprecated Libadwaita API calls, and enforce window close cleanup.

* Wed Oct 28 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.13.0-1
- Release 0.13.0: Obsidian-style JavaScript Extension & Plugin Engine (javascriptcoregtk-6.0 / JSC.Context) with VM isolation, declarative imladris UI and editor bridge, permission guardrails, one-click .implugin/.zip archive bundle import with Adw.AlertDialog consent modal, and Preferences Extensions manager.

* Wed Oct 28 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.12.2-1
- Release 0.12.2: Comprehensive Conventional Software Architecture and Engineering Audit refactoring: dormant code elimination, GObject tab lifecycle memory leak remediation, syntax mapping correction for .qmd files, zero-allocation frontmatter scanning, and command pipeline optimizations.

* Wed Oct 28 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.12.1-1
- Release 0.12.1: Elrond Local AI Server Bridge (Ollama, LM Studio, Cherry Studio, LocalAI) and Antigravity CLI (agy) harness integration; interactive file manager picker for image and video insertion with sandboxed /img auto-copy; Quarto video shortcodes and live HTML5 video preview rendering; About Imladris dialog.

* Wed Oct 28 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.12.0-1
- Release 0.12.0: Internal llama.cpp engine rework, GNOME 51 Adw.Spinner modernization, inline editing toggle, left/right side panel docking, official vector AI model logos, and comprehensive architecture blueprint.

* Wed Oct 28 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.11.0-1
- Release 0.11.0: 3-stop Elrond assistance slider, distro-aware llama.cpp setup, Vulkan/CUDA backend toggle, and comprehensive codebase deduplication and performance optimizations.

* Tue Oct 27 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.10.0-1
- Release 0.10.0: Unified 'Write with Elrond Assistance (AI)' zero-config local copilot with Qwen2.5-Coder-3B, live RAM/VRAM telemetry status bar, and dedicated Packages Ribbon Tab with O(log N) binary search autocomplete and pak/uv acceleration.

* Mon Oct 26 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.9.0-1
- Release 0.9.0: Automated micromamba data science toolchain manager and runtime resolution hierarchy.

* Mon Oct 26 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.8.0-1
- Release 0.8.0: Transparent host R interpreter discovery and execution in Flatpak via flatpak-spawn, shared cache for plotting artifacts, and real-time package compilation log streaming.

* Mon Oct 26 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.7.0-1
- Release 0.7.0: 11-pillar expansion with clean UI launch modal, ribbon state machine, RStudio-style package installer, interactive console and inline code chunk outputs, pwd synchronization, and RStudio/Jupyter sandboxed exports.

* Mon Oct 26 2026 Antonio De Gaetano <antux912012@users.noreply.github.com> - 0.6.0-1
- Release 0.6.0: Categorized creation pop-up dialog, Sandboxed vs Standard project engine, .mallorn format, ODT/ODP export pipeline.
