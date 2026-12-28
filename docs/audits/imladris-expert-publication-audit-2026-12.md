# Imladris v0.50.0 — Multi-Domain Expert & Article Publication Audit Report

**Date:** 2026-12-28  
**Target Codebase:** `/run/media/antonio/DevDisk/Projects/imladris` (v0.50.0 + uncommitted warning fixes & Lean 4 / 2D–3D Geometry Studio)  
**Prepared For:** EGM Development Team (Implementation & Integration Handoff)  
**Panels:**
1. **Informatics & Mathematics** (CS, Software Eng, Lean 4, Geometry 2D/3D, LSP, Git, Reproducibility)
2. **Natural Sciences & Physics** (Computational Physics, Numerical Analysis, Simulation, Plotting, Units, LaTeX)
3. **Bioinformatics, Biology & Chemistry** (Genomics, AlphaFold/3D, Galaxy, Cheminformatics, Databases, Environments)
4. **CRA & Clinical Biostatistics / Regulatory Compliance** (GCP, 21 CFR Part 11, ALCOA+, CDISC, CONSORT/STROBE/PRISMA)
5. **Academic Researchers & PhD Students** (End-to-End Article, Thesis & Manuscript Publication Pipeline)

> [!IMPORTANT]
> Every defect listed below is grounded in direct inspection of source lines in `/run/media/antonio/DevDisk/Projects/imladris`. Cross-panel duplicate findings (such as `LeanGeometryEngine` singularities, `MathChemEngine` escaping/environments, `ChunkParser` Quarto options, and `LatexTemplates` inconsistencies) have been deduplicated and consolidated into unified EGM work items.

---

## Executive Summary

| Severity | Count (Deduplicated) | Summary Focus |
|---|---|---|
| **P0 — Critical** | **7** | Data corruption on `.ipynb` round-trip, silent `.rtf → .docx` formatting loss, broken native PDF bibliography lookup, silent WebSync offline commit wipe, crashing R Bayesian triangulation template, unchecked PHI/PII egress to AI endpoints |
| **P1 — High** | **31** | Air-Gapped / PHI lock bypass across scientific bridges, DuckDB read-only bypass, non-atomic AI adjudication race, missing 21 CFR Part 11 hash chain & e-signatures, Lean/TypeScript subprocess & timeout gaps, numerical constants/division guards breaking physics scales, PDB/mmCIF multi-chain bugs, bibliography/Zotero/RTF fidelity defects |
| **P2 — Medium** | **34** | Missing Quarto publication chunk options, UTF-8 truncation in `LeanRunner`, preview debouncing, provenance lockfile gaps, `.Rhistory` PHI leak, silent `catch {}` blocks, unformatted ticks/readouts, Conda space-path bugs, LaTeX build runner parity |
| **P3 — Low** | **14** | Dead variables, minor syntax/naming typos, template option polish, minor regex alignment |

**Key Architectural Strengths Verified Across Panels:**
- Strong core foundations: SQLite WAL + `BEFORE UPDATE/DELETE` triggers on `audit_log`, parameterized SQL, CSV formula-injection mitigation, Pandoc `{.qual}` lossless span parsing, blinded dual-coding masking, offline WebKit preview sandboxing, `-no-shell-escape` on LaTeX builds, zero-dependency PKZIP/zlib ODT/ODP/PPTX & OLE2 PPT writers, 10 scientific publisher LaTeX templates, 3-tier Zotero/DOI/PubMed/arXiv citation resolution, and Lean 4 + safe recursive-descent 2D/3D Geometry Studio.
- Consistent pattern of async GTK4/Libadwaita UI with `use_markup = false` safety on diagnostics and graceful `SIGTERM` → `SIGKILL` escalation in `ExecutionEngine`.

---

## 1. Consolidated P0 — Critical Defects (Fix First)

