// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using GtkSource;
using Gee;
using Imladris.Services;

namespace Imladris.Editor {

    public class SqlCompletionProposal : GLib.Object, GtkSource.CompletionProposal {
        public string label_text { get; set; default = ""; }
        public string insert_text { get; set; default = ""; }
        public string kind_tag { get; set; default = "SQL"; }
        public string detail_text { get; set; default = ""; }

        public SqlCompletionProposal (string label_text, string insert_text, string kind_tag, string detail_text = "") {
            this.label_text = label_text;
            this.insert_text = insert_text;
            this.kind_tag = kind_tag;
            this.detail_text = detail_text;
        }
    }

    /**
     * Context-aware SQL CompletionProvider for GtkSourceView 5.
     * Supports SQL keywords, DuckDB/Biostatistics functions, table/view names,
     * and alias-resolved column completion (e.g. "SELECT a.USUBJID FROM adsl a").
     */
    public class SqlCompletionProvider : GLib.Object, GtkSource.CompletionProvider {
        private Gee.ArrayList<DbTableSchema> cached_tables = new Gee.ArrayList<DbTableSchema> ();
        private static GLib.Regex? alias_rx = null;

        private const string[] SQL_KEYWORDS = {
            "SELECT", "FROM", "WHERE", "JOIN", "LEFT JOIN", "INNER JOIN", "RIGHT JOIN",
            "ON", "GROUP BY", "ORDER BY", "HAVING", "LIMIT", "OFFSET", "DISTINCT",
            "AS", "AND", "OR", "NOT", "IN", "IS NULL", "IS NOT NULL", "BETWEEN",
            "WITH", "UNION ALL", "CASE", "WHEN", "THEN", "ELSE", "END", "QUALIFY",
            "OVER", "PARTITION BY", "WINDOW", "ATTACH", "DESCRIBE", "PRAGMA"
        };

        private const string[] SQL_FUNCTIONS = {
            "COUNT(*)", "COUNT(DISTINCT )", "SUM()", "AVG()", "MIN()", "MAX()",
            "MEDIAN()", "QUANTILE_CONT()", "STDDEV_SAMP()", "CORR()",
            "ROW_NUMBER() OVER (PARTITION BY  ORDER BY )", "LAG()", "LEAD()",
            "COALESCE()", "NULLIF()", "FILTER (WHERE )",
            "read_parquet('')", "read_csv_auto('')", "read_csv('', comment='#')"
        };

        public void set_schema (Gee.ArrayList<DbTableSchema> tables) {
            cached_tables = tables;
        }

        public string? get_title () {
            return "SQL & Schema";
        }

        public int get_priority (GtkSource.CompletionContext context) {
            return 35;
        }

        public bool is_trigger (Gtk.TextIter iter, unichar ch) {
            return (ch == '.' || ch == ' ' || ch == '_');
        }

        public void display (GtkSource.CompletionContext context, GtkSource.CompletionProposal proposal, GtkSource.CompletionCell cell) {
            var p = proposal as SqlCompletionProposal;
            if (p == null) return;
            switch (cell.get_column ()) {
                case GtkSource.CompletionColumn.ICON:
                    cell.set_icon_name (p.kind_tag == "TABLE" ? "drive-harddisk-symbolic" : (p.kind_tag == "COL" ? "view-list-symbolic" : "accessories-text-editor-symbolic"));
                    break;
                case GtkSource.CompletionColumn.TYPED_TEXT:
                    cell.set_text (p.label_text);
                    break;
                case GtkSource.CompletionColumn.COMMENT:
                    cell.set_text (p.detail_text.length > 0 ? p.detail_text : p.kind_tag);
                    break;
                default:
                    break;
            }
        }

        public void refilter (GtkSource.CompletionContext context, GLib.ListModel model) {
        }

        public void activate (GtkSource.CompletionContext context, GtkSource.CompletionProposal proposal) {
            var p = proposal as SqlCompletionProposal;
            if (p == null) return;
            Gtk.TextIter begin_iter, end_iter;
            if (!context.get_bounds (out begin_iter, out end_iter)) return;
            var buffer = context.get_buffer ();
            if (buffer == null) return;
            buffer.begin_user_action ();
            buffer.delete (ref begin_iter, ref end_iter);
            buffer.insert (ref begin_iter, p.insert_text, -1);
            buffer.end_user_action ();
        }

