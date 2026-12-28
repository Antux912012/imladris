# Imladris — Cut List, Non-Goals & Market-Killer Strategy Report

**Date:** 2026-12-28  
**Panels:** Informatics & Math · Natural Sciences & Physics · Bioinformatics, Biology & Chemistry · CRA & Clinical Compliance · Academic Researchers & PhD Students  

---

## Executive Consensus

Across **all 5 independent expert panels**, the strategic diagnosis is remarkably unified:

> **Imladris already has the hardest, rarest foundation right** — native GTK4/Libadwaita speed, polyglot R/Python/Julia/Lean/SQL execution, Flatpak/HostBridge routing, SQLite WAL provenance, Zotero/DOI/PubMed/arXiv citations, and strict Air-Gapped / PHI locking.
>
> **Where engineering time is bleeding:** maintaining fragile, hand-rolled reimplementations of mature ecosystems (regex LaTeX-to-HTML, OLE2 `.ppt`, RTF WYSIWYG, 28×28 3D polygon soup, 3 separate BibTeX parsers, duplicated Vala biostats, toy GraphML/EDC clones).

---

## 1. Cut, Consolidate, or Freeze List (Low-Value / Redundant / Bloated)

### Highest-Impact Removals & Consolidations (Consensus Across 3–5 Panels)

| Priority | Component / Feature | Evidence | Panels | Action |
|---|---|---|---|---|
| **CUT/REPLACE** | **Hand-rolled regex LaTeX/mhchem-to-HTML engine** (~530+ LOC) | `src/core/MathChemEngine.vala:1338-1620`, `MathChemEditorDialog.vala` | Informatics/Math, Physics, Bio/Chem | Replace preview renderer with **locally bundled offline KaTeX + `mhchem`**. Freeze custom HTML/CSS layout hacks. |
| **CUT** | **Hand-rolled OLE2 `.ppt` binary writer** (~270 LOC) | `src/services/ExportService.vala:1667-1939` | Researchers/PhD | Delete. Legacy PowerPoint 97–2003 text-only slides have zero academic demand in 2026. |
| **CUT** | **Hand-rolled OOXML `.pptx` ZIP writer** (~170 LOC) | `src/services/ExportService.vala:1495-1665` | Researchers/PhD | Delete. Duplicates Quarto/Pandoc without math, tables, or figures. Fail honestly if Quarto/Pandoc is missing. |
| **FREEZE/DROP** | **WYSIWYG RTF Editor + Codec** (~1,490 LOC) | `src/core/RtfCodec.vala` (866 LOC) + `src/ui/RtfEditorView.vala` (624 LOC) | Researchers/PhD | Freeze or drop editing; keep read-only import via LibreOffice/Pandoc. Reinvest those 1,500 LOC in **`.docx` round-trip**. |
| **CONSOLIDATE** | **3 separate BibTeX parsers** | `ZoteroService.vala`, `DoiBibService.vala`, `export_native.c` | Researchers/PhD | Unify into **one** brace-depth-aware `.bib` module in `src/core/`. |
| **CONSOLIDATE** | **Duplicate subprocess runners & ANSI strippers** | `LeanRunner.vala`, `TypeScriptRunner.vala`, `GitService.vala`, `ExecutionEngine.vala` | Informatics/Math, Physics | Unify under one `HostBridge`-aware runner with uniform timeout, `SIGTERM→SIGKILL`, UTF-8 cap, and ANSI stripping. |
| **CONSOLIDATE** | **Duplicate `qual_stats.R` (file + Vala string literal)** | `scripts/qual_stats.R` vs. `QualStatsEngine.vala:824-895` | CRA | Ship `scripts/qual_stats.R` once as a GResource/data asset. |
| **CONSOLIDATE** | **Duplicate LaTeX & Quarto build paths** | `ExportService.vala` vs. `LatexBuildRunner.vala` vs. `QuartoExportEngine.vala` | Researchers/PhD, Physics | Route `.tex` through `LatexBuildRunner` and `.qmd` through `QuartoExportEngine`. |
| **SHRINK** | **Over-engineered Cairo/Pango "fake LaTeX" PDF fallback** (~750 LOC) | `src/core/export_native.c:663-1398` | Researchers/PhD | Shrink to minimal emergency preview or delegate fallback to **bundled Typst** (real math, tables, images, citations). |
| **REPLACE** | **2D `<canvas>` C-alpha line viewer** | `src/bridges/taniquetil/Structure3DWindow.vala` | Bio/Chem | Replace with locally bundled **3Dmol.js or Mol\*** rather than maintaining a toy 3D backbone renderer. |
| **FREEZE/DEMOTE** | **28×28 3D painter's-algorithm surface plotter + hardcoded Vala PDFs** | `src/ui/LeanGeometryDialog.vala`, `LeanGeometryEngine.vala` | Informatics/Math, Physics | Do **not** build a mini-OpenGL or Vala CAS. Keep 2D/schematic Lean view driven by a clean `PlotSpec` struct; delegate heavy 3D/stats to Python/R/Julia. |
| **CONSOLIDATE** | **4-way overlapping project manifests** | `src/core/MallornManager.vala` (`.mallorn`, `.Rproj`, `.mallorn.json`, `imladris.toml`) | Bio/Chem | Keep **one canonical manifest** (+ optional `.Rproj` export). |
| **CUT/SIMPLIFY** | **Custom natural-math Unicode/SubSup dialects** | `MathChemEngine.vala` (`MARKDOWN_SUBSUP`, `MARKDOWN_UNICODE`) | Informatics/Math, Physics | Scientists publish in standard LaTeX + `mhchem` + `siunitx`, not `H~2~O` or Unicode `x²`. |
| **FREEZE/STOP** | **Qualitative hairball graph canvas + unconditional CyREST polling + fake EDC queries** | `QualGraphView.vala`, `CyRestClient.vala`, `QualWorkbenchPanel.vala` | CRA, Bio/Chem | Pause 15s localhost polling when idle; stop building bespoke force-directed graph physics or toy Rave-like queries; keep structured span review comments + static SVG/CX2 export. |
| **DECOUPLE** | **Hardcoded escaped LaTeX templates inside Vala source** | `src/core/LatexTemplates.vala` | Physics | Move templates to editable data/JSON/YAML files so journal updates never require recompiling Imladris. |
| **CLEANUP** | **Small dead/misplaced items** | `GitHubPublishDialog.vala:56-77` (AI Copilot toggle inside Publish), `PresentationTemplateDialog.vala` (`reveal_deck.ts`/`slidev_deck.ts`), `QualDatabase.vala:1079` (`attempt_raw_sql_for_audit_test()`), `ArekyerBridge.vala` (thin pass-through), `DataGridViewer.vala` (currency stripping in scientific grid), `CodebookSidebar.vala` (rename unauthenticated "Blinded Mode" to "Coder Filter" until backed by auth) | All | Remove, relocate, or rename honestly. |