| ID | Domain(s) | File:Line | Root Cause | Concrete Fix Spec for EGM |
|---|---|---|---|---|
| **P0-1** | Publication / Informatics | `src/core/notebook_serializer.vala:377, 422` | `markdown_to_ipynb` treats *any* ```` ``` ```` line outside a code chunk as the start of a new **code cell**, splitting Markdown cells with fenced code examples into executable code cells (data corruption on `.ipynb` round-trip). | Honor `<!-- imladris:cell type=... id=... -->` boundary markers and track fence depth inside Markdown cells before splitting. |
| **P0-2** | Publication / Informatics | `src/core/notebook_serializer.vala:236-246, 331-342, 673-674` | Missing `get_null_member()` and `get_node_type()` guards on `cell.metadata`, `tags`, `language`, `id`, and `kernelspec.language`; valid `.ipynb` files with `null` metadata crash or emit GLib criticals. | Guard every `Json.Object`/`Json.Array`/`string` read with `!obj.get_null_member(k)` and node-type checks (matching `line 104`). |
| **P0-3** | Publication | `src/services/ExportService.vala:273, 284` | `export_to_docx` skips Pandoc for `.rtf` input and falls back to `RtfCodec.rtf_to_plain_text()`, silently **stripping all bold, italic, font, color, and alignment formatting**. | For `DocumentFormat.RTF`, route directly to `convert_with_libreoffice(soffice_bin, actual_input, "docx", out_dir, output_path)` (matching `export_to_pdf` at line 798). |
| **P0-4** | Publication / All | `src/core/export_native.c:1152-1182` | Native PDF fallback resolves `bibliography:` relative to `output_path`'s directory instead of the source document directory, and does not strip quotes from `bibliography: "refs.bib"`. Exporting across directories silently omits all citations & References. | Pass `source_dir` into `imladris_export_render_pdf()` (or resolve `bib_path` in Vala) and strip matching quotes from `bib_rel`. |
| **P0-5** | Publication / Informatics | `src/services/WebSyncService.vala:473` | `pull_remote_document_async` unconditionally executes `link.pending_commits.clear()`, permanently destroying queued offline local commits without confirmation or backup. | Refuse pull (or prompt/branch) when `link.pending_commits.size > 0`, or stash pending commits under a recovery key before clearing. |
| **P0-6** | CRA / Clinical | `src/bridges/elbereth/ClinicalBiostatsPopover.vala:789-805` | Generated R Bayesian triangulation chunk connects to `~/.imladris-qual.db` (wrong path), queries non-existent table `"codings"` (actual: `spans`), and groups by non-existent column `document_id` (actual: `file_path`). Crashes at runtime. | Update R template to `file.path(getwd(), ".imladris-qual.db")`, `dbReadTable(qual_con, "spans")`, and `group_by(file_path)` (matching Python template at lines 923-938). |
| **P0-7** | CRA / Privacy | `src/ui/qual/QualWorkbenchPanel.vala:387-402` | `run_elrond_coding_async()` transmits raw manuscript text (`doc_page.get_clean_source_text()`) to AI endpoints without checking `phi_data_lock`, `is_airgapped()`, or running any de-identification scan. | Block remote AI calls when `phi_data_lock` or `is_airgapped()` is enabled; add a pre-flight HIPAA Safe Harbor regex scanner + explicit confirmation dialog. |

---

## 2. Consolidated P1 — High Severity Defects

### A. Security, Privacy & Egress Guard (Cross-Cutting)
| ID | File:Line | Issue | Fix Spec |
|---|---|---|---|
| **P1-1** | `galaxy_client.vala`, `BioEntityPopover.vala`, `AlphaFoldBridgePopover.vala`, `Structure3DWindow.vala`, `CyRestClient.vala` | **Air-Gapped Mode & PHI Data Lock bypass:** None of these bridges check `SettingsManager.is_airgapped()` or `phi_data_lock` before outbound HTTP requests (`CyRestClient` also allows arbitrary non-local plain `http://` hosts). | Create centralized `src/core/EgressGuard.vala` checking `is_airgapped()`, `phi_data_lock`, and loopback/HTTPS policy; wire into all network bridges. |
| **P1-2** | `src/bridges/galaxy_client.vala:289-297` | **API-key exfiltration / cleartext HTTP:** `endpoint.has_prefix("http")` overrides `_server_url` and still attaches `x-api-key`. | Attach `x-api-key` only when origin matches `_server_url` and scheme is `https://` (or loopback `localhost`/`127.0.0.1`/`::1`). |
| **P1-3** | `src/bridges/taniquetil/Structure3DWindow.vala:130` | **Unrestricted HTTPS fetch:** `fetch_and_render` accepts any `https://` URL without host allowlisting. | Allowlist structural hosts (`alphafold.ebi.ac.uk`, `files.rcsb.org`, `www.ebi.ac.uk`, `models.rcsb.org`) or prompt for confirmation. |
| **P1-4** | `src/services/DatabaseService.vala:183, 194-202, 369, 609` | **DuckDB read-only & air-gapped bypass:** `validate_egress` skips `DUCKDB` (which can execute `read_parquet('https://...')`, `INSTALL`, `LOAD`, `COPY`, `PRAGMA`, `VACUUM`, `CALL`, `EXEC`). `is_write_statement` misses those and false-positives on `'DROP'` literals. Generated Python DuckDB chunk omits `read_only=True`. | Block side-effect keywords when `read_only`, disable DuckDB `enable_external_access` when air-gapped/PHI-locked, strip SQL comments/literals properly, and emit `read_only=True` in Python chunks. |
| **P1-5** | `src/services/DatabaseService.vala:97, 405-442` | **Unused Keyring creds & MariaDB SSL flag crash:** `password_secret_key` is never loaded from `libsecret`; MySQL `--ssl-mode=REQUIRED` crashes MariaDB CLI. | Wire `libsecret` into `SubprocessLauncher.setenv` (`PGPASSWORD`/`MYSQL_PWD`, never argv) and detect MySQL vs. MariaDB SSL flags. |
| **P1-6** | `src/ui/DatabaseManagerWindow.vala:422-425, 451-489` | Remote DB dialog lacks Port, SSL toggle, and Password fields; `on_open_file_clicked` assumes index `0` is always DuckDB. | Add Port/SSL/Password inputs with validation; look up `"duckdb-workspace"` profile by ID. |

