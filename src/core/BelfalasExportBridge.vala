// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

/**
 * Single Responsibility: Convert an active Imladris notebook into a reproducible
 * Belfalas-compatible slide deck or symposium poster with SHA-256 provenance,
 * and optionally hand off the generated artifact to Belfalas if installed.
 *
 * Themes mirror Belfalas data/templates/web/:
 *   clean-swiss | obsidian-studio | technical-mono | warm-monograph
 */

using GLib;

namespace Imladris.Core {

    public enum BelfalasExportKind {
        SLIDE_DECK,
        SYMPOSIUM_POSTER
    }

    public struct BelfalasThemeSpec {
        public string id;
        public string display_name;
        public string bg_hex;
        public string fg_hex;
        public string accent_hex;
        public string quarto_theme;
    }

    public class BelfalasExportBridge : GLib.Object {

        public const string BELFALAS_APP_ID = "io.github.Antux912012.Belfalas";

        public static BelfalasThemeSpec[] get_themes () {
            return {
                { "clean-swiss", "Clean Swiss", "#ffffff", "#1d1d1f", "#0066cc", "simple" },
                { "obsidian-studio", "Obsidian Studio", "#121316", "#f2f4f8", "#58a6ff", "night" },
                { "technical-mono", "Technical Mono", "#f7f8fa", "#1f2328", "#2f6f4e", "serif" },
                { "warm-monograph", "Warm Monograph", "#faf6f0", "#2c241b", "#b04a2b", "beige" }
            };
        }

        public static BelfalasThemeSpec find_theme (string theme_id) {
            var themes = get_themes ();
            foreach (var t in themes) {
                if (t.id == theme_id) return t;
            }
            return themes[0];
        }

        public static string compute_sha256 (string content) {
            return GLib.Checksum.compute_for_string (GLib.ChecksumType.SHA256, content);
        }

        public static bool is_belfalas_installed () {
            if (GLib.Environment.find_program_in_path (BELFALAS_APP_ID) != null) {
                return true;
            }
            if (GLib.Environment.find_program_in_path ("belfalas") != null) {
                return true;
            }
            if (GLib.Environment.find_program_in_path ("flatpak") != null) {
                try {
                    string stdout_str = "";
                    string stderr_str = "";
                    int exit_status = 0;
                    Process.spawn_sync (
                        null,
                        { "flatpak", "info", BELFALAS_APP_ID },
                        null,
                        SpawnFlags.SEARCH_PATH,
                        null,
                        out stdout_str,
                        out stderr_str,
                        out exit_status
                    );
                    return exit_status == 0;
                } catch (SpawnError e) {
                    return false;
                }
            }
            return false;
        }

        public static string build_reproducible_export (
            string title,
            string notebook_content,
            string source_filename,
            string theme_id,
            BelfalasExportKind kind
        ) {
            var theme = find_theme (theme_id);
            string digest = compute_sha256 (notebook_content);
            string short_digest = digest.length >= 16 ? digest.substring (0, 16) : digest;
            string date_iso = new GLib.DateTime.now_utc ().format ("%Y-%m-%d");
            string safe_title = title.replace ("\"", "'").strip ();
            if (safe_title.length == 0) safe_title = "Scientific Presentation";

            var sb = new StringBuilder ();
            if (kind == BelfalasExportKind.SYMPOSIUM_POSTER) {
                sb.append ("---\n");
                sb.append_printf ("title: \"%s\"\n", safe_title);
                sb.append_printf ("date: \"%s\"\n", date_iso);
                sb.append ("format:\n");
                sb.append ("  typst:\n");
                sb.append ("    papersize: a0\n");
                sb.append ("    columns: 3\n");
                sb.append ("    margin:\n");
                sb.append ("      x: 2cm\n");
                sb.append ("      y: 2cm\n");
                sb.append_printf ("# belfalas-theme: %s\n", theme.id);
                sb.append_printf ("# imladris-source: %s\n", source_filename);
                sb.append_printf ("# imladris-source-sha256: %s\n", digest);
                sb.append ("---\n\n");
                sb.append (extract_body (notebook_content).strip ());
                sb.append ("\n\n---\n\n");
                sb.append_printf ("> **Reproducibility Provenance** — Generated from `%s` (SHA-256: `%s…`) on %s via Imladris × Belfalas (`%s`).\n",
                    source_filename, short_digest, date_iso, theme.display_name);
            } else {
                sb.append ("---\n");
                sb.append_printf ("title: \"%s\"\n", safe_title);
                sb.append_printf ("date: \"%s\"\n", date_iso);
                sb.append ("format:\n");
                sb.append ("  revealjs:\n");
                sb.append_printf ("    theme: %s\n", theme.quarto_theme);
                sb.append ("    slide-number: true\n");
                sb.append ("    chalkboard: false\n");
                sb.append ("    embed-resources: true\n");
                sb.append_printf ("# belfalas-theme: %s\n", theme.id);
                sb.append_printf ("# imladris-source: %s\n", source_filename);
                sb.append_printf ("# imladris-source-sha256: %s\n", digest);
                sb.append ("---\n\n");
                sb.append (convert_headings_to_slides (notebook_content));
                sb.append ("\n\n## Reproducibility Provenance\n\n");
                sb.append_printf ("- **Source Notebook:** `%s`\n", source_filename);
                sb.append_printf ("- **Source SHA-256:** `%s`\n", digest);
                sb.append_printf ("- **Theme Preset:** %s (`%s`)\n", theme.display_name, theme.id);
                sb.append_printf ("- **Exported:** %s (Imladris × Belfalas)\n", date_iso);
            }
            return sb.str;
        }

