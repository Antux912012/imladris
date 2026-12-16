# Third-Party Licenses, Assets & DPA Register

> **DRAFT FOR LEGAL COUNSEL REVIEW:** Inventory of verified software dependencies, bundled assets, and external service Data Processing Agreement (DPA) requirements for Imladris (`v0.49.0`).

---

## 1. Core Software & Bundled Assets

| Component / Asset | Location | Licence (SPDX) | Commercial Use Permitted? | Notes |
| :--- | :--- | :--- | :--- | :--- |
| **Imladris Core Desktop Studio** | `src/`, `LICENSE`, `NOTICE`, `meson.build` | `Apache-2.0` | Yes | Aligned across `LICENSE`, `NOTICE`, `PRIVACY.md`, `meson.build`, and packaging manifests |
| **GTK4, Libadwaita, GtkSourceView 5, GLib, Libsoup 3, Json-GLib, Libgee, Libsecret** | System / Flatpak runtime (`org.gnome.Platform`) | `LGPL-2.1-or-later` / `LGPL-2.0-or-later` | Yes | Dynamically linked |
| **WebKitGTK 6.0 / JavaScriptCoreGTK 6.0** | System / Flatpak runtime | `LGPL-2.1-or-later` / `BSD-2-Clause` | Yes | Dynamically linked |
| **SQLite 3** | System / Flatpak runtime (`sqlite3`) | `blessing` (Public Domain) | Yes | Dynamically linked |
| **Cairo & PangoCairo** | System / Flatpak runtime | `LGPL-2.1-or-later` / `MPL-1.1` | Yes | Dynamically linked |
| **Sulimo Inference Engine** | `subprojects/sulimo/` | `MIT` | Yes | Statically linked C/Vala engine; attributed in `NOTICE` |
| **Papirus Symbolic Icons** | `data/icons/papirus/` | `GPL-3.0-or-later` | Yes | Installed as standalone icon-theme data files (`datadir/imladris/icons/papirus/`); full license in `data/icons/papirus/LICENSE`; attributed in `NOTICE` |
| **AI Provider Brand Icons** | `data/icons/ai-providers/` | Proprietary (Trademark Owners) | Visual ID Only | Separate data files for provider identification; no affiliation/endorsement |
| **UI & Manual Typography** | `HelpHubPanel.vala`, `data/style.css` | System fonts (`Inter`, `Cantarell`, `JetBrains Mono`, `system-ui`, `monospace`) | Yes | **Zero external Google Fonts CDN calls**; local system fonts only |

---

## 2. External Service DPA Register (For Organizational / Enterprise Deployments)

If an organization or clinical study team enables optional cloud integrations inside Imladris, the **deploying organization (Controller)** should verify DPAs with:

1. **Cloud AI Providers** (OpenAI, Anthropic, Google Cloud/Gemini, Groq, Cerebras, OpenRouter, GitHub Copilot) — **DPA Required** before submitting any identifiable human-subject or clinical trial text.
2. **Galaxy Servers** (`usegalaxy.eu` / `usegalaxy.org` / custom institutional Galaxy) — **DPA Required** if uploading non-anonymized clinical/omics datasets.
3. **Zotero / WebSync** — **DPA / Institutional Agreement** if syncing non-public research libraries.
4. **Local-Only Mode (Default):** When using local `llama-server`, local `.imladris-qual.db`, and local Cytoscape (`localhost:1234`), **zero external DPAs are required**.