### B. Clinical Compliance, ALCOA+ & Biostatistics
| ID | File:Line | Issue | Fix Spec |
|---|---|---|---|
| **P1-7** | `src/qual/QualDatabase.vala:37-47, 185-206`; `src/ui/qual/CodebookSidebar.vala:115-134` | **21 CFR Part 11 / ALCOA+ gaps:** No cryptographic hash chain on `audit_log`, no electronic signature workflow (re-auth + meaning + digest), arbitrary unauthenticated `coder_entry` identity switching, and empty `user_id` silently defaults to `"system"`. | Schema v3: add `prev_hash`/`entry_hash` + integrity verifier; reject empty `user_id`; add `ElectronicSignature` table & re-auth dialog; audit coder identity switches. |
| **P1-8** | `src/qual/QualDatabase.vala:933-1017` | **Non-atomic AI adjudication race:** Reads `Pending Review` outside transaction and updates without `AND status = 'Pending Review'` or `db.changes() == 1`. | Move read inside `BEGIN IMMEDIATE`, add status guard to `UPDATE`, abort if `changes() != 1`. |
| **P1-9** | `src/qual/QualDatabase.vala:301-318, 592-598, 690-696, 818-824` | **TOCTOU race on `previous_json`:** `get_*()` reads happen before `BEGIN IMMEDIATE`, risking stale audit snapshots under concurrent WAL writes. | Move `get_*()` calls inside `BEGIN IMMEDIATE`. |
| **P1-10** | `src/qual/QualSpanParser.vala:32-38` | **SDV hash false mismatches:** Hashes entire line slice, so editing an unrelated word or adding a second coder tag in a single-line paragraph breaks SDV verification. | Store/verify `excerpt_sha256` separately from `.qual`-stripped line context hash. |
| **P1-11** | `src/qual/QualStatsEngine.vala:662-674, 725-738`; `scripts/qual_stats.R:21-35` | **IRR pairing by `line_start#occ`:** Falsely pairs unrelated excerpts in the same paragraph and drops incomplete units in Fleiss' $\kappa$. | Align spans by unwrapped character-offset overlap (IoU $\ge 0.5$) or explicit `unit_id`. |
| **P1-12** | `src/qual/QualStatsEngine.vala:161-201` | **Weighted Cohen's $\kappa$ returns `p_value = 1.0` & zero CI.** | Implement Fleiss–Cohen–Everitt asymptotic SE/CI/z/p (or return `NaN` until implemented). |
| **P1-13** | `src/qual/QualStatsEngine.vala:138-155` | **Cohen's $\kappa$ prevalence paradox & degenerate `[1, 1]` CI:** Returns `kappa = 1.0` when `1 - pe < 1e-15`. | Return `NaN` with prevalence-paradox flag; add Gwet's AC1 / PABAK and exact/bootstrap CIs. |
| **P1-14** | `src/qual/QualStatsEngine.vala:413, 490-499`; `scripts/qual_stats.R:49-53` | **OR estimator mismatch (Vala vs. R):** Vala reports unconditional sample OR + Haldane–Anscombe CI; R `fisher.test()` reports conditional MLE OR. `qual_stats.R` silently skips IRR if `irr` is missing. | Label OR estimator clearly in UI/exports, warn if `irr` package is missing, and filter complete cases for `kappam.fleiss`. |

