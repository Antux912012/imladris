// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

namespace Imladris.Core {

    public class FrontmatterData : GLib.Object {
        public string? title { owned get; set; default = null; }
        public string? author { owned get; set; default = null; }
        public string? date { owned get; set; default = null; }
        public string? bibliography { owned get; set; default = null; }
        public string? format_type { owned get; set; default = null; }
        public string? output { owned get; set; default = null; }
        public string? abstract_text { owned get; set; default = null; }

        public bool is_empty () {
            return title == null && author == null && date == null &&
                   bibliography == null && format_type == null &&
                   output == null && abstract_text == null;
        }

        public string to_html () {
            if (is_empty ()) {
                return "";
            }

            var builder = new StringBuilder ();
            builder.append ("<header class=\"document-frontmatter-card\">\n");

            if (title != null && title.strip () != "") {
                builder.append_printf ("  <h1 class=\"frontmatter-title\">%s</h1>\n", GLib.Markup.escape_text (title));
            }

            builder.append ("  <div class=\"frontmatter-meta-grid\">\n");

            if (author != null && author.strip () != "") {
                builder.append_printf (
                    "    <div class=\"frontmatter-meta-item\"><span class=\"frontmatter-label\">Author</span><span class=\"frontmatter-value\">%s</span></div>\n",
                    GLib.Markup.escape_text (author)
                );
            }

            if (date != null && date.strip () != "") {
                builder.append_printf (
                    "    <div class=\"frontmatter-meta-item\"><span class=\"frontmatter-label\">Date</span><span class=\"frontmatter-value\">%s</span></div>\n",
                    GLib.Markup.escape_text (date)
                );
            }

            if (bibliography != null && bibliography.strip () != "") {
                builder.append_printf (
                    "    <div class=\"frontmatter-meta-item\"><span class=\"frontmatter-label\">Bibliography</span><span class=\"frontmatter-value\"><code>%s</code></span></div>\n",
                    GLib.Markup.escape_text (bibliography)
                );
            }

            string? fmt = format_type ?? output;
            if (fmt != null && fmt.strip () != "") {
                builder.append_printf (
                    "    <div class=\"frontmatter-meta-item\"><span class=\"frontmatter-label\">Format</span><span class=\"frontmatter-badge\">%s</span></div>\n",
                    GLib.Markup.escape_text (fmt)
                );
            }

            builder.append ("  </div>\n");

            if (abstract_text != null && abstract_text.strip () != "") {
                builder.append_printf (
                    "  <div class=\"frontmatter-abstract\"><strong>Abstract:</strong> %s</div>\n",
                    GLib.Markup.escape_text (abstract_text)
                );
            }

            builder.append ("</header>\n");
            return builder.str;
        }
    }

    public class FrontmatterParser : GLib.Object {

        public static void split_frontmatter (string content, out FrontmatterData? data, out string markdown_body) {
            data = null;
            markdown_body = content;

            // Strip leading UTF-8 BOM and normalize CRLF cleanly
            string working = content;
            if (working.length >= 3 && (uint8) working[0] == 0xEF && (uint8) working[1] == 0xBB && (uint8) working[2] == 0xBF) {
                working = working.substring (3);
            }
            if (working.contains ("\r")) {
                working = working.replace ("\r\n", "\n").replace ("\r", "\n");
            }
            markdown_body = working;

            int first_delim = -1;
            int len = working.length;
            for (int i = 0; i < len; i++) {
                char c = working[i];
                if (c == ' ' || c == '\t' || c == '\n') continue;
                if (c == '-' && i + 2 < len && working[i + 1] == '-' && working[i + 2] == '-') {
                    first_delim = i;
                }
                break;
            }
            if (first_delim == -1) {
                return;
            }

            // Advance past the opening delimiter line
            int line_end = working.index_of_char ('\n', first_delim + 3);
            if (line_end == -1) {
                return;
            }
            int yaml_start = line_end + 1;

            // Scan line-by-line avoiding matches inside quoted strings or indented lines
            int yaml_end = -1;
            int body_start = -1;
            bool in_single_quote = false;
            bool in_double_quote = false;
            int pos = yaml_start;

            while (pos < len) {
                int nl = working.index_of_char ('\n', pos);
                int cur_end = (nl >= 0) ? nl : len;
                string line = working.substring (pos, cur_end - pos);

                // Only match closing delimiter at column 0 outside quotes
                if (!in_single_quote && !in_double_quote &&
                    line.length > 0 && line[0] != ' ' && line[0] != '\t') {
                    string trimmed = line.strip ();
                    if (trimmed == "---" || trimmed == "...") {
                        yaml_end = pos;
                        body_start = (nl >= 0) ? (nl + 1) : len;
                        break;
                    }
                }

                // Update quote state for this line
                bool escaped = false;
                for (int k = 0; k < line.length; k++) {
                    char ch = line[k];
                    if (in_double_quote) {
                        if (escaped) {
                            escaped = false;
                        } else if (ch == '\\') {
                            escaped = true;
                        } else if (ch == '"') {
                            in_double_quote = false;
                        }
                    } else if (in_single_quote) {
                        if (ch == '\'') {
                            if (k + 1 < line.length && line[k + 1] == '\'') {
                                k++; // escaped single quote ''
                            } else {
                                in_single_quote = false;
                            }
                        }
                    } else {
                        if (ch == '#') break; // YAML comment
                        if (ch == '"') in_double_quote = true;
                        else if (ch == '\'') in_single_quote = true;
                    }
                }

                if (nl < 0) break;
                pos = nl + 1;
            }

            if (yaml_end == -1 || body_start == -1) {
                return;
            }

            string yaml_block = working.substring (yaml_start, yaml_end - yaml_start);
            markdown_body = working.substring (body_start);
            data = parse_yaml_block (yaml_block);
        }

        private static FrontmatterData parse_yaml_block (string yaml) {
            var meta = new FrontmatterData ();
            string[] lines = yaml.split ("\n");

            foreach (var raw_line in lines) {
                string line = raw_line.strip ();
                if (line.has_prefix ("#") || line == "") {
                    continue;
                }

                int colon_idx = line.index_of (":");
                if (colon_idx == -1) {
                    continue;
                }

                string key = line.substring (0, colon_idx).strip ().down ();
                string val = clean_val (line.substring (colon_idx + 1).strip ());

                switch (key) {
                    case "title":
                        meta.title = val;
                        break;
                    case "author":
                        meta.author = val;
                        break;
                    case "date":
                        meta.date = val;
                        break;
                    case "bibliography":
                        meta.bibliography = val;
                        break;
                    case "format":
                        meta.format_type = val;
                        break;
                    case "output":
                        meta.output = val;
                        break;
                    case "abstract":
                        meta.abstract_text = val;
                        break;
                }
            }
            return meta;
        }

        private static string clean_val (string val) {
            string cleaned = val;
            if (cleaned.length >= 2 &&
                ((cleaned.has_prefix ("\"") && cleaned.has_suffix ("\"")) ||
                 (cleaned.has_prefix ("'") && cleaned.has_suffix ("'")))) {
                cleaned = cleaned.substring (1, cleaned.length - 2);
            }
            return cleaned.strip ();
        }
    }
}
