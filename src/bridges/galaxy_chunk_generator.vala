// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

/**
 * Single Responsibility: Generates reproducible polyglot code chunks for Quarto and RMarkdown manuscripts.
 *
 * Architectural Position:
 * Core bridge utility class for code synthesis.
 * Downstream consumers: Imladris.GalaxyPanel, Imladris.GalaxyDataset, and unit tests.
 * Upstream dependencies: Imladris.GalaxyDataset and GLib.
 *
 * Concurrency Constraints:
 * Pure static methods with immutable parameters. Re-entrant and thread-safe.
 */

using GLib;

namespace Imladris {

    /**
     * Target computational language for Quarto executable code chunk generation.
     */
    public enum TargetLanguage {
        R_QUARTO,
        PYTHON_QUARTO
    }

    /**
     * Stateless generator for scientific provenance code blocks.
     */
    public class GalaxyChunkGenerator : GLib.Object {

        /**
         * Sanitizes raw dataset names into safe lowercase scripting variable identifiers.
         *
         * The algorithm strips file extensions, replaces non-alphanumeric characters with
         * underscores, collapses consecutive underscores, trims boundary underscores, and
         * ensures a 'df_' prefix.
         *
         * @param raw_name Untrusted file name string from remote Galaxy server.
         * @return Valid lowercase identifier starting with df_.
         */
        public static string sanitize_variable_name (string raw_name) {
            string cleaned = raw_name.strip ();

            // Strip file extension if present
            int last_dot = cleaned.last_index_of_char ('.');
            if (last_dot > 0 && last_dot > cleaned.last_index_of_char ('/')) {
                cleaned = cleaned.substring (0, last_dot);
            }

            var builder = new StringBuilder ();
            string lower_name = cleaned.down ();
            long len = lower_name.length;

            for (long i = 0; i < len; i++) {
                unichar c = lower_name.get_char (i);
                if (c.isalnum ()) {
                    builder.append_unichar (c);
                } else {
                    builder.append_c ('_');
                }
            }

            string token = builder.str;

            // Collapse multiple consecutive underscores
            while (token.contains ("__")) {
                token = token.replace ("__", "_");
            }

            // Trim leading underscores
            while (token.has_prefix ("_")) {
                token = token.substring (1);
            }

            // Trim trailing underscores
            while (token.has_suffix ("_")) {
                token = token.substring (0, token.length - 1);
            }

            if (token.length == 0) {
                return "df_dataset";
            }

            // Ensure the variable name starts with the df_ prefix
            if (!token.has_prefix ("df_")) {
                token = "df_" + token;
            }

            return token;
        }

        /**
         * Generates reproducible executable code chunk with scientific provenance header.
         *
         * @param ds Remote Galaxy dataset domain object.
         * @param server_url Base URL of remote Galaxy server instance.
         * @param history_name Human-readable parent history title.
         * @param lang Target computational language (R or Python).
         * @return Formatted Quarto code block string.
         */
        public static string generate_chunk (
            GalaxyDataset ds,
            string server_url,
            string history_name,
            TargetLanguage lang
        ) {
            string norm_url = server_url.strip ();
            while (norm_url.has_suffix ("/")) {
                norm_url = norm_url.substring (0, norm_url.length - 1);
            }

            string var_name = sanitize_variable_name (ds.name);
            string ext = ds.extension.down ().strip ();
            bool is_tsv = (ext == "tabular" || ext == "tsv");
            bool is_csv = (ext == "csv");

            if (lang == TargetLanguage.R_QUARTO) {
                return generate_r_quarto (ds, norm_url, history_name, var_name, is_tsv, is_csv);
            } else {
                return generate_python_quarto (ds, norm_url, history_name, var_name, is_tsv, is_csv);
            }
        }

        /**
         * Sanitizes a dataset ID or filename component to prevent path traversal and string literal injection.
         */
        private static string sanitize_path_component (string raw) {
            string cleaned = raw.replace ("..", "")
                                .replace ("/", "_")
                                .replace ("\\", "_")
                                .replace ("\"", "")
                                .replace ("'", "")
                                .replace ("\n", "")
                                .replace ("\r", "")
                                .strip ();
            return cleaned.length > 0 ? cleaned : "dataset";
        }