### C. Informatics, Lean 4, Math & Physics Correctness
| ID | File:Line | Issue | Fix Spec |
|---|---|---|---|
| **P1-15** | `src/runners/TypeScriptRunner.vala:113-140, 198-221` | **No timeout & no output cap:** Infinite loops or runaway logs hang/OOM the workbench. | Reuse `ExecutionEngine`-style timeout (`SIGTERM`→`SIGKILL`) and UTF-8-safe output cap. |
| **P1-16** | `src/lsp/LspClient.vala:130-156` | **LSP lacks Lean 4 / TS / LaTeX / Julia & ignores `HostBridge`:** Only detects `python` and `r` via bare `find_program_in_path`. | Route through `PlatformUtils`/`HostBridge`; add `lake serve`/`lean --server`, `texlab`, `typescript-language-server`, `LanguageServer.jl`. |
| **P1-17** | `src/runners/LeanRunner.vala:86, 154-176` | **Predictable temp filename & cancel leak:** `snippet_$(real_time).lean` can collide; `external_cancellable` doesn't terminate `proc`; timeout calls immediate `force_exit()`. | Use `GLib.Uuid.string_random()`; send `SIGTERM` then delayed `force_exit()` for both timeout and external cancel. |
| **P1-18** | `src/core/LeanGeometryEngine.vala:153, 363-376`; `src/ui/LeanGeometryDialog.vala:532, 704` | **Hardcoded `1e-12` div guard, `1e6` clamp & silent singularity drop:** Turns physical constants (`h`, `ħ`, `m_e`, `k_B`, `c`, `N_A`) into `NaN`; Simpson's rule skips non-finite points while keeping full `h/3` weight. | Use `right == 0.0`, remove `1e6` cutoff, replace/guard Simpson's rule with adaptive Gauss–Kronrod or return `NaN` + discontinuity warning. |
| **P1-19** | `src/ui/LeanGeometryDialog.vala:442-456, 491-506, 547, 663-686` | **Directive/preset desync, `ymin=0` clamping & fill-across-asymptotes:** `@geom` directives don't clear `active_preset` or sync 2D/3D toggle buttons/shade/tangent; `ymin = 0.0` flattens positive-baseline waves; `fill_band` fills across `NaN` gaps. | Store active shade/tangent state directly on dialog, sync toggle buttons, anchor `ymin=0` only for integral/PDF shading, and break/close subpaths on non-finite samples. |
| **P1-20** | `src/ui/LeanGeometryDialog.vala:53, 780-805` | **3D surface aliasing (`GRID_N = 28`) & painter's sort inversion.** | Make grid resolution configurable (`40×40` default, `64×64` high), add Lambertian normal shading + wireframe/contour toggle. |
| **P1-21** | `src/core/MathChemEngine.vala:262, 373-377, 964-1002, 1068-1075` | **`partial^2 / partial t^2` broken; `=` forces MATH mode for chemistry; `^{...}` ignored in MD chem; italicized `e^{-}`.** | Use proper regex for pure/mixed second partials; score chemical formulas above bare `=`; handle `^{...}` in `natural_chem_to_markdown`; emit `\mathrm{e}^{-}`. |
| **P1-22** | `src/ui/DataGridViewer.vala:121-124` | **European decimal comma corruption:** `.replace(",", "")` turns `"1,23"` into `123.0` on numeric sort. | Strip commas only when matching thousands grouping `^\d{1,3}(,\d{3})+(\.\d+)?$`; detect decimal commas separately. |
| **P1-23** | `src/services/GitService.vala:113` | No `HostBridge` routing for `git` in Flatpak. | Route via `PlatformUtils.resolve_runtime` / `HostBridge.wrap_command`. |

### D. Bioinformatics, Biology & Chemistry Fidelity
| ID | File:Line | Issue | Fix Spec |
|---|---|---|---|
| **P1-24** | `src/bridges/galaxy_chunk_generator.vala:169, 223` | **Broken Galaxy `dataset_collection` downloads:** Ignores `ds.download_url` computed by `GalaxyClient`. | Use sanitized `ds.download_url` and handle `/contents/dataset_collections/{id}/download` with safe archive extraction. |
| **P1-25** | `src/bridges/taniquetil/Structure3DWindow.vala:171-208` | **Invalid backbone across chains/models/altLocs:** Ignores chain ID, `MODEL`/`ENDMDL`, `altLoc`, insertion code, `HETATM`, and mmCIF. | Group CA atoms by `(model, chain)`, filter `altLoc`, break segments per chain, support `HETATM` and `.cif` parsing. |
| **P1-26** | `src/bridges/taniquetil/AlphaFoldBridgePopover.vala:381-403, 486, 510` | **Multi-fragment AFDB proteins truncated; empty `paeDocUrl` crash; ephemeral `tempfile()`.** | Add fragment selector dropdown; guard PAE download with `if af_pae_url:`; cache files in `./data/alphafold/` with atomic `.part` rename. |
| **P1-27** | `src/qual/NetworkSerializers.vala:287-360` | **Fragile hand-rolled GraphML XML parser** (breaks on namespaces, comments, CDATA, whitespace). | Replace with `libxml2` (`Xml.Parser`) or `GLib.MarkupParseContext`. |
| **P1-28** | `src/core/EnvDiscovery.vala:212-227` | **Conda discovery breaks on spaces & non-GNU `awk`**, misses standard `miniforge3`/`miniconda3`/`mambaforge`/`/opt/conda` paths. | Use `IFS= read -r`, POSIX `[[:space:]]`, and probe standard prefixes. |
| **P1-29** | `src/bridges/yavanna/BioEntityPopover.vala:773-783` | **Marmur-Doty `Tm` deviates 5–12 °C** from IDT/Primer3 SantaLucia 1998 NN; no `[Na+]`/`[Mg2+]`/`[primer]` or hairpin/dimer checks. | Implement SantaLucia 1998 NN `Tm` with Owczarzy Mg²⁺ correction + buffer controls + basic secondary-structure warnings. |

