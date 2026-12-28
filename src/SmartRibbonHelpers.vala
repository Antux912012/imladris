// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

namespace Imladris {

    public delegate void StringInsertCallback (string text_to_insert);

    public class SmartRibbonHelpers : Object {

        private static Adw.Clamp clamp_popover_content (Gtk.Widget child) {
            return new Adw.Clamp () {
                maximum_size = 300,
                tightening_threshold = 240,
                child = child
            };
        }

        /**
         * 1. Table Builder Helper with M x N grid and GFM alignment options
         */
        public static Gtk.Popover create_table_builder_popover (owned TableInsertCallback cb) {
            return PopoverFactory.create_table_picker_popover ((owned) cb);
        }

        /**
         * 2. Code Chunk Inserter with language selector
         */
        public static Gtk.Popover create_code_chunk_popover (owned StringInsertCallback cb) {
            var popover = new Gtk.Popover ();
            var vbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) {
                margin_top = 8,
                margin_bottom = 8,
                margin_start = 8,
                margin_end = 8
            };

            var title_lbl = new Gtk.Label ("Insert Code Chunk / Fenced Block");
            title_lbl.add_css_class ("heading");
            vbox.append (title_lbl);

            string[] langs = { "r", "python", "julia", "bash", "sql", "typescript", "json", "yaml" };
            var grid = new Gtk.Grid () { row_spacing = 4, column_spacing = 6 };
            int row = 0;
            int col = 0;
            foreach (string l in langs) {
                string lang = l;
                var btn = new Gtk.Button.with_label (lang.up ());
                btn.clicked.connect (() => {
                    popover.popdown ();
                    bool is_exec = (lang == "r" || lang == "python" || lang == "julia" || lang == "bash" || lang == "sql");
                    string snippet = is_exec
                        ? @"\n```{$lang}\n#| echo: true\n\n```\n"
                        : @"\n```$lang\n\n```\n";
                    cb (snippet);
                });
                grid.attach (btn, col, row, 1, 1);
                col++;
                if (col >= 4) {
                    col = 0;
                    row++;
                }
            }
            vbox.append (grid);
            popover.set_child (clamp_popover_content (vbox));
            return popover;
        }

        /**
         * 3. Citations & Bibliography Helper
         */
        public static Gtk.Popover create_citation_popover (owned StringInsertCallback cb) {
            var popover = new Gtk.Popover ();
            var vbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) {
                margin_top = 8,
                margin_bottom = 8,
                margin_start = 8,
                margin_end = 8
            };

            vbox.append (new Gtk.Label ("Insert Citation (@key)") {
                css_classes = { "heading" }
            });

            var zotero_btn = new Gtk.Button () {
                child = new Adw.ButtonContent () {
                    icon_name = "accessories-dictionary-symbolic",
                    label = "Pick in Zotero (Ctrl+Shift+I)"
                }
            };
            zotero_btn.clicked.connect (() => {
                popover.popdown ();
                var zotero = Services.ZoteroService.get_default ();
                zotero.open_native_citation_picker_async.begin ((obj, res) => {
                    string? cite = zotero.open_native_citation_picker_async.end (res);
                    if (cite != null && cite.length > 0) {
                        cb (cite + " ");
                    }
                });
            });
            vbox.append (zotero_btn);

            var entry = new Gtk.Entry () {
                placeholder_text = "e.g. knuth1984, wickham2019"
            };
            vbox.append (entry);

            var btn = new Gtk.Button.with_label ("Insert Citation (@key)");
            btn.add_css_class ("suggested-action");
            btn.clicked.connect (() => {
                string key = entry.text.strip ();
                if (key != "") {
                    popover.popdown ();
                    if (!key.has_prefix ("@")) key = "@" + key;
                    cb (key + " ");
                }
            });
            entry.activate.connect (() => {
                btn.activate ();
            });
            vbox.append (btn);

            var bib_btn = new Gtk.Button.with_label ("Insert Bibliography Block");
            bib_btn.clicked.connect (() => {
                popover.popdown ();
                cb ("\n## References\n\n::: {#refs}\n:::\n");
            });
            vbox.append (bib_btn);

            popover.set_child (clamp_popover_content (vbox));
            return popover;
        }

        /**
         * 4. Special Symbols Picker (Math, Greek, Arrows, Logic)
         */
        public static Gtk.Popover create_symbols_popover (owned StringInsertCallback cb) {
            var popover = new Gtk.Popover ();
            var vbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) {
                margin_top = 8,
                margin_bottom = 8,
                margin_start = 8,
                margin_end = 8
            };

            vbox.append (new Gtk.Label ("Special Symbols & Operators") {
                css_classes = { "heading" }
            });

            string[] symbols = {
                "α", "β", "γ", "δ", "ε", "θ", "λ", "μ", "π", "σ", "ω", "Δ", "Ω",
                "±", "×", "÷", "≠", "≈", "≤", "≥", "∑", "∏", "∫", "∂", "√", "∞",
                "←", "→", "↑", "↓", "↔", "⇒", "⇔", "∈", "∉", "⊂", "⊆", "∪", "∩"
            };

            var grid = new Gtk.Grid () { row_spacing = 4, column_spacing = 4, halign = Gtk.Align.CENTER };
            int row = 0;
            int col = 0;
            foreach (string sym in symbols) {
                string s = sym;
                var b = new Gtk.Button.with_label (s);
                b.clicked.connect (() => {
                    popover.popdown ();
                    cb (s);
                });
                grid.attach (b, col, row, 1, 1);
                col++;
                if (col >= 8) {
                    col = 0;
                    row++;
                }
            }

            vbox.append (grid);
            popover.set_child (clamp_popover_content (vbox));
            return popover;
        }

        /**
         * 5. Emoji & Unicode Picker
         */
        public static Gtk.Popover create_emoji_popover (owned StringInsertCallback cb) {
            var popover = new Gtk.Popover ();
            var vbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 6) {
                margin_top = 8,
                margin_bottom = 8,
                margin_start = 8,
                margin_end = 8
            };

            vbox.append (new Gtk.Label ("Emoji & Shortcodes") {
                css_classes = { "heading" }
            });

            string[] emojis = {
                "🚀", "✨", "🔥", "💡", "📊", "📈", "📉", "🔬", "💻", "📝",
                "📌", "✅", "⚠️", "❌", "🎉", "🧠", "⚡", "🐧", "📦", "📚"
            };

            var grid = new Gtk.Grid () { row_spacing = 4, column_spacing = 4, halign = Gtk.Align.CENTER };
            int row = 0;
            int col = 0;
            foreach (string em in emojis) {
                string e = em;
                var b = new Gtk.Button.with_label (e);
                b.clicked.connect (() => {
                    popover.popdown ();
                    cb (e + " ");
                });
                grid.attach (b, col, row, 1, 1);
                col++;
                if (col >= 7) {
                    col = 0;
                    row++;
                }
            }

            vbox.append (grid);
            popover.set_child (clamp_popover_content (vbox));
            return popover;
        }
    }
}