        private static string sanitize_id_suffix (int hid, string safe_id) {
            var sb = new StringBuilder ();
            long max_chars = long.min (safe_id.length, 8);
            for (long i = 0; i < max_chars; i++) {
                unichar c = safe_id.get_char (i);
                sb.append_unichar (c.isalnum () ? c : '_');
            }
            string id_part = sb.len > 0 ? sb.str : "ds";
            return @"$(hid)_$(id_part)";
        }

        private static string sanitize_extension (string raw_ext) {
            string cleaned = raw_ext.replace ("\n", "")
                                    .replace ("\r", "")
                                    .strip ();
            return cleaned.length > 0 ? cleaned : "dat";
        }

        private static string sanitize_download_url (GalaxyDataset ds, string safe_url, string safe_hist, string safe_id) {
            if (ds.download_url != null && ds.download_url.strip ().length > 0) {
                return ds.download_url.strip ()
                    .replace ("\"", "")
                    .replace ("\\", "")
                    .replace ("\n", "")
                    .replace ("\r", "");
            }
            return @"$(safe_url)/api/histories/$(safe_hist)/contents/$(safe_id)/display";
        }

        /**
         * Synthesizes an R Quarto chunk using httr2 and readr with standardized Arekyer provenance.
         */
        private static string generate_r_quarto (
            GalaxyDataset ds,
            string server_url,
            string history_name,
            string var_name,
            bool is_tsv,
            bool is_csv
        ) {
            var sb = new StringBuilder ();
            string safe_id = sanitize_path_component (ds.id);
            string safe_name = sanitize_path_component (ds.name);
            string safe_hist = sanitize_path_component (ds.history_id);
            string safe_hist_name = history_name.replace ("\n", " ").replace ("\r", " ").strip ();
            string safe_ext = sanitize_extension (ds.extension);
            string safe_url = server_url.replace ("\"", "").replace ("\\", "").replace ("\n", "").replace ("\r", "");
            string safe_dl_url = sanitize_download_url (ds, safe_url, safe_hist, safe_id);
            string suffix = sanitize_id_suffix (ds.hid, safe_id);

            sb.append_printf ("```{r arekyer-galaxy-%s, message=FALSE}\n", suffix);
            sb.append ("# AREKYER PROVENANCE RECORD\n");
            sb.append_printf ("# Server: %s\n", safe_url);
            if (safe_hist_name.length > 0) {
                sb.append_printf ("# History: %s\n", safe_hist_name);
            }
            sb.append_printf ("# History ID: %s\n", safe_hist);
            sb.append_printf ("# Dataset ID: %s (HID: %d | Format: %s)\n\n", safe_id, ds.hid, safe_ext);

            sb.append_printf ("galaxy_url <- \"%s\"\n", safe_dl_url);
            sb.append ("if (!nzchar(Sys.getenv(\"GALAXY_API_KEY\"))) stop(\"Set GALAXY_API_KEY in your environment or Imladris workbench.\")\n");
            sb.append ("req <- httr2::request(galaxy_url) |>\n");
            sb.append ("  httr2::req_headers(\"x-api-key\" = Sys.getenv(\"GALAXY_API_KEY\")) |>\n");
            sb.append ("  httr2::req_timeout(300)\n");
            sb.append ("dir.create(\"./data/galaxy\", recursive = TRUE, showWarnings = FALSE)\n");
            sb.append_printf ("dest_path <- file.path(\"./data/galaxy\", \"%s_%s\")\n", safe_id, safe_name);
            sb.append ("if (!file.exists(dest_path)) {\n");
            sb.append ("  part_path <- paste0(dest_path, \".part\")\n");
            sb.append ("  httr2::req_perform(req, path = part_path)\n");
            sb.append ("  file.rename(part_path, dest_path)\n");
            sb.append ("}\n");

            if (is_tsv || is_csv) {
                string reader = is_tsv ? "readr::read_tsv" : "readr::read_csv";
                sb.append_printf ("galaxy_df_%s <- %s(dest_path, show_col_types = FALSE)\n", suffix, reader);
            } else {
                // Large bioinformatics binary or non-tabular format (bam, vcf, fasta, h5ad)
                sb.append_printf ("galaxy_file_%s <- dest_path\n", suffix);
                sb.append_printf ("message(paste(\"Cached dataset file at:\", galaxy_file_%s))\n", suffix);
            }

            sb.append ("```\n");
            return sb.str;
        }