### E. Publication Pipeline, Citations, Templates & Review Comments
| ID | File:Line | Issue | Fix Spec |
|---|---|---|---|
| **P1-30** | `src/services/WebSyncService.vala:565-635` | `load_links_from_disk` reads JSON fields without null/type checks (crash risk). | Add typed JSON helpers (`get_str_or_empty`, `get_int_or_zero`, `get_bool_or_default`). |
| **P1-31** | `src/core/BelfalasExportBridge.vala:119, 136` | `SYMPOSIUM_POSTER` embeds raw YAML (double/corrupted frontmatter); `strip_yaml_frontmatter` misses CRLF/BOM. | Reuse `Core.FrontmatterParser.split_frontmatter()`. |
| **P1-32** | `src/services/ReviewCommentService.vala:179-185, 273-274`; `src/ui/ReviewCommentsPanel.vala:36-38, 292-302` | Orphan gutter icons on `delete_thread()`; moving cursor wipes in-progress reply text due to full `rebuild_threads_ui()`. | Key `gutter_marks` by `thread_id` (`HashMap`); toggle `"accent"` CSS class in-place instead of rebuilding widgets. |
| **P1-33** | `src/services/ExportService.vala:294-296, 732-737` | `export_to_docx` leaks `_files/` & LaTeX aux dirs; `export_to_pdf` silently falls back from LaTeX to Typst (dropping custom `.cls`/`.sty`/`.bst`). | Call shared temp cleanup helper; warn or require opt-in before switching PDF engine to Typst. |
| **P1-34** | `src/runners/LatexBuildRunner.vala:126-127, 159-160`; `src/core/QuartoExportEngine.vala:103-124` | `latexmk` misses LuaLaTeX & skips `biber`/`bibtex` on pass-1 warnings; TeX healer misses missing `.cls`/`.sty` (e.g. `revtex4-2.cls`, `siunitx.sty`, `mhchem.sty`, `physics.sty`). | Match `ExportService` LuaLaTeX detection; run `biber`/`bibtex` whenever `.bcf`/`.aux` exists; parse `! LaTeX Error: File '<name>' not found` for `tlmgr install`. |
| **P1-35** | `src/services/DoiBibService.vala:258, 443-444, 456, 468-475`; `src/services/ZoteroService.vala:217-225, 442, 472, 387` | PubMed single-brace titles lowercase acronyms (`CRISPR`/`DNA`); case-sensitive citekey check; non-normalized DOI dedup; missing `phdthesis`/`dataset`/`proceedings`; Better BibTeX `date-parts` type assumption; regex `.bib` truncation; custom `.bib` path ignored. | Double-brace PubMed titles; case-insensitive citekeys; normalize DOI prefix; unify `.bib` parsing with brace-depth matcher; check `get_value_type()` on `date-parts`. |
| **P1-36** | `src/core/RtfCodec.vala:160-170, 468-473, 663-668` | `\fonttbl` regex breaks on nested braces; reader misses UTF-16 surrogate pairs; main-thread char-by-char serialization. | Use brace-depth scan, recombine surrogate pairs, iterate via `forward_to_tag_toggle`. |
| **P1-37** | `src/core/export_native.c:830-852, 945, 1280, 1295` | Native PDF fallback drops images, numbered lists, footnotes, `@fig-`/`@tbl-`/`@eq-`, `~~~` fences, unclosed `$$`, and lacks UTF-8 validation in display math. | Add Cairo image embedding, numbered lists, `g_utf8_make_valid`, broader Unicode math map, case-insensitive References heading, and flush unclosed `math_buf`. |
| **P1-38** | `src/core/LatexTemplates.vala:102-280` | None of the 10 scientific publisher templates load `\usepackage{siunitx}` for SI units & uncertainties. | Add `\usepackage{siunitx}` (or template dialog toggle) across scientific templates. |

---

## 3. Consolidated P2 & P3 Highlights