---

## 2. Non-Goals — Features NOT Worth Integrating (Protect Focus)

Leave these to best-in-class dedicated tools and bridge to them instead:

1. **Full Word / Google Docs / Overleaf CRDT multiplayer & WYSIWYG layout** — Async Git + sidecar review threads + `.docx` round-trip covers 90% of real academia without CRDT hell.
2. **Full Zotero / Reference Manager library UI** — Be the best Zotero + `.bib` + DOI/PMID/arXiv *client*, not a mediocre Zotero clone.
3. **Full CAS / Symbolic Math Engine in Vala** — Bridge to SymPy / Julia Symbolics / Lean 4.
4. **Full 3D / CAD / PyMOL / ChimeraX / ChemDraw / IGV / SnapGene / MestReNova clones** — Embed lightweight offline viewers (Mol\*, RDKit SVG) and offer *"Open in ChimeraX / PyMOL / Cytoscape"*.
5. **Full Origin / Excel spreadsheet formula engine** — Keep `DataGridViewer` read-only, virtualized, with summary stats & `booktabs`/`siunitx` LaTeX export.
6. **Full EDC / eCRF / CTMS / eTMF / SAS CDISC ETL / Covidence screening platform** — Out of scope for a scientific authoring workbench.
7. **Full GitKraken / Magit clone or VS Code clone** — Keep Git focused on status, diff, commit, branch, tag, and SHA stamping.
8. **Galaxy workflow DAG scheduler / HPC job UI** — Browse, pull with provenance, generate chunks; leave execution to Galaxy/Nextflow/Snakemake.
9. **Visual drag-and-drop proof builder / Mermaid Canva clone / TypeScript slide decks** — Researchers prefer diffable text + live vector previews.
10. **General-purpose DB Admin IDE (DBeaver/DataGrip)** — Keep read-only exploration + reproducible `{sql}`/R/Python chunk export.
11. **Intrusive AI inside submission/publish dialogs** — Keep AI strictly opt-in and firewall-respecting for IRB/embargoed/GxP manuscripts.

