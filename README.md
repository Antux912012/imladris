<!-- gnome51-latest-release -->
> **Latest Release (`v0.60.0` — GNOME 51 / Python 3.14):** Migrated to `org.gnome.Platform//51` with harmonized version metadata, updated Flatpak/Snapcraft packaging, and AppStream release notes.  
> [GitHub Release](https://github.com/Antux912012/imladris/releases/tag/v0.60.0) · [Snapcraft](https://snapcraft.io/imladris)
<!-- /gnome51-latest-release -->

<!--
SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
SPDX-License-Identifier: Apache-2.0
-->

<p align="center">
  <img src="data/icons/hicolor/256x256/apps/io.github.Antux912012.Imladris.png" alt="Imladris Logo" width="128" height="128">
</p>

<h1 align="center">Imladris</h1>
<h3 align="center">Native GTK4 R, Python, Bioconductor &amp; Quarto IDE</h3>

<p align="center">
  <em><strong>&lt; 120 MB idle RAM</strong> · <strong>&lt; 0.6s cold startup</strong> · <strong>Air-Gapped &amp; GxP Provenance</strong> — A compiled Vala/GTK4 scientific workbench for biostatistics, bioinformatics, and reproducible technical publishing without Electron overhead.</em>
</p>

<p align="center">
  <a href="https://antux912012.github.io/imladris/"><img src="https://img.shields.io/badge/Website-Landing%20Page-88C0D0?style=flat-square&logo=googlechrome&logoColor=white" alt="Landing Page"></a>
  <a href="https://flatpark.org/apps/io.github.Antux912012.Imladris/"><img src="https://img.shields.io/badge/Flatpark-io.github.Antux912012.Imladris-4B89AC?style=flat-square&logo=flatpak&logoColor=white" alt="Flatpark"></a>
  <a href="https://snapcraft.io/imladris"><img src="https://snapcraft.io/en/dark/install.svg" alt="Get it from the Snap Store" height="24"></a>
  <a href="https://github.com/Antux912012/imladris/wiki"><img src="https://img.shields.io/badge/Docs-Technical%20Wiki-5E81AC?style=flat-square&logo=readthedocs&logoColor=white" alt="Technical Wiki"></a>
  <a href="https://github.com/Antux912012/imladris/releases/tag/v0.60.0"><img src="https://img.shields.io/badge/Release-v0.60.0-blue?style=flat-square" alt="Release v0.60.0"></a>
  <a href="https://github.com/Antux912012/imladris-on-web"><img src="https://img.shields.io/badge/Sister%20Project-Imladris%20on%20Web-2496ED?style=flat-square" alt="Imladris on Web"></a>
  <img src="https://img.shields.io/badge/GTK4%204.18%2B%20%2F%20Libadwaita-1.8%2B-blue?style=flat-square" alt="Toolkit">
  <img src="https://img.shields.io/badge/License-Apache--2.0-brightgreen?style=flat-square" alt="License">
</p>

<p align="center">
  <strong><a href="https://antux912012.github.io/imladris/">Landing Page</a></strong> ·
  <strong><a href="https://github.com/Antux912012/imladris/releases/tag/v0.60.0">Download v0.60.0 (.deb / .rpm / Flatpak / AUR / NixOS)</a></strong> ·
  <strong><a href="https://github.com/Antux912012/imladris-on-web">Imladris on Web (Self-Hosted)</a></strong> ·
  <strong><a href="https://github.com/Antux912012/imladris/wiki">Technical Wiki</a></strong> ·
  <strong><a href="docs/paper/imladris-scientific-paper.qmd">Scientific Paper</a></strong> ·
  <strong><a href="docs/IMLADRIS_PRODUCTION_ARCHITECTURE_BLUEPRINT.md">Production Blueprint</a></strong>
</p>

---

## Executive Summary &amp; Technical Rationale

Scientific computing teams in pharma, biotech, academia, and regulated R&amp;D face two recurring operational bottlenecks:

1. **Workstation Resource Contention**: Electron- and JVM-based IDEs typically consume 1.2–2.5 GB of RAM at idle before loading a single dataset, competing directly with statistical models, genomic matrices, and local LLM inference.
2. **Governance &amp; Reproducibility Gaps**: Ad-hoc scripts, unpinned environments, and cloud-coupled AI tooling complicate GxP audits, PHI/PII compliance, and cross-team handoffs.

**Imladris** compiles directly to native machine code using **Vala**, **GTK4**, **Libadwaita**, **GtkSourceView 5**, and **WebKitGTK 6.0**, maintaining **&lt; 120 MB idle RAM** and **&lt; 0.6s cold startup**. A Haswell-to-modern `GSK_RENDERER` guard provides rendering resilience across hardware generations from Intel 4th-Gen integrated graphics to modern discrete GPUs.

For teams requiring browser-based multi-user co-authoring, inline peer review, and container orchestration on lab or university servers, see the self-hosted sister project **[Imladris on Web](https://github.com/Antux912012/imladris-on-web)** (with offline-first sync).

| Operational Dimension | Electron / JVM Desktop IDEs | Imladris (`v0.60.0`) |
| :--- | :--- | :--- |
| **Idle Memory Footprint** | 1.2–2.5 GB RAM | **&lt; 120 MB RAM** (native Vala/GTK4 binary) |
| **Cold Startup Latency** | 4.0–9.0 seconds | **&lt; 0.6 seconds** |
| **GPU &amp; Renderer Resilience** | Chromium GPU process overhead | Haswell (Intel 4th-Gen) to modern GPU `GSK_RENDERER` guard |
| **AI &amp; Data Governance** | Cloud-coupled subscriptions | Local `llama.cpp`/Ollama/LM Studio, Air-Gapped Mode, PHI/PII Lock, `/etc/imladris/policy.json`, opt-in Cloud failover |
| **Workbench Ergonomics** | Fixed IDE chrome | Dual-mode: Focus Writer (`.md`/`.html`/`.rtf`) + 4-Quadrant / 6-Quadrant Workbench (`.qmd`/`.Rmd`/`.ipynb`/`.R`/`.py`) |
| **Clinical &amp; Genomic Tooling** | External calculators &amp; manual downloads | **Clinical Biostatistics (Elbereth)** (ICH E9 / CDISC), **Galaxy Workflow Bridge (Arekyer)**, **AlphaFold 3D Viewer (Taniquetil)**, **Bio-Entity &amp; RT-qPCR (Yavanna)** |
| **Audit &amp; Portability** | Machine-local state drift | Cryptographic SHA-256 `<document>.provenance.lock.json`, `.Rproj`, `.mallorn` bundles, `renv`/`.venv`/micromamba, **Bioconductor** |

> **Trademark &amp; Affiliation Notice:** Imladris is an independent open-source project and is not affiliated with, sponsored by, or endorsed by Posit PBC (RStudio, Quarto), Project Jupyter, Bioconductor, the Galaxy Project, Cytoscape, GitHub/Microsoft (GitHub Copilot, VS Code), Google DeepMind / EMBL-EBI (AlphaFold), Ollama, LM Studio, or Zotero.

---

## Visual Overview (v0.60.0)

<p align="center">
  <img src="data/screenshots/v0.50/01-workbench.png" alt="Imladris v0.60.0 Scientific Workbench" width="100%">
  <em>Figure 1: Imladris v0.60.0 multi-pane scientific workbench with Quarto source editor, live WebKitGTK 6.0 preview, console, Elrond AI, environment inspector, and file browser.</em>
</p>

<table width="100%">
  <tr>
    <td width="50%" align="center">
      <img src="data/screenshots/v0.50/02-terminal.png" alt="Integrated Terminal & Live Preview" width="100%"><br>
      <em>Figure 2: Integrated PTY terminal with multi-byte UTF-8 buffering alongside live HTML5 preview.</em>
    </td>
    <td width="50%" align="center">
      <img src="data/screenshots/v0.50/03-command-palette.png" alt="Command Palette" width="100%"><br>
      <em>Figure 3: Command Palette (Ctrl+K) with instant search across execution, editing, and navigation actions.</em>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="data/screenshots/v0.50/04-preferences.png" alt="Preferences & Color Palettes" width="100%"><br>
      <em>Figure 4: Preferences dialog with system/light/eye-friendly/dark themes, accent colors, and palettes.</em>
    </td>
    <td width="50%" align="center">
      <img src="data/screenshots/v0.50/05-mermaid-studio.png" alt="Visual Flow & Mindmap Studio" width="100%"><br>
      <em>Figure 5: Visual Flow &amp; Mindmap Studio with clean shape labels and two-way Mermaid code sync.</em>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="data/screenshots/v0.50/06-math-chem-studio.png" alt="Math & Chemical Reaction Studio" width="100%"><br>
      <em>Figure 6: Math &amp; Chemical Reaction Studio with auto-detected LaTeX structures and quick-insert palette.</em>
    </td>
    <td width="50%" align="center">
      <img src="data/screenshots/v0.50/07-help-hub.png" alt="Help & Manuals Hub" width="100%"><br>
      <em>Figure 7: Built-in Help &amp; Manuals Hub (F1) with searchable R, Python, Quarto, and bioinformatics guides.</em>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="data/screenshots/v0.50/08-panel-manager.png" alt="Panels & Displays Manager" width="100%"><br>
      <em>Figure 8: Panels &amp; Displays manager for 2×2, 3×2 ultrawide, Tall, and multi-screen popout layouts.</em>
    </td>
    <td width="50%" align="center">
      <img src="data/screenshots/v0.50/09-package-manager.png" alt="Packages Ribbon Bar" width="100%"><br>
      <em>Figure 9: Unified R (CRAN / Bioconductor / renv) and Python (PyPI / uv) package installer ribbon.</em>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="data/screenshots/v0.50/10-collapsed-ribbon.png" alt="Collapsed Ribbon Mode" width="100%"><br>
      <em>Figure 10: Collapsed ribbon deck (Ctrl+F1) maximizing vertical workspace height.</em>
    </td>
    <td width="50%" align="center">
      <img src="data/screenshots/v0.50/11-toolchain-setup.png" alt="Toolchain Setup" width="100%"><br>
      <em>Figure 11: First-run Micromamba Toolchain Setup for isolated Python, R, LaTeX, and Quarto environments.</em>
    </td>
  </tr>
</table>

---

## What's New in v0.60.0 (and Recent Highlights)

### Security, Reliability &amp; Multi-Arch Packaging (`v0.60.0`)
* **Hardened Execution &amp; IPC**: Tightened MCP Server auth/CSRF and WebSync path validation, Mallorn sandbox controls, and SQLite/UI reliability fixes across the workbench.
* **Multi-Distribution Packages**: Updated `.deb`, `.rpm`, Flatpak (`io.github.Antux912012.Imladris`), Snapcraft (`core26`), AUR `PKGBUILD`, and NixOS `flake.nix` (`x86_64-linux` &amp; `aarch64-linux`).

### Coding View, PTY Terminal, Git & Lazy LSP (`v0.60.0`)
* **Coding View (`Ctrl+Alt+3`)**: Familiar 3-column VS Code / Codium / Zed layout (`LayoutTopology.CODING_IDE`) alongside 4-Quadrant, 6-Quadrant Ultrawide, and Focus Mode.
* **Embedded POSIX PTY Terminal (`pty_native.c` + `TerminalPanel`)**: Interactive `xterm-256color` shell (`bash`/`zsh`, `ssh`, `conda`, `squeue`) with non-blocking async I/O, ANSI SGR colors, `Ctrl+C` (`SIGINT`), and lazy spawn on `map`.
* **Git Source Control Panel (`GitService` + `GitPanel`)**: Branch switcher, ahead/behind badges, stage/unstage/discard, `Ctrl+Enter` commit, pull/push, and `GtkSource.View` unified diff viewer.
* **Lazy LSP Client (`LspClient`)**: Auto-discovers `pyright-langserver`, `pylsp`, `ruff`, and `R languageserver` on demand with JSON-RPC 2.0 completion & `publishDiagnostics`.
* **Remote-SSH / SSHFS & HPC Slurm Bridge (`Ctrl+Alt+H`)**: Connect to university/institute HPC login nodes, mount remote workspaces via SSHFS, and monitor live `squeue` jobs.
* **AlphaFold 3D Structure Viewer (Taniquetil) &amp; Editorial Color Swatches**: Interactive offline 3D C-alpha pLDDT protein viewer (`Structure3DWindow`) and the `editorial-color-themes` plugin (Coastal Aqua, Deep Navy, Crimson Berry, Periwinkle, Terracotta Coral, Warm Mocha, etc.).

### Qualitative Analysis Engine (`v0.60.0`)
* **Plain-Text Coding &amp; ALCOA+ Provenance**: Stores inline Pandoc `{.qual}` spans backed by an SQLite WAL sidecar (`.imladris-qual.db`), SHA-256 Source Data Verification (SDV), and an immutable ALCOA+ `audit_log`.
* **Blinded Dual-Coding &amp; Evidence Matrix**: Includes a Blinded Dual-Coding mode, a hierarchical Codebook Sidebar, and a virtualized Evidence Matrix with Quarto, CSV, and TSV export.
* **Biostatistical Agreement &amp; Enrichment**: Computes Cohen's Kappa, Fleiss' Kappa, Krippendorff's Alpha, Fisher's Exact enrichment, and Thematic Saturation Curves natively.

### Bidirectional Cytoscape Bridge &amp; Native Graph View (`v0.60.0`)
* **CyREST &amp; Exchange Formats**: Connects bidirectionally to Cytoscape over CyREST (`localhost:1234`) with lossless CX2 and GraphML exchange.
* **Native GTK4/Cairo Qualitative Graph View**: Renders interactive concept and co-occurrence graphs directly inside the workbench without external runtime overhead.

### 11-Domain Help &amp; Documentation Hub (`v0.60.0`)
* **Offline-First Reference**: Provides an 11-domain Help &amp; Documentation Hub with manual ETag updates, a SHA-256-verified offline cache, and `F1` symbol lookup.
* **Hardware Renderer Guard**: Includes the Haswell-to-modern `GSK_RENDERER` guard for stable rendering on Intel 4th-Gen through current GPUs.

### Recent Highlights (`v0.43.0`–`v0.60.0`)
* **Threaded Review Notes Sidebar (`Ctrl+Alt+M` / `Ctrl+Shift+R`)**: Left/right collapsible peer-review sidebar anchored to line ranges via `Gtk.TextMark` and gutter badges, persisted in `.imladris/reviews/*.comments.json` sidecars with fuzzy re-anchoring, multi-reviewer merge, and Markdown rebuttal export.
* **18 Ptyxis / Rewaita Color Palettes**: Light and dark workspace palettes paired with GNOME Accent Colors and Eye-Friendly sepia mode.
* **6-Quadrant Ultrawide &amp; Multi-Screen Popouts**: Supports 6-quadrant ultrawide layouts, persistent multi-screen independent panel popouts, and a Panel Manager.
* **DOCX Export &amp; Bio-DataGrid Inspection**: Adds DOCX export alongside Polars, AnnData, Seurat, and `DESeqDataSet` DataGrid inspection with column pagination, `.gz`/`.vcf`/`.bed`/`.gtf` preview, and multi-species Ensembl resolution in Yavanna.

---

## Domain Capabilities

### Clinical Biostatistics &amp; Regulated R&amp;D
* **GxP Provenance Lockfiles**: Generates cryptographic SHA-256 provenance manifests (`<document>.provenance.lock.json`) on export.
* **Clinical Biostatistics (Elbereth / `Imladris.Bridges.Elbereth`)**: ICH E9 sample size and statistical power models (Two-Sample Continuous, Proportions with Casagrande-Pike correction, Schoenfeld Log-Rank Survival, and unequal-allocation R verification) with Cairo power curves and CDISC ADSL Table 1 / ADTTE Kaplan-Meier / Cox regression code generation.
* **Enterprise Policy Controls**: Air-Gapped Mode, PHI/PII Data Lock, `/etc/imladris/policy.json` administrator lock enforcement, offline readiness verification, and explicit MCP read-only/audit controls (`IMLADRIS_MCP_READONLY=1`, `IMLADRIS_MCP_AUDIT=1`).

### Bioinformatics &amp; Structural Biology
* **Galaxy Workflow Bridge (Arekyer / `Imladris.Bridges.Arekyer`)**: Connects to `usegalaxy.eu`, `usegalaxy.org`, or `usegalaxy.org.au` with `libsecret-1` credential storage to inspect history datasets and inject reproducible `httr2` / `pandas` retrieval code.
* **AlphaFold 3D &amp; Sequence Bridge (Taniquetil / `Imladris.Bridges.Taniquetil`)**: Searches AlphaFold DB / PDB structures, plots per-residue pLDDT confidence, and generates R (`bio3d`) or Python (`biotite`) analysis blocks.
* **Bio-Entity &amp; RT-qPCR Studio (Yavanna / `Imladris.Bridges.Yavanna`)**: Queries UniProtKB and multi-species Ensembl (including GRCh38) alongside oligo length, GC%, melting temperature ($T_m$), and molecular weight calculations.

### Data Science, Polyglot Notebooks &amp; Technical Publishing
* **Dual-Mode Workbench**:
  * **Focus Mode**: Distraction-free authoring for `.md`, `.html`, and WYSIWYG `.rtf` (`RtfCodec` + `RtfEditorView`).
  * **4-Quadrant / 6-Quadrant Workbench (`RStudioDockGrid`)**: GtkSourceView 5 editor (Q1), persistent R/Python/Julia/SQL/Bash REPLs (Q2), Environment/Outline/Citations/Galaxy inspector (Q3), and File Browser/Cairo Plots/Packages/WebKitGTK 6.0 Preview/Shiny viewer (Q4).
* **Lossless Notebook &amp; Project Parity**: Round-trip `.ipynb` (`nbformat` 4.5) preserving cell IDs, execution counts, outputs, and metadata; 1:1 `.Rproj` compatibility; `.mallorn` (`tar.zst`/`zip`) project bundles; `renv`/`.venv`/micromamba environment management.
* **Polyglot IntelliSense &amp; Authoring Tools**: Live `refilter()` with fuzzy highlighting (`Ctrl+Space`), `@fig-*`/`@tbl-*`/`@sec-*`/`@eq-*` cross-references, R `library()` and named argument completion, live REPL DataFrame column discovery (`$` / `.`), Quick Table Picker (`Ctrl+Alt+T`), Natural Math &amp; Chemistry (`Ctrl+M`), and bi-directional Mermaid Flow Studio (`Ctrl+Shift+D`).
* **Publisher &amp; Presentation Templates**: Built-in templates for IEEE, ACM (`acmart`), Springer LNCS (`llncs`), Elsevier (`elsarticle`), Nature, PLOS ONE, APS (`revtex4-2`), NeurIPS, ICML, MDPI, and Beamer/Quarto/Marp/Reveal.js/Slidev/Typst decks.
* **Multi-Format Export (`ExportService` + `export_native.c`)**: Built-in Cairo + Pango A4 vector PDF renderer, zero-dependency zlib PKZIP OASIS ODT/ODP packagers, RTF serializer, and headless Quarto/RMarkdown/Pandoc/LaTeX compilation for **DOCX**, HTML, PDF, RevealJS, Beamer, and Typst.

### <img src="data/icons/hicolor/256x256/apps/ai-elrond.png" alt="Elrond AI" width="22" height="22"> Elrond AI &amp; Hardware Auto-Optimizer
* **Hardware Auto-Optimizer (`ElrondHardwareProbe`, `ElrondOptimizer`)**: Probes `llama-server --list-devices`, `/proc/meminfo`, and CPU cores across 5 tiers (NVIDIA, AMD, Intel Arc, iGPU, CPU), with 15-second `/health` crash recovery and automatic CPU fallback.
* **Local Offline &amp; Cloud Failover**: Manages ten curated Hugging Face GGUF presets via `llama-server` plus Ollama/LM Studio, or opt-in cloud providers (Gemini with account model discovery, Claude, OpenAI, GitHub Copilot OAuth, Groq, Cerebras, OpenRouter `:free`, GitHub Models) with HTTP 429 failover.
* **Direct Editor Writing (`Ctrl+Shift+E`)**: Streams code directly into active chunks or selections with inline diff preview, preserving Quarto `#|` options and supporting single-step `Ctrl+Z` undo.

---

## Architecture &amp; Module Map

```text
+-----------------------------------------------------------------------+
|                       GTK4 / Libadwaita UI Layer                      |
|  Window (HeaderBar + Ribbons + 4-Pane RStudioDockGrid + StatusBar)    |
+-----------------------------------+-----------------------------------+
                                    |
        +---------------------------+---------------------------+
        v                           v                           v
+---------------+           +---------------+           +---------------+
|  DocumentPage |           |   Elrond AI   |           |  Domain UI    |
| (GtkSource 5) |           | (Chat/Copilot)|           | (Bridges/Viz) |
+-------+-------+           +-------+-------+           +-------+-------+
        |                           |                           |
        v                           v                           v
+-----------------------------------------------------------------------+
|                       Core, Bridges & Services                        |
|  DocumentAdapter · AiBufferEditHelper · MallornManager · ChunkParser  |
|  HostBridge · EnvDiscovery · ExecutionRouter · ProvenanceAttestation  |
|  AiConfigManager · AiClient · CopilotAuthService · McpServer (D-Bus)  |
|  PersistentSessionManager · SandboxController · ExportService         |
|  QualDatabase · CyRestClient · Arekyer · Yavanna · Taniquetil         |
|  Elbereth · ZoteroService · HelpHubPanel                              |
+-----------------------------------------------------------------------+
```

* **Technical Wiki**: [Home](docs/wiki/Home.md) · [Arekyer Bridge](docs/wiki/Galaxy-to-Quarto-Bridge.md) · [Math &amp; Chem Studio](docs/wiki/Math-and-Chemical-Studio.md) · [Projects &amp; Sandboxing](docs/wiki/Projects-and-Sandboxing.md) · [Elrond AI Copilot](docs/wiki/Elrond-Local-AI-Copilot.md) · [Plugin Development](docs/wiki/Plugin-Development-Guide.md)
* **Specifications**: [ASD-STE100 Functional Description](docs/ASD_STE100_FUNCTIONAL_DESCRIPTION.md) · [Architecture](docs/ARCHITECTURE.md) · [Docking Architecture](docs/DOCKING_ARCHITECTURE.md) · [Changelog](CHANGELOG.md)

---

## Installation &amp; Deployment

### Universal Quick Install
```bash
curl -fsSL https://antux912012.github.io/imladris/install.sh | bash
```

### Flatpak / Flatpark (Strict In-Sandbox Toolchain)
Install from Flatpark:
```bash
flatpak remote-add --if-not-exists flatpark https://dl.flatpark.org/flatpark.flatpakrepo
flatpak install flatpark io.github.Antux912012.Imladris
flatpak run io.github.Antux912012.Imladris
```

Or install a local `.flatpak` bundle and optional toolchain extension:
```bash
flatpak install --user ./io.github.Antux912012.Imladris.flatpak
flatpak install io.github.Antux912012.Imladris.Toolchain.flatpak
```

> **In-Sandbox Toolchain Isolation (`v0.43.2+`)**: Flatpak builds enforce zero host toolchain access (`org.freedesktop.Flatpak` host-spawn is removed and host runtime fallback is disabled so the sandbox never accesses host R, Python, or Quarto binaries). Instead, `micromamba`, `uv`, `quarto`, and `pandoc` are provisioned inside the sandbox for creating isolated, multi-version R, Bioconductor, and Python environments. Imladris targets `org.gnome.Platform//51` (`--share=ipc`, `--socket=fallback-x11`, `--socket=wayland`, `--device=dri`, `--share=network`, `--filesystem=home`).

```bash
# Optional Flatpak linter verification:
flatpak run --filesystem=host --command=flatpak-builder-lint org.flatpak.Builder manifest io.github.Antux912012.Imladris.yml
flatpak run --filesystem=host --command=flatpak-builder-lint org.flatpak.Builder appstream data/io.github.Antux912012.Imladris.metainfo.xml
```

### Debian / Ubuntu (`.deb`)
Download `imladris_0.60.0_amd64.deb` and `SHA256SUMS.txt` from [GitHub Releases v0.60.0](https://github.com/Antux912012/imladris/releases/tag/v0.60.0), verify the checksum, and install (includes integrated toolchain dependencies):
```bash
sha256sum -c SHA256SUMS.txt --ignore-missing
sudo apt install ./imladris_0.60.0_amd64.deb
```

### Fedora / RHEL / openSUSE (`.rpm`)
```bash
# Fedora / RHEL / CentOS / AlmaLinux:
sudo dnf install ./imladris-0.60.0-1.fc45.x86_64.rpm

# openSUSE:
sudo zypper install ./imladris-0.60.0-1.fc45.x86_64.rpm
```

### Arch Linux (AUR / `PKGBUILD`)
```bash
# Using an AUR helper:
paru -S imladris

# Or build locally from packaging/PKGBUILD:
makepkg -si -p packaging/PKGBUILD
```

### NixOS (Flakes)
```bash
nix run github:Antux912012/imladris
```
*(Defined in [`flake.nix`](flake.nix).)*

### Solus (`ypkg`)
Build using [`packaging/package.yml`](packaging/package.yml).

### Build from Source (Meson &amp; Ninja)
Requires `valac >= 0.56`, `meson >= 0.60`, `ninja`, `gtk4 >= 4.18`, `libadwaita-1 >= 1.8`, `gtksourceview-5 >= 5.10`, `webkitgtk-6.0 >= 2.40`, `javascriptcoregtk-6.0`, `libsoup-3.0`, `json-glib-1.0`, `libsecret-1`, `sqlite3`, `libgee-0.8`, `zlib`, `cairo`, and `pangocairo`:

```bash
git clone https://github.com/Antux912012/imladris.git
cd imladris
meson setup build-release --buildtype=release
meson compile -C build-release
GSETTINGS_BACKEND=memory meson test -C build-release --print-errorlogs
./build-release/imladris
```

### Reproducible Container Builds (`podman` / `docker compose`)
```bash
# Podman (recommended on Fedora / rootless Linux):
podman build -t localhost/imladris-fedora-builder:latest -f Dockerfile .
podman run --rm --network=none --security-opt label=disable \
  -v "$PWD:/workspace:Z" -w /workspace localhost/imladris-fedora-builder:latest \
  bash -c "meson setup build-verify --buildtype=release && meson compile -C build-verify && meson test -C build-verify --print-errorlogs"

# Or Docker Compose:
docker compose run --rm imladris-build   # Compile and run all Meson test suites
docker compose run --rm imladris-rpm     # Build .rpm and .src.rpm packages
docker compose run --rm imladris-dev     # Interactive Fedora build shell
```

### Snap (Snapcraft / Snap Store, `strict` confinement on `core26`)
```bash
# Install locally built snap:
sudo snap install --dangerous imladris_*.snap

# Build reproducibly in an ubuntu:latest Podman container:
podman run --rm --network=host -v "$PWD:/workspace" -w /workspace \
  localhost/ubuntu-snap-builder:latest snapcraft pack --destructive-mode
```

> **Snapcraft & Snap Store Publishing Policy**:
> - **Confinement & Base**: Packaged on `core26` with `confinement: strict`, `grade: stable`, and `extensions: [gnome]` (no `classic` confinement), using `adopt-info: imladris` + AppStream `io.github.Antux912012.Imladris.metainfo.xml` for Snap Store metadata linter compliance.
> - **Minimal Interfaces (`plugs`)**: `home` & `removable-media` (project workspaces and datasets), `network` (optional opt-in AI providers, Shiny preview, and package installs; zero telemetry), and `password-manager-service` (`libsecret` credential storage). Wayland/X11, GPU acceleration, and desktop portals are handled by the `gnome` extension.

---

## CLI &amp; Keyboard Shortcuts

```bash
imladris --help              # Display CLI arguments
imladris --version           # Output installed version
imladris --mcp-server        # Run stdio Model Context Protocol (MCP) server (D-Bus bridge)
imladris --purge-user-data   # Purge local config, cache, and keyring entries (GDPR Art. 17)
imladris document.qmd        # Open document, notebook, .Rproj, or .mallorn archive
```

| Shortcut | Action |
| :--- | :--- |
| `Ctrl+N` / `Ctrl+O` / `Ctrl+S` | New Document/Project, Open, Save |
| `Ctrl+Shift+E` | Elrond Direct Editor Writing |
| `Ctrl+M` | Natural Math &amp; Chemical Reaction Studio |
| `Ctrl+Shift+D` | Visual Flow &amp; Mindmap Studio |
| `Ctrl+Alt+T` | Quick Table Picker Popover |
| `Ctrl+Space` | Contextual Polyglot IntelliSense |
| `Ctrl+Enter` / `Ctrl+Shift+Enter` | Execute Line/Selection or Active Chunk |
| `Ctrl+Shift+A` | Run / Stop Embedded R Shiny Application |
| `Ctrl+Alt+M` / `Ctrl+Shift+R` | Add Review Comment on Selection / Toggle Review Notes Sidebar |
| `Ctrl+Alt+3` / `Ctrl+Alt+6` | Switch to Coding View (VS Code / Zed) / 6-Quadrant Ultrawide |
| `Ctrl+Alt+H` | Open Remote-SSH &amp; HPC Slurm Cluster Manager |
| `Ctrl+F1` / `Ctrl+Comma` | Toggle Ribbon Toolbar / Preferences |

---

## Legal, Privacy, Security &amp; Compliance

Imladris is engineered as a **local-first, zero-telemetry** scientific workbench. All notebooks, datasets, local SQLite qualitative indices (`.imladris-qual.db`), and configuration files remain on your machine under standard XDG directories (`~/.config/imladris/`, `~/.cache/imladris/`, `~/.local/share/imladris/`). The application performs zero analytics, zero advertising SDK calls, zero external font CDN requests, and zero background network pings on startup or shutdown.

* **GDPR Art. 17 Erasure &amp; Open Portability**: Execute `imladris --purge-user-data` to deterministically delete all local configuration, caches, downloaded models, and keyring entries. User-authored files remain in open, human-readable formats (`.md`, `.qmd`, `.ipynb`, `.cx2`, `.sqlite`, and `.tar.zst`/`.zip` `.mallorn` bundles).
* **Governance &amp; Air-Gapped Controls**: Supports Air-Gapped Mode, PHI/PII Data Lock, administrator policy enforcement via `/etc/imladris/policy.json`, and strictly opt-in cloud AI integrations (API keys stored with `0600` POSIX permissions; GitHub Copilot OAuth tokens stored via `libsecret` with `0600` fallback; free-tier quota failover gated by explicit `free_api_consent_accepted`).
* **Hardened Execution Defaults**: Flatpak sandboxing (`org.gnome.Platform`), explicit `GLib.SubprocessLauncher` argument vectors without shell interpolation, SHA-256 verification and Zip-Slip path-traversal rejection for `.mallorn` and `.implugin` archives, hardened WebKitGTK/LaTeX rendering defaults, and MCP server guardrails (`execute_code` and `.tex` compilation disabled by default unless `IMLADRIS_MCP_ALLOW_EXEC=1` is set, with `IMLADRIS_MCP_WORKSPACE` boundary checks, `IMLADRIS_MCP_READONLY=1`, and `IMLADRIS_MCP_AUDIT=1` support).

### Licensing Boundary (`NOTICE`)

* **Imladris Core Desktop Studio**: 100% open-source under the **Apache License, Version 2.0 (`Apache-2.0`)**, with explicit patent protection ([`LICENSE`](LICENSE), [`NOTICE`](NOTICE)).
* **Third-Party Extensions &amp; MCP Integrations**: Out-of-process MCP servers (`McpServer`) and third-party `.implugin` (`JSC.Context`) extensions may use any license chosen by their respective authors.
* **Commercial Enterprise Packs**: Optional enterprise capabilities (SSO, centralized GxP audit/policy management, and proprietary LIMS/ELN connectors) are licensed separately.
* **Standalone Components**:
  * **Papirus Symbolic Icons** (`data/icons/papirus/`): Copyright Papirus Development Team, licensed under `GPL-3.0-or-later`, installed as standalone icon-theme data files (`datadir/imladris/icons/papirus/`, not compiled into the binary GResource).
  * **AI Provider Brand Icons** (`data/icons/ai-providers/`): Visual identification marks only; property of their respective trademark owners.
  *(Note: the previously bundled MIT-licensed Sulimo C/Vulkan engine was removed in `v0.60.0` in favor of lightweight BYO OpenAI-compatible APIs, local inference server detection, and CLI harness auto-detection.)*

### Legal &amp; Governance Register

| Document | Scope &amp; Purpose |
| :--- | :--- |
| [`LICENSE`](LICENSE) &amp; [`NOTICE`](NOTICE) | `Apache-2.0` core license, Open-Core boundary, and Papirus `GPL-3.0-or-later` attribution |
| [`PRIVACY.md`](PRIVACY.md) &amp; [`docs/legal/PRIVACY_POLICY.md`](docs/legal/PRIVACY_POLICY.md) | Zero-telemetry architecture, GDPR Art. 13/17 compliance, UK GDPR/CCPA disclosures, and local vs. opt-in cloud AI data flows |
| [`docs/legal/TERMS_AND_CONDITIONS.md`](docs/legal/TERMS_AND_CONDITIONS.md) | Core `Apache-2.0` terms, UK CRA 2015 statutory carve-outs, DMA portability alignment, and commercial add-on terms |
| [`docs/legal/COOKIE_AND_STORAGE_POLICY.md`](docs/legal/COOKIE_AND_STORAGE_POLICY.md) | ePrivacy / UK PECR inventory confirming zero HTTP cookies, XDG/SQLite local storage, and exported Reveal.js CDN disclosure |
| [`docs/legal/RIGHT_OF_WITHDRAWAL.md`](docs/legal/RIGHT_OF_WITHDRAWAL.md) | EU Directive 2011/83/EU &amp; UK CCR 2013 14-day withdrawal notice, digital content exception, and Model Withdrawal Form |
| [`docs/legal/ACCESSIBILITY_STATEMENT.md`](docs/legal/ACCESSIBILITY_STATEMENT.md) | European Accessibility Act (EAA) &amp; WCAG 2.1 AA conformance (contrast ratios, keyboard navigation, and focus indicators) |
| [`docs/legal/LICENSES_AND_DPA_REGISTER.md`](docs/legal/LICENSES_AND_DPA_REGISTER.md) | SPDX inventory of system/Flatpak dependencies, bundled assets, and Data Processing Agreement (DPA) register for optional cloud endpoints |
| [`docs/legal/DATA_MAP_AND_COMPLIANCE_AUDIT.md`](docs/legal/DATA_MAP_AND_COMPLIANCE_AUDIT.md) | Codebase-verified data map and 20-point EU, UK, and US regulatory compliance audit |
| [`SECURITY.md`](SECURITY.md) | EU Cyber Resilience Act (Regulation (EU) 2024/2847) vulnerability disclosure policy, response SLAs, and sandbox architecture |
| [`docs/FLATHUB_AI_DISCLOSURE_AND_SUBMISSION.md`](docs/FLATHUB_AI_DISCLOSURE_AND_SUBMISSION.md) | Flathub Generative AI transparency disclosure and Flatpak submission verification |

> **Legal Counsel Notice:** The policy templates under [`docs/legal/`](docs/legal/) are drafts prepared for review and completion (including entity and jurisdiction placeholders) by qualified legal counsel prior to commercial distribution or public reliance.

---

## Companion Ecosystem

Imladris is part of a unified open-source scientific &amp; GNU/Linux workstation suite:

| Project | Role | Stack &amp; Links |
| :--- | :--- | :--- |
| **[Imladris on Web](https://github.com/Antux912012/imladris-on-web)** (`v0.4.1`) | Self-hosted collaborative CRDT authoring and execution studio bringing Imladris notebooks and peer review to browser teams and regulated research labs. | `React 19`, `TypeScript`, `Fastify`, `Yjs`, `FastAPI` · [Repository](https://github.com/Antux912012/imladris-on-web) |
| **[SilMOriL](https://github.com/Antux912012/Pymol-gtk)** (`v1.0.0`) | Native GTK4/Libadwaita 3D molecular visualization workbench *based on PyMOL™ technology* (formerly PyMOL-GTK). Hardened EGL bridge, fractional DPI, AlphaFold pLDDT, Explore/Analyze/Expert modes &amp; Unix-socket MCP bridge. | `C++`, `Python 3.14`, `EGL`, `GTK4` · [Release v1.0.0](https://github.com/Antux912012/Pymol-gtk/releases/tag/v1.0.0) · [FlatPark](https://flatpark.org/apps/io.github.antux912012.PyMOLGTK/) |
| **[Belfalas](https://github.com/Antux912012/Belfalas)** (`v1.2.3`) | Native GTK4/Libadwaita/Vala presentation studio supporting Visual Canvas, Markdown/CSS (Reveal.js), and LaTeX Beamer slide decks for scientific talks. | `Vala`, `GTK4`, `Libadwaita`, `Poppler` · [Repository](https://github.com/Antux912012/Belfalas) |

---

## Acknowledgements ("Made Possible By")

Imladris builds on the work of the open-source maintainers, scientific toolmakers, and public research infrastructures whose software and open data standards make reproducible, local-first science possible:

* **Desktop &amp; Systems Stack**: The GNOME Project (**GTK4**, **Libadwaita**, **GtkSourceView 5**, **GLib/GIO**, **libsoup 3**, **json-glib**, **libsecret**), **WebKitGTK 6.0** &amp; **JavaScriptCoreGTK**, the **Vala** compiler team, **Meson** &amp; **Ninja**, **Cairo** &amp; **Pango**, **SQLite 3**, **libgee**, and the **Papirus Development Team** (Papirus Symbolic Icons, `GPL-3.0-or-later`).
* **Scientific Runtimes &amp; Publishing**: The **R Project**, **CRAN** &amp; **Bioconductor**, **Python** &amp; **PyPI** (including **Polars**, **pandas**, and **AnnData**), **Julia**, **Quarto**, **Pandoc**, **Typst**, **TeX Live** / **Tectonic**, **micromamba**, and **uv**.
* **Local AI, Visualization &amp; Bioinformatics Infrastructure**: **llama.cpp**, **Ollama**, **Cytoscape** &amp; **CX2/CyREST**, **KaTeX**, **Mermaid**, **Reveal.js**, **Zotero**, **CrossRef**, **UniProtKB**, **Ensembl**, **AlphaFold DB** (EMBL-EBI / DeepMind), and the **Galaxy Project**.

> **Trademark &amp; Affiliation Notice:** Imladris is an independent open-source software project. It is not affiliated with, sponsored by, or endorsed by Posit PBC, RStudio, Project Jupyter, or the Galaxy Project.

---

<p align="center">
  <a href="https://lounge.ai/@antux912012"><img src="https://lounge.ai/api/badge/antux912012" alt="Antonio De Gaetano on AI Lounge" height="28"></a>
</p>