### Selected High-Impact P2 Items (Full Details Preserved per Panel)
- **Lean & Execution:**
  - `LeanRunner.vala:235-238` — UTF-8-safe truncation backoff (copy loop from `ExecutionEngine.vala:125-128`).
  - `LeanRunner.vala:223, 278-329` — Blank string literals before counting `sorry`/`admit`; add optional `#print axioms` audit to detect `axiom`/`native_decide`/`unsafe`/`partial`.
  - `LeanRunner.vala:167` — Do not pass `cwd` as `env_prefix` to `PlatformUtils.configure_managed_env`.
  - `TypeScriptRunner.vala:150-153` — Write temp snippets to shared cache dir instead of `project_dir`.
  - `ExecutionEngine.vala:125-131, 159` — Add streaming stdout & configurable timeout for long numerical simulations.
  - `ChunkParser.vala:116-123, 166-182, 299-338` — Preserve Quarto options (`fig-width`, `fig-height`, `fig-dpi`, `fig-format`, `out-width`, `tbl-cap`, `cache`, `freeze`, `seed`, `layout-ncol`); don't strip `#|` inside `lean` chunks; add `tikz`/`graphviz`/`stan`/`octave`/`fortran`/`gnuplot`.
  - `ExecutionRouter.vala:10-14, 161-162` — Add Julia/Lean/LaTeX routing and Conda activation env vars for Quarto.
  - `LspClient.vala:420-467` — Reply to server-initiated JSON-RPC requests (`workspace/configuration`, `client/registerCapability`).
  - `GitService.vala:207-222, 315-333` — Dual staged+unstaged split for renames (`2 `) and cap `get_diff_async` at 2 MiB.
- **Geometry, Math & Data:**
  - `LeanGeometryEngine.vala:322-327, 353-359, 396-416` — Fix `chi2pdf(0, 2) = 0.5`; scale-aware derivative `h`; validate `@geom` domains and round-trip `a`/`b`/`c`/`shade_mode`.
  - `LeanGeometryDialog.vala:309-311, 475, 635, 647-657, 811-813` — Fix `scale_b` clamping `0.0 → 0.05`, replace fragile downcast with fields, format readouts (`%.4f`), add scientific/3D Z ticks.
  - `MathChemEngine.vala:442-450, 540-626, 678-747, 1423-1431` — Left-boundary check in `expand_matrices`; avoid converting `mg/mL` or dates to `\frac`; add `\hbar`, `\dagger`, `\oint`, `\dot`/`\ddot`, `\langle/\rangle`, `\bm`; fix `pmatrix` brackets & add `vmatrix`/`cases`.
  - `MathChemEditorDialog.vala:336-346, 530-539, 564-574` — 120–150 ms debounce on WebKit preview; handle `\label`/`align`/`\[...\]`; don't render Markdown formats as raw LaTeX.
  - `DataGridViewer.vala:233, 588, 595, 901-902` — Whitespace-delimited & `#`-comment lab `.dat`/`.txt` parsing; cross-page filtering; CSV/LaTeX export.
  - `InlineChunkOutputWidget.vala:74-86` — Pass `bool success` so failed chunks don't show `✔`; add plot zoom/save/gallery.
  - `MediaHelper.vala:63-67, 134` — SHA-256 deduplication instead of file-size only; emit `\begin{figure}...\includegraphics` for `.tex` files.
- **CRA, Provenance & Privacy:**
  - `ProvenanceAttestationService.vala:72-215` — Hash `.imladris-qual.db`, `scripts/qual_stats.R`, and workspace data files (`.csv`/`.tsv`/`.parquet`/`.rds`/`.xpt`).
  - `HistoryManager.vala:153-173` — Suppress `.Rhistory` disk writes when `phi_data_lock` / air-gapped is enabled.
  - `QualWorkbenchPanel.vala:309, 489` / `EvidenceMatrixView.vala:252` / `QualGraphView.vala:408` / `QualStatsEngine.vala:819` — Replace silent `catch {}` blocks with visible error toasts; add Audit Log pagination/search & truncation banner.
  - `ClinicalBiostatsPopover.vala:423-427, 525-564` — Align SAP Survival attrition wording and equal-allocation power chunk method.
  - `RecoveryService.vala:102-104, 176-185, 232-244` — Clean up stranded shadows when toggling `phi_data_lock`; guard JSON node types.
  - `QualDatabase.vala:85-106` — Optional SQLCipher encryption at rest for `.imladris-qual.db`.
- **Bio/Chem & Publication:**
  - `CyRestClient.vala:291-338, 449-491` & `NetworkBuilder.vala:230-339` — Add light/print-journal `Imladris-Publication` theme preset (instead of hardcoded `#2E3440`), Markdown escaping, and PDF/EPS/300–600 DPI PNG export.
  - `MallornManager.vala:138-190, 368-373, 461` — Add Bioconductor repo option, large-data ignore/SHA-256 manifest mode, configurable `.zip` limits, and error toast on sandbox init failure.
  - `frontmatter_parser.vala:104-156` — Upgrade flat parser to structured YAML subset preserving multi-line abstracts, nested `format:`/`author:`/`orcid:`/`csl:`/`keywords:`/`crossref:`.
  - `CitationCompletionProvider.vala:73-75, 193, 284` — Email guard across triggers, active `.bib` resolution, and `(path, mtime)` cache.
  - `DatabaseService.vala:235, 314-317, 572, 586` & `DatabaseManagerWindow.vala:395-402, 437-449` — Paginated table listing for UCSC `hg38`, `Json.Builder` audit log, sortable/exportable query grid, workspace-relative qual DB attach.
  - `ReviewCommentsPanel.vala:347` & `GitHubPublishDialog.vala:142` — Pass manuscript filename to rebuttal export; strip all extensions (`.Rmd`/`.tex`/`.ipynb`/`.rtf`).