---

## 3. Market-Killer Features (The Unfair Moat)

If Imladris invests **only** in the 7 highest-leverage differentiators below, no single competitor (Overleaf, Word, RStudio, Positron, Jupyter, VS Code, NVivo, Prism) matches it:

1. **Zero-Drift "Verified Manuscript" Provenance (Code + Data + Proofs → Prose)**
   - Every statistic, CI, p-value, `siunitx` uncertainty (`\qty{9.806(12)}{\m\per\s\squared}`), Table 1 cell, qualitative quote, and Lean 4 theorem (`#print axioms`) binds cryptographically to its exact source hash and Git commit SHA.
   - Change one patient row, one span, or one line of code → Imladris flags the **exact stale sentences, tables, and proofs**. Export a one-click **RO-Crate / Artifact Evaluation / ALCOA+ Inspector Dossier**.

2. **One-Click "Journal Submission Bundle" + Automated Pre-Flight Gate**
   - Pick a venue (*Nature*, *Cell*, *PRL/APS*, *IEEE*, *ACM*, *APA 7th*, *PLOS*, *Elsevier*, *ACS*, *arXiv*) → export a single verified ZIP/tarball containing:
     - Compiled PDF/A + flattened `.tex`/`.bbl` (verified compiling standalone)
     - Separate **vector PDF/EPS/SVG or 300–600 DPI TIFF** figures at exact journal column widths (`88 mm` / `180 mm` / `3.375 in` / `6.75 in`)
     - Supplementary Information + Cover Letter
     - **Double-blind anonymization toggle** (strips author, email, affiliations, acknowledgments, PDF metadata)
     - Pre-flight report: broken/uncited keys, duplicate DOIs, abstract word-count limit, colorblind safety, missing RRIDs/ethics/line numbers, EQUATOR checklist (CONSORT/STROBE/PRISMA/COREQ), and inline p-value/N consistency.

3. **True Zero-Egress, Air-Gapped Local-First Firewall (Hospital / CRO / Pharma / Defense Wedge)**
   - Unbypassable `EgressGuard` + `phi_data_lock` across *every* surface (AI, DuckDB external access, `.Rhistory`, recovery shadows, telemetry, Galaxy/AFDB/CyREST) + local offline **HIPAA Safe Harbor PHI scanner/redactor** + bundled offline **KaTeX + Typst + TinyTeX**.
   - Cloud tools (Overleaf, Word Copilot, Colab) are legally disqualified in regulated/embargoed labs — Imladris owns that market outright.

4. **Word/DOCX Tracked-Changes Round-Trip + Local `latexdiff` R&R Cockpit**
   - Solves academia's #1 pain point: export clean `.docx` (with resolved CSL citations & `@fig-`/`@tbl-`/`@eq-` cross-refs) for non-LaTeX PIs/co-authors → re-import Word comments and `w:ins`/`w:del` tracked changes right into `ReviewCommentsPanel`.
   - Built-in `latexdiff` against any Git commit/tag produces a **redline PDF** + side-by-side **point-by-point Response-to-Reviewers rebuttal PDF/DOCX**.

5. **Executable Manuscript + `< 1s` Prose-Only Rebuild (`freeze` / `--no-execute`)**
   - Run R/Bioconductor, Python/scverse/PyTorch, Julia, SQL/DuckDB, and Lean 4 side by side with a streaming runner (live stdout, process-group kill `-pgid`, CPU/RAM/GPU badge), then fix typos in `< 1s` without re-running 20-minute simulations.

6. **Real Lean 4 Infoview (`lake serve` + `$/lean/plainGoal`) → Machine-Checked `amsthm` LaTeX**
   - Live cursor-tracked tactic state right inside a fast, native, non-Electron academic workbench, exporting verified theorems directly to `\begin{theorem}...\end{theorem}` with a kernel-axiom verification receipt.

7. **Drop-In Offline Bio/Chem/Physics Scientific Cards (Mol\* + PAE + RDKit + Weighted Curve Fit)**
   - Drop local unpublished AlphaFold3/ColabFold `.cif`+PAE, SMILES/SDF, or raw `.dat`/`.csv` lab traces with `x ± σ_x, y ± σ_y` straight into `.qmd` → interactive offline inspection + instant reproducible Python/R/Julia fit/depiction code + publication-grade vector SVG/PDF figure.
