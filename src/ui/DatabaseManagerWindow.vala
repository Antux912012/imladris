// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using Adw;
using GtkSource;
using Gee;
using Imladris.Core;
using Imladris.Services;
using Imladris.Editor;

namespace Imladris.UI {

    private class DbResultRowItem : GLib.Object {
        public string[] values { get; set; default = {}; }
        public DbResultRowItem (string[] values) {
            this.values = values;
        }
    }

    /**
     * Dedicated Database Management Window for Bioinformatics, Clinical Data Science,
     * and Computational Biostatistics with Schema Browser, SQL Autocompletion,
     * Read-Only / Air-Gapped / PHI Guards, and Quarto Chunk Injection.
     */
    public class DatabaseManagerWindow : Adw.Window {
        public signal void insert_chunk_requested (string chunk_text);

        private DatabaseService db_service;
        private SqlCompletionProvider sql_completion;
        private Gtk.DropDown profile_dropdown;
        private Gtk.StringList profile_names;
        private Gtk.CheckButton read_only_check;
        private Gtk.ListBox schema_list;
        private GtkSource.View sql_view;
        private GtkSource.Buffer sql_buffer;
        private Gtk.ColumnView results_view;
        private GLib.ListStore results_store;
        private Gtk.Label status_label;
        private Gtk.Button run_btn;
        private Cancellable? query_cancellable = null;

        public DatabaseManagerWindow (Gtk.Window? parent = null) {
            Object (
                title: "Database Manager",
                default_width: 1120,
                default_height: 720
            );
            if (parent != null) {
                this.transient_for = parent;
            }
            db_service = DatabaseService.get_default ();
            sql_completion = new SqlCompletionProvider ();
            build_ui ();
            this.close_request.connect (() => {
                if (query_cancellable != null) {
                    query_cancellable.cancel ();
                    query_cancellable = null;
                }
                return false;
            });
            refresh_profiles_dropdown (0);
            refresh_active_schema.begin ();
        }

        private void build_ui () {
            var toolbar_view = new Adw.ToolbarView ();
            var header = new Adw.HeaderBar () {
                title_widget = new Adw.WindowTitle ("Database Manager", "SQLite • DuckDB • PostgreSQL • MySQL (UCSC / Ensembl)")
            };

            var open_file_btn = new Gtk.Button.with_label ("Open File…") {
                tooltip_text = "Open SQLite (.db/.sqlite), DuckDB (.duckdb), or Parquet/CSV"
            };
            open_file_btn.clicked.connect (on_open_file_clicked);
            header.pack_start (open_file_btn);

            var new_remote_btn = new Gtk.Button.with_label ("New Remote…") {
                tooltip_text = "Connect to PostgreSQL / OMOP CDM or MySQL / MariaDB"
            };
            new_remote_btn.clicked.connect (on_new_remote_clicked);
            header.pack_start (new_remote_btn);

            var qual_btn = new Gtk.Button.with_label ("Attach Qual DB") {
                tooltip_text = "Inspect .imladris-qual.db (read-only ALCOA+ sidecar)"
            };
            qual_btn.clicked.connect (on_attach_qual_clicked);
            header.pack_end (qual_btn);

            toolbar_view.add_top_bar (header);

            var split = new Gtk.Paned (Gtk.Orientation.HORIZONTAL) {
                position = 310,
                wide_handle = true
            };

            // === Left Sidebar: Connection & Schema Browser ===
            var sidebar_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8) {
                margin_top = 8, margin_bottom = 8, margin_start = 8, margin_end = 8
            };

            profile_names = new Gtk.StringList (null);
            profile_dropdown = new Gtk.DropDown (profile_names, null) {
                hexpand = true
            };
            profile_dropdown.notify["selected"].connect (() => {
                var prof = get_active_profile ();
                if (prof != null) {
                    read_only_check.active = prof.read_only;
                    refresh_active_schema.begin ();
                }
            });
            sidebar_box.append (profile_dropdown);

            var conn_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            read_only_check = new Gtk.CheckButton.with_label ("Read-Only Lock") {
                active = true,
                hexpand = true
            };
            read_only_check.toggled.connect (() => {
                var prof = get_active_profile ();
                if (prof != null) prof.read_only = read_only_check.active;
            });
            conn_bar.append (read_only_check);