### Key P3 Polish Items
- `ExportService.vala:195`: remove dead `cli_attempted`.
- `LeanGeometryEngine.vala:113, 206-214, 339-340`: simplify `validate()`, reject incomplete sci-notation (`1.5e`), document `bivnorm` `ρ` clamping.
- `lean.lang:50-58`: multiline strings + modern Lean 4 tactics (`simp_all`, `gcongr`, `tauto`, `ring_nf`, `norm_cast`, `push_cast`, `linear_combination`, `exact?`, `apply?`).
- `LatexTemplates.vala:129, 185, 200, 345-350, 451-455`: add `[version=4]` to `mhchem` in `nature`, drop redundant `acmart` packages, align `science` & `aps`+`chicago` options.
- `TypeScriptRunner.vala:42`: align `strip_ansi` CSI regex `[A-Za-z]`.
- `MermaidFlowEngine.vala:499`: rename `emit_mindmap_Subtree` → `emit_mindmap_subtree`.
- `AlphaFoldBridgePopover.vala:75, 396`: update default AFDB version from `4` to `6`.
- `QualDatabase.vala:1079-1085`: gate `attempt_raw_sql_for_audit_test()` behind internal/test visibility.
- `BiostatDashboard.vala:220-231`: display `or_ci_low`/`or_ci_high` in UI and Quarto summary block.
- `ExecutionEngine.vala:85`: terminate process group (`-pgid`) on cancel/timeout so OpenMP/MPI children don't leak.

---

## 4. Missing Features Across Expert Scopes (Publication Readiness)

| Domain | High-Value Missing Features |
|---|---|
| **Informatics & Math** | Lean 4 **Infoview** (`$/lean/plainGoal`), Mathlib project wizard, `#print axioms` verification, theorem-to-`amsthm` LaTeX export, SVG/PDF/TikZ-PGFPlots export, SymPy/CAS bridge, `algorithm2e` pseudocode studio, lockfile reproducibility audit (`lake-manifest.json`, `uv.lock`, `renv.lock`, `Manifest.toml`), Git tags/history/SHA stamping |
| **Physics & Natural Sciences** | Uncertainty propagation & error bars, weighted curve fitting ($\chi^2$/dof + residuals), SI units checker, vector/quiver/contour/FFT/log-log/polar plots, ODE/PDE RK45 solver, 300/600 DPI journal column-width presets, `IOP`/`Optica`/`ApJ`/`MNRAS`/`A&A`/`SIAM`/`AIP` templates, arXiv tarball packager, `booktabs`+`siunitx` LaTeX table export |
| **Bioinformatics, Biology & Chemistry** | Native FASTA/FASTQ/VCF/BED/GTF/PDB/mmCIF/SDF inspectors, **RDKit/OpenBabel** SMILES↔InChI/2D depiction, reaction stoichiometry balancer, NMR/IR/MS ACS string formatter, **RCSB PDB / PubChem / ChEBI / GEO / SRA / NCBI Gene / RRID** resolvers, **PAE heatmap** + local ColabFold/AF3 loader, primer pair dimer/specificity checker, **RO-Crate** provenance bundle, light-background Okabe-Ito/Viridis figure export |
| **CRA & Clinical Research** | **CONSORT 2010/2025, PRISMA 2020, STROBE, COREQ/SRQR** checklists & flow diagram generator, **21 CFR Part 11** e-signature & Database Lock dossier, pre-LLM HIPAA Safe Harbor / GDPR de-identification gate, SMD in Table 1 (`add_difference`), KM numbers-at-risk & `cox.zph()` PH test, subgroup forest-plot modeling, CDISC SDTM/ADaM validator, Gwet's AC1 / PABAK / confusion matrix |
| **Researchers & PhD Publication** | **CSL style picker** UI, BibTeX validation/duplicate/unused-citation audit, **cross-reference completion** (`@fig-`/`@tbl-`/`@eq-`/`@sec-`/`\ref{}`/`\eqref{}`), live **word count & abstract limit** pill, **thesis (`scrbook`/`memoir`) + `apa7` + Wiley/T&F/Frontiers/arXiv** templates, **ORCID / Affiliations / CRediT** builder, Word **tracked-changes** & `latexdiff` R&R workflow, **one-click submission ZIP packager**, **PDF/A** archival toggle, `--no-execute`/`freeze` toggle, **double-blind anonymization** mode |

