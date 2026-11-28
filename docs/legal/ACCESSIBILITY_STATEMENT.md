# Accessibility Conformance Statement (EAA 2025, WCAG 2.1 AA, UK Equality Act 2010 & US ADA)

> **DRAFT FOR LEGAL COUNSEL REVIEW:** This statement reflects technical accessibility controls verified in the Imladris codebase (`v0.45.0`). Review with legal counsel prior to formal regulatory filing.

**Effective Date:** `[EFFECTIVE_DATE]`  
**Standards:** **WCAG 2.1 Level AA**, **EN 301 549**, **European Accessibility Act (Directive (EU) 2019/882)**, **UK Equality Act 2010**, and **US ADA**

---

## 1. Conformance Measures Implemented in Code

* **Color Contrast (>= 4.5:1):**
  * **Help Hub & Qualitative Views (Nord Dark):** `#ECEFF4` foreground on `#2E3440` background (`12.1:1` contrast ratio); `#D8DEE9` muted text on `#2E3440` (`10.3:1`).
  * **Help Hub & Qualitative Views (Crisp Light):** `#1E242B` foreground on `#FFFFFF` background (`15.6:1`); `#475569` muted text on `#FFFFFF` (`7.5:1`).
  * **Native GTK4 / Libadwaita:** Inherits platform high-contrast and system dark/light style tokens (`Adw.StyleManager`), plus a dedicated Eye-Friendly reading theme.
* **Keyboard Navigation & Focus Visibility:**
  * All native GTK4 controls, `Adw.Dialog`s, `Gtk.ColumnView`, and `Gtk.ListView` widgets support full `Tab` / `Shift+Tab` traversal and `Esc` dismissal.
  * `HelpHubPanel` enforces explicit `2px solid` `:focus-visible` outlines on interactive links and code-insertion buttons.
* **Reduced Motion:**
  * `HelpHubPanel` honors `@media (prefers-reduced-motion: reduce)`, and Imladris provides configurable `0ms` ("PuTTY Instant") animation physics in Preferences.
* **Assistive Labels:**
  * Toolbar buttons include descriptive `tooltip_text` / accessible names; WebKit code-insertion controls include explicit `aria-label` attributes.

---

## 2. Known Technical Limitations

* **Cairo Custom Canvases (`QualGraphView`, `BiostatDashboard`, `ClinicalBiostatsPopover`):** Interactive node-graph and power-curve `Gtk.DrawingArea` canvases are visual supplements; equivalent tabular data is exposed in `EvidenceMatrixView` (`Gtk.ColumnView`), `BiostatDashboard` `Adw.ActionRow`s, and Markdown/CSV exports.

---

## 3. Accessibility Feedback & Enforcement

To report an accessibility barrier or request an accessible alternative format, contact:

* **Accessibility Contact:** `[PRIVACY_CONTACT_EMAIL]` / `[SUPPORT_EMAIL]`
* **Expected Response Time:** Within **15 business days**.