        public async GLib.ListModel populate_async (GtkSource.CompletionContext context, Cancellable? cancellable) throws GLib.Error {
            var store = new GLib.ListStore (typeof (SqlCompletionProposal));
            Gtk.TextIter begin_iter, end_iter;
            if (!context.get_bounds (out begin_iter, out end_iter)) return store;

            var buffer = context.get_buffer ();
            if (buffer == null) return store;
            Gtk.TextIter doc_start;
            buffer.get_start_iter (out doc_start);
            string full_before = buffer.get_text (doc_start, end_iter, false);
            string typed = buffer.get_text (begin_iter, end_iter, false).strip ();
            string typed_low = typed.down ();

            Gtk.TextIter line_start = end_iter;
            line_start.set_line_offset (0);
            string line_prefix = buffer.get_text (line_start, end_iter, false);

            // 1. Check alias.column completion (e.g., "a.USUB" or "adsl.")
            int dot_idx = line_prefix.last_index_of (".");
            if (dot_idx > 0) {
                string before_dot = extract_prev_token (line_prefix, dot_idx);
                string after_dot = line_prefix.substring (dot_idx + 1).strip ().down ();
                if (!after_dot.contains (" ")) {
                    var aliases = extract_table_aliases (full_before);
                    string target_table = aliases.has_key (before_dot.down ()) ? aliases.get (before_dot.down ()) : before_dot;
                    foreach (var tbl in cached_tables) {
                        if (tbl.name.down () == target_table.down ()) {
                            foreach (var col in tbl.columns) {
                                if (after_dot.length == 0 || col.name.down ().contains (after_dot)) {
                                    string detail = col.data_type + (col.bio_badge.length > 0 ? " [" + col.bio_badge + "]" : "");
                                    store.append (new SqlCompletionProposal (col.name, col.name, "COL", detail));
                                }
                            }
                            return store;
                        }
                    }
                }
            }

            // 2. Check FROM / JOIN context -> prioritize table names
            string upper_line = line_prefix.up ();
            bool expect_table = upper_line.contains ("FROM ") || upper_line.contains ("JOIN ") ||
                                upper_line.contains ("INTO ") || upper_line.contains ("DESCRIBE ");
            if (expect_table) {
                foreach (var tbl in cached_tables) {
                    if (typed_low.length == 0 || tbl.name.down ().contains (typed_low)) {
                        store.append (new SqlCompletionProposal (tbl.name, tbl.name, "TABLE", tbl.table_type));
                    }
                }
            }

            // 3. Suggest columns from all cached tables
            foreach (var tbl in cached_tables) {
                foreach (var col in tbl.columns) {
                    if (typed_low.length > 0 && col.name.down ().contains (typed_low)) {
                        store.append (new SqlCompletionProposal (col.name, col.name, "COL", "%s.%s (%s)".printf (tbl.name, col.name, col.data_type)));
                    }
                }
            }

            // 4. Suggest tables if not already added
            if (!expect_table) {
                foreach (var tbl in cached_tables) {
                    if (typed_low.length == 0 || tbl.name.down ().contains (typed_low)) {
                        store.append (new SqlCompletionProposal (tbl.name, tbl.name, "TABLE", tbl.table_type));
                    }
                }
            }

            // 5. SQL Keywords & DuckDB/Biostats Functions
            foreach (string kw in SQL_KEYWORDS) {
                if (typed_low.length == 0 || kw.down ().has_prefix (typed_low)) {
                    store.append (new SqlCompletionProposal (kw, kw, "KW", "SQL Keyword"));
                }
            }
            foreach (string fn in SQL_FUNCTIONS) {
                if (typed_low.length == 0 || fn.down ().contains (typed_low)) {
                    store.append (new SqlCompletionProposal (fn, fn, "FN", "Function"));
                }
            }

            return store;
        }

        private static string extract_prev_token (string text, int end_idx) {
            int i = end_idx - 1;
            while (i >= 0 && (text[i].isalnum () || text[i] == '_')) {
                i--;
            }
            return text.substring (i + 1, end_idx - (i + 1));
        }

        private static Gee.HashMap<string, string> extract_table_aliases (string sql) {
            var map = new Gee.HashMap<string, string> ();
            try {
                if (alias_rx == null) {
                    alias_rx = new GLib.Regex ("(?i)\\b(?:FROM|JOIN)\\s+([A-Za-z_][A-Za-z0-9_]*)(?:\\s+(?:AS\\s+)?([A-Za-z_][A-Za-z0-9_]*))?");
                }
                GLib.MatchInfo mi;
                if (alias_rx.match (sql, 0, out mi)) {
                    do {
                        string tbl = mi.fetch (1) ?? "";
                        string al = mi.fetch (2) ?? "";
                        if (tbl.length > 0 && al.length > 0) {
                            string al_up = al.up ();
                            if (al_up != "WHERE" && al_up != "ON" && al_up != "JOIN" && al_up != "LEFT" &&
                                al_up != "INNER" && al_up != "GROUP" && al_up != "ORDER" && al_up != "LIMIT") {
                                map.set (al.down (), tbl);
                            }
                        }
                    } while (mi.next ());
                }
            } catch (GLib.RegexError e) {}
            return map;
        }
    }
}
