<!--
SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
SPDX-License-Identifier: Apache-2.0
-->

# Real-World Examples (Bioinformatics & Clinical R&D)

Practical, self-contained, copy-pasteable Quarto (`.qmd`), Python 3.14, R, and CLI workflows tailored for **Imladris (`v0.49.3` / GNOME 51)**. Each example runs out of the box inside an Imladris workspace (Standard or Sandboxed `.venv` / `renv`) with no external files required.

> [!TIP]
> Create a new `.qmd` document in Imladris, paste any example below, and run individual chunks interactively or render the full report to HTML, PDF, or ODT. For installing packages mentioned here, use the [[Packages Ribbon Manager|Packages-Ribbon-Manager]].

---

## Table of Contents

1. [AlphaFold / PDB pLDDT Structural Quality Check (Python 3.14 + NumPy)](#1-alphafold--pdb-plddt-structural-quality-check-python-314--numpy)
2. [RT-qPCR ΔΔCt Fold-Change Analysis (R tidyverse / ggplot2)](#2-rt-qpcr-δδct-fold-change-analysis-r-tidyverse--ggplot2)
3. [RNA-seq Differential Expression Summary & Volcano Plot (Python pandas / matplotlib)](#3-rna-seq-differential-expression-summary--volcano-plot-python-pandas--matplotlib)
4. [Clinical Trial Two-Sample Power & Sample Size Calculation (ICH E9, R)](#4-clinical-trial-two-sample-power--sample-size-calculation-ich-e9-r)
5. [Headless Reproducible Build & SHA-256 Provenance Check (CLI)](#5-headless-reproducible-build--sha-256-provenance-check-cli)

---

## 1. AlphaFold / PDB pLDDT Structural Quality Check (Python 3.14 + NumPy)

AlphaFold DB stores per-residue **pLDDT** confidence scores (`0–100`) in the PDB **B-factor** column (columns 61–66 of `ATOM` records). This snippet parses `CA` atoms from a PDB string or file, summarizes standard AlphaFold confidence bands, and plots the confidence track.

````qmd
---
title: "AlphaFold / PDB pLDDT Structural Quality Check"
format: html
jupyter: python3
---

```{python}
from pathlib import Path
import numpy as np
import matplotlib.pyplot as plt

# Optional: point to a downloaded AlphaFold PDB file (e.g. Path("AF-P04637-F1-model_v4.pdb"))
PDB_FILE = None

# Minimal self-contained PDB snippet (B-factor column 61-66 holds pLDDT)
SAMPLE_PDB = """\
ATOM      1  CA  MET A   1       0.000   0.000   0.000  1.00 41.20           C
ATOM      2  CA  GLU A   2       3.800   0.000   0.000  1.00 46.80           C
ATOM      3  CA  GLU A   3       7.600   0.100   0.000  1.00 55.40           C
ATOM      4  CA  PRO A   4      11.300   0.400   0.200  1.00 63.10           C
ATOM      5  CA  GLN A   5      15.100   0.200   0.500  1.00 72.50           C
ATOM      6  CA  SER A   6      18.800   0.000   0.800  1.00 81.90           C
ATOM      7  CA  ASP A   7      22.500   0.300   1.000  1.00 91.40           C
ATOM      8  CA  PRO A   8      26.200   0.700   1.100  1.00 95.80           C
ATOM      9  CA  SER A   9      29.900   1.000   1.000  1.00 97.10           C
ATOM     10  CA  VAL A  10      33.600   1.200   0.800  1.00 94.30           C
ATOM     11  CA  GLU A  11      37.300   1.100   0.500  1.00 88.60           C
ATOM     12  CA  PRO A  12      41.000   0.900   0.200  1.00 79.40           C
ATOM     13  CA  PRO A  13      44.700   0.500   0.100  1.00 66.20           C
ATOM     14  CA  LEU A  14      48.400   0.200   0.000  1.00 52.80           C
ATOM     15  CA  SER A  15      52.100   0.000   0.000  1.00 39.70           C
ATOM     16  CA  GLN A  16      55.800   0.100   0.000  1.00 35.10           C
"""

pdb_text = Path(PDB_FILE).read_text(encoding="utf-8") if PDB_FILE else SAMPLE_PDB

res_ids = []
plddt_vals = []
for line in pdb_text.splitlines():
    if line.startswith("ATOM") and line[12:16].strip() == "CA":
        res_ids.append(int(line[22:26].strip()))
        plddt_vals.append(float(line[60:66].strip()))

res = np.asarray(res_ids, dtype=np.int32)
plddt = np.asarray(plddt_vals, dtype=np.float64)

bands = {
    "Very high (>=90)": (plddt >= 90).sum(),
    "Confident (70-90)": ((plddt >= 70) & (plddt < 90)).sum(),
    "Low (50-70)": ((plddt >= 50) & (plddt < 70)).sum(),
    "Very low (<50)": (plddt < 50).sum(),
}

print(f"Residues parsed : {plddt.size}")
print(f"Mean pLDDT      : {plddt.mean():.2f}")
print(f"Median pLDDT    : {np.median(plddt):.2f}")
print(f"Min / Max pLDDT : {plddt.min():.2f} / {plddt.max():.2f}")
for label, count in bands.items():
    print(f"  {label:<18}: {count:4d} ({100.0 * count / plddt.size:5.1f}%)")

fig, ax = plt.subplots(figsize=(8, 3.6), dpi=120)
ax.axhspan(90, 100, color="#0053D6", alpha=0.12, label="Very high (>=90)")
ax.axhspan(70, 90,  color="#65CBF3", alpha=0.18, label="Confident (70-90)")
ax.axhspan(50, 70,  color="#FFDB13", alpha=0.18, label="Low (50-70)")
ax.axhspan(0,  50,  color="#FF7D45", alpha=0.14, label="Very low (<50)")
ax.plot(res, plddt, color="#1D2B53", linewidth=1.8, marker="o", markersize=4)
ax.set_ylim(0, 102)
ax.set_xlabel("Residue Index")
ax.set_ylabel("pLDDT Score")
ax.set_title("Per-Residue AlphaFold / PDB pLDDT Confidence Track")
ax.legend(loc="lower right", fontsize=8, frameon=True)
fig.tight_layout()
plt.show()
```
````

> Pairs naturally with Imladris's **Taniquetil** Structural Biology Bridge (see [[Structural Biology and Bio-Entities|Structural-Biology-and-Bio-Entities]]).

---

## 2. RT-qPCR ΔΔCt Fold-Change Analysis (R `tidyverse` / `ggplot2`)

Implements the Livak & Schmittgen (2001) `2^(-ΔΔCt)` relative quantification method using biological replicates, computes a Welch *t*-test on `ΔCt` values (where assumptions are closer to normality), and renders a publication-ready bar + replicate plot.

````qmd
---
title: "RT-qPCR ΔΔCt Fold-Change Analysis"
format: html
---

```{r}
#| message: false
#| warning: false
library(tidyverse)

# Self-contained biological replicate Ct dataset
ct_data <- tribble(
  ~sample, ~condition, ~gene,   ~ct,
  "C1",    "Control",  "TP53",  24.12,
  "C2",    "Control",  "TP53",  24.35,
  "C3",    "Control",  "TP53",  23.98,
  "C4",    "Control",  "TP53",  24.21,
  "T1",    "Treated",  "TP53",  22.05,
  "T2",    "Treated",  "TP53",  21.88,
  "T3",    "Treated",  "TP53",  22.24,
  "T4",    "Treated",  "TP53",  21.97,
  "C1",    "Control",  "GAPDH", 18.04,
  "C2",    "Control",  "GAPDH", 18.18,
  "C3",    "Control",  "GAPDH", 17.95,
  "C4",    "Control",  "GAPDH", 18.11,
  "T1",    "Treated",  "GAPDH", 18.09,
  "T2",    "Treated",  "GAPDH", 18.02,
  "T3",    "Treated",  "GAPDH", 18.15,
  "T4",    "Treated",  "GAPDH", 18.06
)

# 1. Compute ΔCt = Ct(target) - Ct(reference) per biological replicate
dct <- ct_data |>
  pivot_wider(names_from = gene, values_from = ct) |>
  mutate(delta_ct = TP53 - GAPDH)

# 2. Calibrate against the mean Control ΔCt
calibrator_mean <- dct |>
  filter(condition == "Control") |>
  summarise(m = mean(delta_ct)) |>
  pull(m)

ddct <- dct |>
  mutate(
    dd_ct = delta_ct - calibrator_mean,
    fold_change = 2^(-dd_ct)
  )

# 3. Statistical test on ΔCt values (Welch two-sample t-test)
ttest_res <- t.test(delta_ct ~ condition, data = ddct)
print(ttest_res)

# 4. Summary table (mean ddCt +/- SD mapped to asymmetric fold-change range)
summary_tbl <- ddct |>
  group_by(condition) |>
  summarise(
    n = n(),
    mean_dct = mean(delta_ct),
    sd_dct = sd(delta_ct),
    mean_ddct = mean(dd_ct),
    fc_geom = 2^(-mean_ddct),
    fc_low = 2^(-(mean_ddct + sd_dct)),
    fc_high = 2^(-(mean_ddct - sd_dct)),
    .groups = "drop"
  )

knitr::kable(summary_tbl, digits = 3, caption = "RT-qPCR ΔΔCt Summary (TP53 normalized to GAPDH)")

# 5. Publication-ready plot
ggplot(summary_tbl, aes(x = condition, y = fc_geom, fill = condition)) +
  geom_col(width = 0.55, alpha = 0.85) +
  geom_errorbar(aes(ymin = fc_low, ymax = fc_high), width = 0.16, linewidth = 0.7) +
  geom_jitter(
    data = ddct,
    aes(x = condition, y = fold_change),
    width = 0.08, size = 2.4, alpha = 0.85, show.legend = FALSE
  ) +
  geom_hline(yintercept = 1, linetype = "dashed", color = "grey40") +
  scale_fill_manual(values = c("Control" = "#6C7A89", "Treated" = "#2E86AB")) +
  labs(
    title = "TP53 Relative Expression (RT-qPCR ΔΔCt)",
    subtitle = sprintf("Welch t-test on ΔCt: p = %.4g", ttest_res$p.value),
    x = NULL,
    y = expression("Fold Change (" * 2^{-Delta*Delta*C[t]} * ")")
  ) +
  theme_minimal(base_size = 12) +
  theme(legend.position = "none")
```
````

---

## 3. RNA-seq Differential Expression Summary & Volcano Plot (Python `pandas` / `matplotlib`)

Summarizes a DESeq2/edgeR-style differential expression table using Benjamini-Hochberg adjusted p-values (`padj < 0.05`) and fold-change thresholds (`|log2FoldChange| >= 1.0`), prints the top regulated genes, and generates a volcano plot. Swap in your own CSV via `pd.read_csv("deseq2_results.csv")`.

````qmd
---
title: "RNA-seq Differential Expression Volcano Plot"
format: html
jupyter: python3
---

```{python}
import numpy as np
import pandas as pd
import matplotlib.pyplot as plt

# Optional: replace synthetic dataset with a real DESeq2 export
# df = pd.read_csv("deseq2_results.csv")

rng = np.random.default_rng(42)
n_genes = 2000
log2fc = rng.normal(0.0, 0.75, size=n_genes)
pvalue = rng.uniform(1e-6, 1.0, size=n_genes)

# Inject realistic differentially expressed genes
up_idx = np.arange(0, 35)
dn_idx = np.arange(35, 70)
log2fc[up_idx] = rng.uniform(1.2, 4.2, size=up_idx.size)
log2fc[dn_idx] = rng.uniform(-4.0, -1.2, size=dn_idx.size)
pvalue[up_idx] = 10 ** rng.uniform(-10, -2.5, size=up_idx.size)
pvalue[dn_idx] = 10 ** rng.uniform(-10, -2.5, size=dn_idx.size)

# Benjamini-Hochberg FDR adjustment
order = np.argsort(pvalue)
ranked_p = pvalue[order]
bh = np.minimum.accumulate((ranked_p * n_genes / np.arange(1, n_genes + 1))[::-1])[::-1]
padj = np.empty_like(bh)
padj[order] = np.clip(bh, 0.0, 1.0)

genes = [f"GENE{i:04d}" for i in range(1, n_genes + 1)]
genes[0:5] = ["CDKN1A", "MDM2", "BBC3", "GDF15", "FAS"]
genes[35:40] = ["CCNB1", "CDK1", "PLK1", "AURKA", "TOP2A"]

df = pd.DataFrame({
    "gene": genes,
    "log2FoldChange": log2fc,
    "pvalue": pvalue,
    "padj": padj,
})

# Classification
PADJ_CUTOFF = 0.05
LFC_CUTOFF = 1.0

df["neg_log10_padj"] = -np.log10(np.maximum(df["padj"], 1e-300))
df["status"] = "Not Significant"
df.loc[(df["padj"] < PADJ_CUTOFF) & (df["log2FoldChange"] >= LFC_CUTOFF), "status"] = "Up-regulated"
df.loc[(df["padj"] < PADJ_CUTOFF) & (df["log2FoldChange"] <= -LFC_CUTOFF), "status"] = "Down-regulated"

print("Differential Expression Counts:")
print(df["status"].value_counts().to_string())
print("\nTop 10 Significant Genes:")
print(
    df.sort_values("padj")
      .head(10)[["gene", "log2FoldChange", "padj", "status"]]
      .to_string(index=False)
)

# Volcano plot
colors = {
    "Not Significant": "#9AA5B1",
    "Up-regulated": "#D64550",
    "Down-regulated": "#2E86AB",
}

fig, ax = plt.subplots(figsize=(7.5, 5.2), dpi=120)
for label, grp in df.groupby("status"):
    ax.scatter(
        grp["log2FoldChange"],
        grp["neg_log10_padj"],
        s=14,
        alpha=0.75 if label != "Not Significant" else 0.4,
        color=colors[label],
        label=f"{label} (n={len(grp)})",
        edgecolors="none",
    )

ax.axhline(-np.log10(PADJ_CUTOFF), color="#444444", linestyle="--", linewidth=0.9)
ax.axvline(LFC_CUTOFF, color="#444444", linestyle="--", linewidth=0.9)
ax.axvline(-LFC_CUTOFF, color="#444444", linestyle="--", linewidth=0.9)

for _, row in df[df["status"] != "Not Significant"].sort_values("padj").head(8).iterrows():
    ax.annotate(
        row["gene"],
        (row["log2FoldChange"], row["neg_log10_padj"]),
        xytext=(4, 4),
        textcoords="offset points",
        fontsize=8,
        fontweight="bold",
    )

ax.set_xlabel("log2 Fold Change")
ax.set_ylabel("-log10 Adjusted p-value (BH FDR)")
ax.set_title("RNA-seq Differential Expression Volcano Plot")
ax.legend(frameon=True, fontsize=8, loc="upper left")
fig.tight_layout()
plt.show()
```
````

---

## 4. Clinical Trial Two-Sample Power & Sample Size Calculation (ICH E9, R)

Performs an **ICH E9**-style two-sample superiority sample size calculation for a continuous primary endpoint (1:1 allocation, two-sided `α = 0.05`), applies a 15% dropout inflation factor, and plots the statistical power curve (`1 - β` vs. total randomized `N`). Uses only base R `stats` (plus `ggplot2` for the curve).

````qmd
---
title: "Clinical Trial Two-Sample Power & Sample Size (ICH E9)"
format: html
---

```{r}
#| message: false
#| warning: false
# Design parameters (replace with protocol assumptions)
alpha        <- 0.05   # Two-sided Type I error rate
power_target <- 0.90   # Desired statistical power (1 - beta)
delta        <- 4.5    # Minimum clinically important difference (e.g., mmHg)
sd_pooled    <- 12.0   # Assumed common standard deviation
dropout_rate <- 0.15   # Anticipated attrition rate (15%)

# Exact two-sample t-test calculation (1:1 allocation)
res <- stats::power.t.test(
  delta       = delta,
  sd          = sd_pooled,
  sig.level   = alpha,
  power       = power_target,
  type        = "two.sample",
  alternative = "two.sided"
)

n_per_arm_eval <- ceiling(res$n)
n_per_arm_rand <- ceiling(n_per_arm_eval / (1 - dropout_rate))
n_total_rand   <- 2 * n_per_arm_rand

cat(sprintf(
  "Standardized effect size (Cohen's d): %.3f\n", delta / sd_pooled
))
cat(sprintf(
  "Evaluable subjects per arm (%.0f%% power): %d (Total: %d)\n",
  power_target * 100, n_per_arm_eval, 2 * n_per_arm_eval
))
cat(sprintf(
  "Randomized per arm (incl. %.0f%% dropout): %d (Total N: %d)\n",
  dropout_rate * 100, n_per_arm_rand, n_total_rand
))

# Sensitivity table across power targets (80%, 85%, 90%, 95%)
power_grid <- c(0.80, 0.85, 0.90, 0.95)
sens_tbl <- do.call(rbind, lapply(power_grid, function(p) {
  r <- stats::power.t.test(delta = delta, sd = sd_pooled, sig.level = alpha, power = p)
  n_eval <- ceiling(r$n)
  n_rand <- ceiling(n_eval / (1 - dropout_rate))
  data.frame(
    Target_Power = sprintf("%.0f%%", p * 100),
    Evaluable_Per_Arm = n_eval,
    Randomized_Per_Arm = n_rand,
    Total_Randomized_N = 2 * n_rand
  )
}))
knitr::kable(sens_tbl, caption = "ICH E9 Two-Sample Power Sensitivity Table")

# Power curve (1 - beta vs. Total Evaluable N)
n_seq <- seq(40, 420, by = 10)
pwr_curve <- vapply(n_seq, function(n_tot) {
  stats::power.t.test(
    n = n_tot / 2, delta = delta, sd = sd_pooled,
    sig.level = alpha, type = "two.sample", alternative = "two.sided"
  )$power
}, numeric(1))

plot(
  n_seq, pwr_curve * 100, type = "l", lwd = 2.2, col = "#2E86AB",
  xlab = "Total Evaluable Subjects (N, 1:1 Allocation)",
  ylab = "Statistical Power (1 - beta, %)",
  main = sprintf("Two-Sample Power Curve (delta = %.1f, SD = %.1f, alpha = %.2f)", delta, sd_pooled, alpha),
  ylim = c(0, 100)
)
abline(h = power_target * 100, lty = 2, col = "#D64550")
abline(v = 2 * n_per_arm_eval, lty = 2, col = "#555555")
points(2 * n_per_arm_eval, power_target * 100, pch = 19, col = "#D64550", cex = 1.2)
grid(col = "grey85")
```
````

---

## 5. Headless Reproducible Build & SHA-256 Provenance Check (CLI)

For CI/CD pipelines, HPC clusters, and regulated clinical/bioinformatics submissions, you can render your `.qmd` / `.Rmd` report headlessly and generate a tamper-evident **SHA-256 provenance manifest** covering inputs, code, environment locks, and rendered outputs.

```bash
# 1. Record tool and Imladris versions
imladris --version
python3 --version
Rscript --version
quarto --version

# 2. (Optional) Activate the project's isolated Python environment
source .venv/bin/activate

# 3. Render Quarto report headlessly to HTML (or PDF / ODT)
quarto render report.qmd --to html --no-browser

# Alternative for RMarkdown (.Rmd) reports
# Rscript -e "rmarkdown::render('report.Rmd', output_format = 'html_document')"

# 4. Generate a SHA-256 provenance manifest for source, data, locks, and artifacts
sha256sum report.qmd report.html data/*.csv renv.lock requirements.txt 2>/dev/null \
  > SHA256SUMS.txt

# 5. Inspect the manifest
cat SHA256SUMS.txt

# 6. Verify integrity later or on another machine (exits non-zero if any byte changed)
sha256sum -c SHA256SUMS.txt
```

> [!NOTE]
> If your Imladris session also exposes the **Model Context Protocol (MCP)** stdio server to an external tool or automation script, launch it with:
> ```bash
> imladris --mcp-server
> ```

---

## Related Guides

* [[Installation and Building|Installation-and-Building]] — Installing Imladris `v0.49.3` (GNOME 51 / Python 3.14).
* [[Projects and Sandboxing|Projects-and-Sandboxing]] — Isolating per-project `renv` (R) and `.venv` (Python) environments.
* [[WIKI 02 // Arekyer: Galaxy-to-Quarto Bridge|Galaxy-to-Quarto-Bridge]] — Pulling Galaxy histories into reproducible `.qmd` analyses.
* [[WIKI 03 // Taniquetil & Yavanna: Structural Biology|Structural-Biology-and-Bio-Entities]] — AlphaFold DB and PDB structural workflows inside the IDE.
* [[Exporting ODT, ODP & PDF|Exporting-ODT-ODP-PDF]] — Rendering reports to OpenDocument and publication formats.
