# Global Software Regulatory & Compliance Statement — Imladris

**Effective Date:** 2026-12-25  
**License:** `Apache-2.0` for core desktop studio (`LICENSE`, `NOTICE`); standalone Papirus symbolic icon data files under `GPL-3.0-or-later` (`data/icons/papirus/LICENSE`).  
**Related Docs:** [PRIVACY.md](PRIVACY.md) · [SECURITY.md](SECURITY.md) · [NOTICE](NOTICE) · [docs/legal/](docs/legal/)  
**Disclaimer:** This document summarizes good-faith technical and open-source compliance measures. It is **not** formal legal advice and does not substitute for qualified legal counsel in your jurisdiction.

## 1. Software Classification & Risk Scope
- Imladris is a **free, open-source, local-first scientific workbench and polyglot IDE** (R, Python, Julia, Quarto, Jupyter, Markdown).
- It is **not** a medical device, clinical decision-support system, or regulated SaaS operated by the maintainer.
- Provided **"AS IS"**, without warranty of any kind to the maximum extent permitted by applicable law, preserving any non-excludable statutory consumer guarantees.
- Users performing regulated **GxP / 21 CFR Part 11 / Annex 11 / GDPR** work are responsible for validating their own deployments, infrastructure, and SOPs (Imladris provides supporting features such as SHA-256 export provenance and immutable SQLite WAL audit logs for qualitative analysis).

## 2. Jurisdiction Alignment Matrix

| Jurisdiction | Key Frameworks | How Imladris Aligns |
|---|---|---|
| **EU / EEA** | GDPR, Cyber Resilience Act (CRA), AI Act, Annex 11 | Zero telemetry, zero HTTP cookies, local system fonts only; `imladris --purge-user-data` for deterministic GDPR Art. 17 local erasure; opt-in BYO/local AI (no bundled LLM); `SECURITY.md` vulnerability reporting; `Apache-2.0` open source. |
| **United States (US)** | CCPA/CPRA, FTC Act, HIPAA / 21 CFR Part 11 (user responsibility) | Zero sale/sharing of personal info; transparent AI/privacy notices; local-first storage; atomic `0600` credential config and system keyring (`libsecret`). |
| **Canada (CA)** | PIPEDA, Quebec Law 25 | Local-only storage; zero remote collection, tracking, or automated decision-making affecting legal rights. |
| **Brazil (BR)** | LGPD, Marco Civil da Internet | No remote personal data processing by maintainer; transparent open-source licensing. |
| **Montenegro / MENA (ME)** | ZZPL (Montenegro), UAE PDPL & regional equivalents | GDPR-aligned local-first architecture; zero cross-border transfers by maintainer. |
| **Japan (JP)** | APPI | Zero personal information collection or third-party transfer by maintainer. |
| **Australia (AU)** | Privacy Act 1988 (APPs), ACL | Zero remote collection; preserves non-excludable statutory consumer guarantees. |
| **New Zealand (NZ)** | Privacy Act 2020, Consumer Guarantees Act | Zero remote collection; respects non-excludable statutory rights. |
| **Mexico (MX)** | LFPDPPP | Zero remote collection or transfer of personal data by maintainer. |

## 3. AI, MCP & Third-Party Transparency
- **Elrond AI** is strictly opt-in (BYO OpenAI-compatible APIs, user-managed local inference servers, or consent-gated cloud providers); **no LLM engine is bundled**.
- **MCP server** execution is disabled by default and gated by `IMLADRIS_MCP_ALLOW_EXEC=1`.
- **Non-affiliation & trademarks:** See `NOTICE` (independent project; not affiliated with Posit PBC, Project Jupyter, Bioconductor, Galaxy Project, Cytoscape, GitHub/Microsoft, Google DeepMind/EMBL-EBI, Ollama, LM Studio, or Zotero).
- **Limitations:** Nothing in this repository limits rights or liabilities that cannot legally be excluded under mandatory local law.