        private static string extract_body (string raw) {
            FrontmatterData? meta;
            string body;
            FrontmatterParser.split_frontmatter (raw, out meta, out body);
            if (body.length >= 3 && (uint8) body[0] == 0xEF && (uint8) body[1] == 0xBB && (uint8) body[2] == 0xBF) {
                body = body.substring (3);
            }
            return body.replace ("\r\n", "\n").replace ("\r", "\n");
        }

        private static string convert_headings_to_slides (string raw) {
            string body = extract_body (raw);
            string[] lines = body.split ("\n");
            var out_sb = new StringBuilder ();
            bool in_fence = false;
            bool first_slide_emitted = false;

            foreach (string line in lines) {
                string trimmed = line.strip ();
                if (trimmed.has_prefix ("```") || trimmed.has_prefix ("~~~")) {
                    in_fence = !in_fence;
                }
                if (!in_fence && (line.has_prefix ("# ") || line.has_prefix ("## "))) {
                    if (first_slide_emitted) {
                        out_sb.append ("\n---\n\n");
                    }
                    first_slide_emitted = true;
                }
                out_sb.append (line);
                out_sb.append ("\n");
            }
            return out_sb.str.strip ();
        }

        public static bool write_export_file (
            string dest_path,
            string title,
            string notebook_content,
            string source_filename,
            string theme_id,
            BelfalasExportKind kind,
            out string? error_message
        ) {
            error_message = null;
            try {
                string content = build_reproducible_export (title, notebook_content, source_filename, theme_id, kind);
                string tmp_path = dest_path + ".tmp";
                GLib.FileUtils.set_contents (tmp_path, content);
                if (GLib.FileUtils.rename (tmp_path, dest_path) != 0) {
                    GLib.FileUtils.unlink (tmp_path);
                    error_message = "Failed to finalize export file via atomic rename.";
                    return false;
                }
                return true;
            } catch (GLib.FileError e) {
                error_message = e.message;
                return false;
            }
        }

        public static bool open_in_belfalas (string file_path) {
            string? bin = GLib.Environment.find_program_in_path (BELFALAS_APP_ID);
            if (bin == null) bin = GLib.Environment.find_program_in_path ("belfalas");
            try {
                if (bin != null) {
                    new GLib.Subprocess.newv ({ bin, file_path }, GLib.SubprocessFlags.NONE);
                    return true;
                }
                if (GLib.Environment.find_program_in_path ("flatpak") != null) {
                    new GLib.Subprocess.newv ({ "flatpak", "run", BELFALAS_APP_ID, file_path }, GLib.SubprocessFlags.NONE);
                    return true;
                }
            } catch (GLib.Error e) {
                warning ("Failed to launch Belfalas: %s", e.message);
            }
            return false;
        }
    }
}