        /**
         * Synthesizes a Python Quarto chunk using requests and pandas with standardized Arekyer provenance.
         */
        private static string generate_python_quarto (
            GalaxyDataset ds,
            string server_url,
            string history_name,
            string var_name,
            bool is_tsv,
            bool is_csv
        ) {
            var sb = new StringBuilder ();
            string safe_id = sanitize_path_component (ds.id);
            string safe_name = sanitize_path_component (ds.name);
            string safe_hist = sanitize_path_component (ds.history_id);
            string safe_hist_name = history_name.replace ("\n", " ").replace ("\r", " ").strip ();
            string safe_ext = sanitize_extension (ds.extension);
            string safe_url = server_url.replace ("\"", "").replace ("\\", "").replace ("\n", "").replace ("\r", "");
            string safe_dl_url = sanitize_download_url (ds, safe_url, safe_hist, safe_id);
            string suffix = sanitize_id_suffix (ds.hid, safe_id);

            sb.append_printf ("```{python arekyer-galaxy-%s}\n", suffix);
            sb.append ("# AREKYER PROVENANCE RECORD\n");
            sb.append_printf ("# Server: %s\n", safe_url);
            if (safe_hist_name.length > 0) {
                sb.append_printf ("# History: %s\n", safe_hist_name);
            }
            sb.append_printf ("# History ID: %s\n", safe_hist);
            sb.append_printf ("# Dataset ID: %s (HID: %d | Format: %s)\n\n", safe_id, ds.hid, safe_ext);

            sb.append ("import os\n");
            sb.append ("import requests\n");
            if (is_tsv || is_csv) {
                sb.append ("import pandas as pd\n");
            }
            sb.append ("\n");

            sb.append_printf ("galaxy_url = \"%s\"\n", safe_dl_url);
            sb.append ("galaxy_key = os.environ.get(\"GALAXY_API_KEY\")\n");
            sb.append ("if not galaxy_key:\n");
            sb.append ("    raise RuntimeError(\"Set GALAXY_API_KEY in your environment or Imladris workbench.\")\n\n");

            sb.append ("cache_dir = os.path.join(\".\", \"data\", \"galaxy\")\n");
            sb.append ("os.makedirs(cache_dir, exist_ok=True)\n");
            sb.append_printf ("dest_path = os.path.join(cache_dir, \"%s_%s\")\n\n", safe_id, safe_name);
            sb.append ("if not os.path.exists(dest_path):\n");
            sb.append ("    part_path = dest_path + \".part\"\n");
            sb.append ("    with requests.get(galaxy_url, headers={\"x-api-key\": galaxy_key}, stream=True, timeout=300) as resp:\n");
            sb.append ("        resp.raise_for_status()\n");
            sb.append ("        with open(part_path, \"wb\") as f:\n");
            sb.append ("            for chunk in resp.iter_content(chunk_size=1048576):\n");
            sb.append ("                if chunk:\n");
            sb.append ("                    f.write(chunk)\n");
            sb.append ("    os.replace(part_path, dest_path)\n\n");

            if (is_tsv || is_csv) {
                if (is_tsv) {
                    sb.append_printf ("galaxy_df_%s = pd.read_csv(dest_path, sep=\"\\t\")\n", suffix);
                } else {
                    sb.append_printf ("galaxy_df_%s = pd.read_csv(dest_path)\n", suffix);
                }
                sb.append_printf ("galaxy_df_%s.head()\n", suffix);
            } else {
                sb.append_printf ("galaxy_file_%s = dest_path\n", suffix);
                sb.append_printf ("print(f\"Cached dataset file at: {dest_path}\")\n");
            }

            sb.append ("```\n");
            return sb.str;
        }
    }
}