            var refresh_schema_btn = new Gtk.Button.from_icon_name ("view-refresh-symbolic") {
                tooltip_text = "Introspect Schema"
            };
            refresh_schema_btn.clicked.connect (() => refresh_active_schema.begin ());
            conn_bar.append (refresh_schema_btn);
            sidebar_box.append (conn_bar);

            var schema_scroll = new Gtk.ScrolledWindow () {
                vexpand = true,
                hscrollbar_policy = Gtk.PolicyType.NEVER
            };
            schema_list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.NONE,
                css_classes = { "boxed-list" }
            };
            schema_scroll.child = schema_list;
            sidebar_box.append (schema_scroll);

            split.start_child = sidebar_box;

            // === Right Pane: SQL Editor (with Autocompletion) + Results Grid ===
            var right_paned = new Gtk.Paned (Gtk.Orientation.VERTICAL) {
                position = 280,
                wide_handle = true
            };

            var editor_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) {
                margin_top = 8, margin_bottom = 4, margin_start = 8, margin_end = 8
            };

            var action_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            run_btn = new Gtk.Button.with_label ("Run Query") {
                css_classes = { "suggested-action" },
                tooltip_text = "Execute SQL (Ctrl+Return)"
            };
            run_btn.clicked.connect (() => run_current_query.begin ());
            action_bar.append (run_btn);

            var snippet_menu = new GLib.Menu ();
            snippet_menu.append ("DuckDB: Query Parquet File", "db.snip-parquet");
            snippet_menu.append ("DuckDB: Attach .imladris-qual.db", "db.snip-qual");
            snippet_menu.append ("Bioinformatics: Genomic Interval Overlap", "db.snip-interval");
            snippet_menu.append ("Clinical: CDISC ADTTE Survival Cohort", "db.snip-adtte");

            var snippet_btn = new Gtk.MenuButton () {
                label = "Snippets",
                menu_model = snippet_menu
            };
            action_bar.append (snippet_btn);

            var spacer = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) { hexpand = true };
            action_bar.append (spacer);

            var btn_ins_sql = new Gtk.Button.with_label ("+ {sql} Chunk") {
                tooltip_text = "Insert Quarto {sql} chunk into active document"
            };
            btn_ins_sql.clicked.connect (() => emit_chunk ("sql"));
            action_bar.append (btn_ins_sql);

            var btn_ins_r = new Gtk.Button.with_label ("+ R Chunk") {
                tooltip_text = "Insert R DBI chunk into active document"
            };
            btn_ins_r.clicked.connect (() => emit_chunk ("r"));
            action_bar.append (btn_ins_r);

            var btn_ins_py = new Gtk.Button.with_label ("+ Py Chunk") {
                tooltip_text = "Insert Python DuckDB/SQLite chunk into active document"
            };
            btn_ins_py.clicked.connect (() => emit_chunk ("python"));
            action_bar.append (btn_ins_py);

            editor_box.append (action_bar);

            sql_buffer = new GtkSource.Buffer (null);
            var lang = GtkSource.LanguageManager.get_default ().get_language ("sql");
            if (lang != null) sql_buffer.language = lang;
            sql_buffer.text = "-- Ctrl+Space for schema-aware SQL autocompletion\nSELECT 1 AS status;\n";

            sql_view = new GtkSource.View.with_buffer (sql_buffer) {
                show_line_numbers = true,
                highlight_current_line = true,
                monospace = true,
                tab_width = 2,
                insert_spaces_instead_of_tabs = true,
                vexpand = true,
                hexpand = true
            };
            sql_view.get_completion ().add_provider (sql_completion);

            var key_ctrl = new Gtk.EventControllerKey ();
            key_ctrl.key_pressed.connect ((keyval, keycode, state) => {
                if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 &&
                    (keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter)) {
                    run_current_query.begin ();
                    return true;
                }
                return false;
            });
            sql_view.add_controller (key_ctrl);

            var sql_scroll = new Gtk.ScrolledWindow () { vexpand = true };
            sql_scroll.child = sql_view;
            editor_box.append (sql_scroll);
            right_paned.start_child = editor_box;

            // Bottom: Results ColumnView + Status Bar
            var res_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 4) {
                margin_top = 4, margin_bottom = 8, margin_start = 8, margin_end = 8
            };
            results_store = new GLib.ListStore (typeof (DbResultRowItem));
            var sel_model = new Gtk.NoSelection (results_store);
            results_view = new Gtk.ColumnView (sel_model) {
                show_column_separators = true,
                show_row_separators = true,
                vexpand = true
            };
            var res_scroll = new Gtk.ScrolledWindow () { vexpand = true };
            res_scroll.child = results_view;
            res_box.append (res_scroll);

            status_label = new Gtk.Label ("Ready • Ctrl+Return to run SQL") {
                xalign = 0,
                css_classes = { "caption", "dim-label" }
            };
            res_box.append (status_label);
            right_paned.end_child = res_box;

            split.end_child = right_paned;
            toolbar_view.content = split;
            this.content = toolbar_view;

            setup_snippet_actions ();
        }

        private void setup_snippet_actions () {
            var ag = new GLib.SimpleActionGroup ();
            add_snippet_action (ag, "snip-parquet", "SELECT * FROM read_parquet('data.parquet') LIMIT 100;\n");
            add_snippet_action (ag, "snip-qual", "ATTACH '.imladris-qual.db' AS qual (TYPE SQLITE, READ_ONLY);\nSELECT code_id, COUNT(*) AS n_spans FROM qual.spans GROUP BY code_id ORDER BY n_spans DESC;\n");
            add_snippet_action (ag, "snip-interval", "SELECT a.gene_id, a.chrom, a.start, a.end, b.rsid\nFROM genes a\nJOIN variants b ON a.chrom = b.chrom AND a.start <= b.end AND a.end >= b.start\nLIMIT 100;\n");
            add_snippet_action (ag, "snip-adtte", "SELECT a.USUBJID, a.ARM, t.AVAL, (1 - t.CNSR) AS EVENT\nFROM adsl a\nJOIN adtte t ON a.USUBJID = t.USUBJID\nLIMIT 100;\n");
            this.insert_action_group ("db", ag);
        }

        private void add_snippet_action (GLib.SimpleActionGroup ag, string name, string sql_text) {
            var act = new GLib.SimpleAction (name, null);
            act.activate.connect (() => {
                sql_buffer.text = sql_text;
            });
            ag.add_action (act);
        }

        private DbConnectionProfile? get_active_profile () {
            uint idx = profile_dropdown.selected;
            if (idx < db_service.profiles.size) {
                return db_service.profiles[(int) idx];
            }
            return null;
        }

        private void refresh_profiles_dropdown (uint select_idx) {
            while (profile_names.get_n_items () > 0) {
                profile_names.remove (0);
            }
            foreach (var p in db_service.profiles) {
                profile_names.append (p.name);
            }
            if (select_idx < profile_names.get_n_items ()) {
                profile_dropdown.selected = select_idx;
            }
        }

        private async void refresh_active_schema () {
            var prof = get_active_profile ();
            if (prof == null) return;
            status_label.label = "Introspecting schema for %s…".printf (prof.name);
            try {
                var tables = yield db_service.introspect_schema_async (prof);
                sql_completion.set_schema (tables);
                populate_schema_tree (tables);
                status_label.label = "%s • %d tables/views cached".printf (prof.name, tables.size);
            } catch (GLib.Error e) {
                populate_schema_tree (new Gee.ArrayList<DbTableSchema> ());
                status_label.label = "Schema note: %s".printf (e.message);
            }
        }

        private void populate_schema_tree (Gee.ArrayList<DbTableSchema> tables) {
            var child = schema_list.get_first_child ();
            while (child != null) {
                var next = child.get_next_sibling ();
                schema_list.remove (child);
                child = next;
            }
            foreach (var tbl in tables) {
                var exp = new Adw.ExpanderRow () {
                    title = tbl.name,
                    subtitle = "%s • %d cols".printf (tbl.table_type, tbl.columns.size)
                };
                var prev_btn = new Gtk.Button.from_icon_name ("media-playback-start-symbolic") {
                    valign = Gtk.Align.CENTER,
                    tooltip_text = "Preview top 100 rows"
                };
                string tname = tbl.name;
                prev_btn.clicked.connect (() => {
                    sql_buffer.text = "SELECT * FROM \"%s\" LIMIT 100;\n".printf (tname.replace ("\"", "\"\""));
                    run_current_query.begin ();
                });
                exp.add_suffix (prev_btn);

                foreach (var col in tbl.columns) {
                    string flags = col.is_pk ? "PK" : (col.nullable ? "NULL" : "NOT NULL");
                    if (col.bio_badge.length > 0) flags += " • " + col.bio_badge;
                    var col_row = new Adw.ActionRow () {
                        title = col.name,
                        subtitle = "%s (%s)".printf (col.data_type, flags)
                    };
                    exp.add_row (col_row);
                }
                schema_list.append (exp);
            }
        }

        private async void run_current_query () {
            var prof = get_active_profile ();
            if (prof == null) return;
            if (query_cancellable != null) query_cancellable.cancel ();
            var my_cancellable = new Cancellable ();
            query_cancellable = my_cancellable;

            run_btn.sensitive = false;
            status_label.label = "Running query on %s…".printf (prof.name);
            try {
                var res = yield db_service.execute_query_async (prof, sql_buffer.text, true, my_cancellable);
                if (query_cancellable == my_cancellable) {
                    render_results (res);
                    status_label.label = "%d rows (%d cols) in %lld ms%s".printf (
                        res.total_rows, res.columns.length, res.elapsed_ms,
                        res.truncated ? " (truncated at 1000)" : ""
                    );
                }
            } catch (GLib.Error e) {
                if (query_cancellable == my_cancellable) {
                    status_label.label = "Query error: %s".printf (e.message);
                }
            } finally {
                if (query_cancellable == my_cancellable) {
                    run_btn.sensitive = true;
                }
            }
        }

        private void render_results (DbQueryResult res) {
            var cols = results_view.get_columns ();
            while (cols.get_n_items () > 0) {
                var col = cols.get_item (0) as Gtk.ColumnViewColumn;
                if (col != null) results_view.remove_column (col);
            }
            results_store.remove_all ();

            for (int c = 0; c < res.columns.length; c++) {
                int col_idx = c;
                var factory = new Gtk.SignalListItemFactory ();
                factory.setup.connect ((obj) => {
                    var li = obj as Gtk.ListItem;
                    if (li != null) {
                        li.child = new Gtk.Label ("") { xalign = 0.0f, selectable = true, ellipsize = Pango.EllipsizeMode.END };
                    }
                });
                factory.bind.connect ((obj) => {
                    var li = obj as Gtk.ListItem;
                    var item = li != null ? li.item as DbResultRowItem : null;
                    var lbl = li != null ? li.child as Gtk.Label : null;
                    if (item != null && lbl != null) {
                        lbl.label = (col_idx < item.values.length) ? item.values[col_idx] : "";
                    }
                });
                var cv_col = new Gtk.ColumnViewColumn (res.columns[c], factory) {
                    resizable = true,
                    fixed_width = 140
                };
                results_view.append_column (cv_col);
            }

            foreach (var r in res.rows) {
                results_store.append (new DbResultRowItem (r.values));
            }
        }

        private void emit_chunk (string lang) {
            var prof = get_active_profile ();
            if (prof == null) return;
            string sql = sql_buffer.text;
            string chunk = (lang == "sql") ? DatabaseService.build_quarto_sql_chunk (prof, sql)
                : (lang == "r" ? DatabaseService.build_r_dbi_chunk (prof, sql) : DatabaseService.build_python_db_chunk (prof, sql));
            insert_chunk_requested (chunk);
        }

        private void on_open_file_clicked () {
            var dialog = new Gtk.FileDialog () { title = "Open Database or Parquet/CSV File" };
            dialog.open.begin (this, null, (obj, res) => {
                try {
                    var file = dialog.open.end (res);
                    string? path = file != null ? file.get_path () : null;
                    if (path == null) return;
                    string low = path.down ();
                    if (low.has_suffix (".parquet") || low.has_suffix (".csv") || low.has_suffix (".tsv") || low.has_suffix (".tsv.gz")) {
                        sql_buffer.text = "SELECT * FROM '%s' LIMIT 100;\n".printf (path.replace ("'", "''"));
                        int duckdb_idx = -1;
                        for (int i = 0; i < db_service.profiles.size; i++) {
                            if (db_service.profiles[i].id == "duckdb-workspace") {
                                duckdb_idx = i;
                                break;
                            }
                        }
                        if (duckdb_idx >= 0) {
                            profile_dropdown.selected = (uint) duckdb_idx;
                        } else {
                            status_label.label = "DuckDB workspace profile ('duckdb-workspace') not found.";
                            return;
                        }
                        run_current_query.begin ();
                    } else {
                        var eng = (low.has_suffix (".duckdb") || low.has_suffix (".ddb")) ? DbEngineType.DUCKDB : DbEngineType.SQLITE;
                        var prof = db_service.add_file_connection (path, eng, true);
                        int p_idx = db_service.profiles.index_of (prof);
                        refresh_profiles_dropdown ((uint) (p_idx >= 0 ? p_idx : 0));
                    }
                } catch (GLib.Error e) {}
            });
        }

        private void on_attach_qual_clicked () {
            string path = GLib.Path.build_filename (Environment.get_current_dir (), ".imladris-qual.db");
            if (!GLib.FileUtils.test (path, GLib.FileTest.IS_REGULAR)) {
                path = GLib.Path.build_filename (Environment.get_home_dir (), ".imladris-qual.db");
            }
            if (!GLib.FileUtils.test (path, GLib.FileTest.IS_REGULAR)) {
                status_label.label = "No .imladris-qual.db found in workspace or home directory.";
                return;
            }
            var prof = db_service.add_file_connection (path, DbEngineType.SQLITE, true);
            int p_idx = db_service.profiles.index_of (prof);
            refresh_profiles_dropdown ((uint) (p_idx >= 0 ? p_idx : 0));
        }

        private void on_new_remote_clicked () {
            var dlg = new Adw.AlertDialog ("New Remote Database Connection", "Configure PostgreSQL or MySQL/MariaDB (read-only by default).");
            var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);
            var engine_dd = new Gtk.DropDown.from_strings ({ "PostgreSQL", "MySQL / MariaDB" });
            var host_e = new Gtk.Entry () { placeholder_text = "Host (e.g. localhost)" };
            var port_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            port_row.append (new Gtk.Label ("Port:") { xalign = 0 });
            var port_spin = new Gtk.SpinButton.with_range (1, 65535, 1) {
                value = 5432,
                numeric = true,
                hexpand = true
            };
            port_row.append (port_spin);
            engine_dd.notify["selected"].connect (() => {
                port_spin.value = (engine_dd.selected == 0) ? 5432 : 3306;
            });
            var db_e = new Gtk.Entry () { placeholder_text = "Database name" };
            var user_e = new Gtk.Entry () { placeholder_text = "Username" };
            var ssl_check = new Gtk.CheckButton.with_label ("Require SSL / TLS") {
                active = true
            };
            box.append (engine_dd);
            box.append (host_e);
            box.append (port_row);
            box.append (db_e);
            box.append (user_e);
            box.append (ssl_check);
            dlg.extra_child = box;
            dlg.add_response ("cancel", "Cancel");
            dlg.add_response ("add", "Connect");
            dlg.set_response_appearance ("add", Adw.ResponseAppearance.SUGGESTED);
            dlg.response.connect ((resp) => {
                if (resp == "add") {
                    var eng = (engine_dd.selected == 0) ? DbEngineType.POSTGRESQL : DbEngineType.MYSQL;
                    string h = host_e.text.strip ();
                    string d = db_e.text.strip ();
                    string u = user_e.text.strip ();
                    int port = (int) port_spin.value;
                    if (h.length == 0 || d.length == 0 || port < 1 || port > 65535) {
                        status_label.label = "Invalid remote connection: host, database name, and port (1–65535) are required.";
                        return;
                    }
                    var prof = new DbConnectionProfile ("remote-" + GLib.Uuid.string_random ().substring (0, 8), "%s (%s)".printf (d, h), eng);
                    prof.host = h;
                    prof.port = port;
                    prof.database = d;
                    prof.username = u;
                    prof.ssl_enabled = ssl_check.active;
                    prof.read_only = true;
                    db_service.profiles.add (prof);
                    refresh_profiles_dropdown ((uint) (db_service.profiles.size - 1));
                }
            });
            dlg.present (this);
        }
    }
}
