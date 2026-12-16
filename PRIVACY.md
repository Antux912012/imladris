<!--
SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
SPDX-License-Identifier: Apache-2.0
-->

# Privacy Policy & GDPR Compliance

Imladris is designed from first principles as a **local-first, private scientific computing studio and Markdown editor**. We believe your research, statistical models, datasets, and intellectual property belong entirely to you.

---

## 1. Zero Telemetry & No Remote Tracking
* **No Telemetry**: Imladris collects **zero** analytics, telemetry, diagnostics, or tracking data.
* **No "Phone Home" Calls**: The application does not contact remote servers on startup, during editing, or on application shutdown. Help Hub manual updates and package index refreshes occur strictly on explicit user action.
* **Status Bar Telemetry**: The telemetry displayed in the bottom status bar (`Elrond running on <model> - <RAM/VRAM> used`) is **strictly local hardware telemetry** gathered by polling the local process table (`/proc/<pid>/status` and sysfs) for the local `llama-server` process. It is never transmitted over any network interface.

---

## 2. Local-First Data Storage & User Ownership
* All notebooks, Quarto/RMarkdown files, `.mallorn` bundles, and sandboxed project environments are stored directly on your local file system.
* Configuration and index cache files are stored strictly within standard XDG user directories:
  * Configuration: `~/.config/imladris/`
  * Cache & Indices: `~/.cache/imladris/`
  * Downloaded Local Models: `~/.local/share/imladris/models/`
* **Package Index Caching**: Built-in default CRAN and PyPI package lists are bundled locally for offline autocomplete. Remote index caches (`~/.cache/imladris/indices/`) are refreshed from CRAN (`PACKAGES`) and PyPI (PEP 691 JSON) strictly on demand when explicitly requested by the user in the Packages Ribbon Manager. No network checks or updates are run during application startup.
* You retain complete ownership and control over all files created or cached by the application.

---

## 3. Artificial Intelligence: Local vs. Cloud Providers

### A. Elrond Assistance (Local AI Copilot)
* **100% Local Inference & No Cloud Fallback**: When using Elrond Assistance, inference runs on your machine via the in-process **Sulimo** engine (`in-process://sulimo`), a local `llama-server` subprocess (`127.0.0.1:8081`), or local servers (LM Studio `1234`, Colibrì `11435`, AirLLM `11436`, Unsloth `11437`, HuggingFace `11438`) over loopback (`localhost` / `127.0.0.1`). There is no silent fallback to cloud AI providers. If local inference is unavailable or fails, requests are never routed externally without explicit configuration.
* **Air-Gapped & Offline**: No document context, dataframes, prompts, or generated code are sent over the Internet. The model runs fully offline.

### B. Frontier Cloud AI & Free-Tier Providers
* **Strictly Opt-In**: Cloud AI features are disabled by default and require you to explicitly configure a provider or enter an API key.
* **Direct Encrypted Connections**: Requests are transmitted directly from your client to the provider’s official API endpoint over encrypted TLS (HTTPS). There are no intermediary proxy servers operated by Imladris.
* **Local Credential Storage**: API keys are stored only in your local configuration directory (`~/.config/imladris/ai_config.json`) with file access restricted to your local Linux user account (POSIX permissions `0600`).
* **Free-Tier Cloud AI APIs & Automatic Quota Failover**:
  When cloud providers return HTTP 429 (quota exhaustion or rate limiting), automatic failover across free-tier candidates (`NVIDIA NIM`, `GitHub Models`) is strictly guarded. It requires explicit user privacy opt-in via `free_api_consent_accepted` (in `ai_config.json` or Preferences) before any prompt is transmitted to an alternate free cloud endpoint.
* **GitHub Copilot OAuth Device Flow**:
  When authenticating with GitHub Copilot via OAuth Device Code Flow (`https://github.com/login/device`), the resulting token is stored in the Linux OS keyring (`org.freedesktop.Secret.Service` via `libsecret`) under the schema `io.github.Antux912012.Imladris.Copilot`. If Secret Service is unavailable, the token is written to `~/.config/imladris/.copilot_token` with POSIX permissions `0600`.

---

## 4. GDPR & Data Protection Compliance

Under the European Union General Data Protection Regulation (GDPR) and equivalent privacy regulations:

* **Data Minimization (Art. 5(1)(c))**: The application does not collect, retain, or process personal data on external servers.
* **Integrity and Confidentiality (Art. 5(1)(f))**: All data is managed locally under user permissions; external API requests use TLS encryption.
* **Right of Access & Data Portability (Art. 15 & 20)**: All your files and project bundles are stored in open, human-readable formats (standard Markdown, YAML frontmatter, JSON, and standard `.tar.zst` or `.zip` for `.mallorn` archives).
* **Right to Erasure ("Right to be Forgotten", Art. 17)**: You can permanently erase all application data, caches, and state at any time by executing the deterministic command `imladris --purge-user-data` or by deleting the `~/.config/imladris`, `~/.cache/imladris`, and `~/.local/share/imladris` directories.

---

## 5. Open Source Licensing & Code Provenance
* **Core License**: Imladris is released under the **Apache License, Version 2.0 (`Apache-2.0`)**, as specified in `LICENSE`, `NOTICE`, and `meson.build`.
* **Standalone & Linked Assets**: Standalone Papirus symbolic icons (`data/icons/papirus/`) are distributed under `GPL-3.0-or-later` by the Papirus Development Team (installed separately under `datadir/imladris/icons/`, not compiled into the binary). The statically linked `Sulimo` engine (`subprojects/sulimo/`) is licensed under `MIT`.
* **Flathub AI Disclosure**: In compliance with Flathub Generative AI policies, development transparency and code provenance details are explicitly documented in the project repository and release documentation.

---

## 6. Third-Party Trademark & Non-Affiliation Notice
Imladris is an independent open-source project and is not affiliated with, sponsored by, or endorsed by Posit PBC (RStudio, Quarto), Project Jupyter, Bioconductor, the Galaxy Project, Cytoscape, GitHub/Microsoft (GitHub Copilot, VS Code), Google DeepMind / EMBL-EBI (AlphaFold), Ollama, LM Studio, or Zotero. All product names, logos, and brands are property of their respective owners.