---

## 5. EGM Developer Integration Roadmap

### Milestone 1 — Critical Data Safety, PHI & Runtime Fixes (P0 + Critical P1)
1. **Notebook & Export Safety:** Fix `notebook_serializer.vala` (`P0-1`, `P0-2`), `ExportService.vala` RTF→DOCX & temp cleanup (`P0-3`, `P1-33`), `export_native.c` `source_dir` bib resolution (`P0-4`, `P1-37`), `WebSyncService.vala` pending-commit protection & JSON guards (`P0-5`, `P1-30`).
2. **CRA / Clinical Hotfixes:** Fix `ClinicalBiostatsPopover.vala` R triangulation query (`P0-6`), gate `QualWorkbenchPanel.run_elrond_coding_async()` behind `phi_data_lock`/`is_airgapped()` (`P0-7`), suppress `.Rhistory` under PHI lock, make `adjudicate_ai_suggestion()` atomic (`P1-8`), move `get_*()` reads inside `BEGIN IMMEDIATE` (`P1-9`).
3. **Unified `EgressGuard`:** Implement `src/core/EgressGuard.vala` and enforce across `GalaxyClient`, `BioEntityPopover`, `AlphaFoldBridgePopover`, `Structure3DWindow`, `CyRestClient`, and `DatabaseService`/DuckDB (`P1-1`–`P1-4`).
4. **Subprocess & Numerical Safety:** Add timeout/output cap to `TypeScriptRunner.vala` (`P1-15`), UUID + graceful cancel/timeout + UTF-8 backoff to `LeanRunner.vala` (`P1-17`), fix `LeanGeometryEngine` div guard/clamp/Simpson's rule (`P1-18`), fix `LeanGeometryDialog` directive sync/`ymin`/asymptote fills (`P1-19`), and fix `DataGridViewer` European decimal comma parsing (`P1-22`).

### Milestone 2 — Scientific, Regulatory & Citation Fidelity (Remaining P1 + P2)
5. **ALCOA+ v3 & Biostats:** Hash-chained `audit_log` + e-signature groundwork (`P1-7`), `excerpt_sha256` SDV (`P1-10`), character-overlap IRR (`P1-11`), weighted $\kappa$ SE/CI (`P1-12`), prevalence paradox + Gwet's AC1/PABAK (`P1-13`), OR estimator alignment (`P1-14`), OR CI display, replace silent `catch {}` blocks.
6. **Lean 4 & LSP Parity:** Upgrade `LspClient.vala` with `HostBridge`, server-request replies, `lean --server`/`lake serve`, `texlab`, `typescript-language-server` (`P1-16`); add `#print axioms` audit & `$/lean/plainGoal` Infoview foundation.
7. **Bio/Chem & Database Upgrade:** Fix `GalaxyChunkGenerator` collections (`P1-24`), `Structure3DWindow` chain/model/altLoc/mmCIF (`P1-25`), `AlphaFoldBridgePopover` fragments & caching (`P1-26`), GraphML XML parser (`P1-27`), `DatabaseService` Keyring/MariaDB (`P1-5`/`P1-6`), `EnvDiscovery` Conda discovery (`P1-28`), `BioEntityPopover` SantaLucia NN `Tm` (`P1-29`), and `MathChemEngine` chem/partial-deriv fixes (`P1-21`).
8. **Citations, LaTeX & Review UX:** Unify brace-depth `.bib` parser + PubMed double-bracing + DOI normalization (`P1-35`), `ReviewCommentService`/`Panel` gutter & reply-entry fixes (`P1-32`), `BelfalasExportBridge` frontmatter (`P1-31`), `LatexBuildRunner`/`QuartoExportEngine` LuaLaTeX + missing CTAN auto-heal (`P1-34`), `LatexTemplates` `siunitx` (`P1-38`), and `RtfCodec` fixes (`P1-36`).

### Milestone 3 — Publication & Article Submission Features
9. **Vector & Print Figure Pipeline:** Cairo SVG/PDF/300–600 DPI PNG export for `LeanGeometryDialog` (plus TikZ/PGFPlots), light `Imladris-Publication` preset for `CyRestClient`/`NetworkBuilder`, plot zoom/save/failure status in `InlineChunkOutputWidget`.
10. **Manuscript & Submission Suite:** Structured YAML `FrontmatterParser` (ORCID/CRediT/CSL/abstract), `@fig-`/`@tbl-`/`@eq-` cross-ref completion, word-count/abstract-budget pill, `--no-execute`/`freeze` toggle, `scrbook`/`memoir`/`apa7`/`arXiv`/`IOP`/`ACS` templates, CONSORT/PRISMA/STROBE flow wizard, and one-click Submission Bundle ZIP packager with optional double-blind anonymization & PDF/A.
