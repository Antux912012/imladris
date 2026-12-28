// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

/**
 * Single Responsibility: Scientific omni-search command palette dialog.
 * Architecture: Modal overlay triggered via Ctrl+Shift+P or Ctrl+K; dispatches workbench actions.
 * Concurrency: Executes on the GLib MainContext thread.
 */

using GLib;
using Gtk;

namespace Imladris.UI {

    public class CommandPaletteItem : GLib.Object {
        public string title { get; construct set; }
        public string subtitle { get; construct set; }
        public string icon_name { get; construct set; }
        public string action_id { get; construct set; }
        public string category { get; construct set; }

        public CommandPaletteItem (string title, string subtitle, string icon, string action, string cat = "General") {
            Object (title: title, subtitle: subtitle, icon_name: icon, action_id: action, category: cat);
        }
    }

    public class CommandPaletteDialog : Adw.Dialog {

        private Gtk.SearchEntry search_entry;
        private Gtk.ListBox list_box;
        private Gee.ArrayList<CommandPaletteItem> all_items;
        private unowned Window? parent_window;

        public CommandPaletteDialog (Window? win) {
            this.parent_window = win;
            this.title = "Command Palette";
            this.content_width = 580;
            this.content_height = 420;

            all_items = new Gee.ArrayList<CommandPaletteItem> ();
            build_command_catalog ();
            setup_ui ();
        }

        private void build_command_catalog () {
            // Document and Execution
            all_items.add (new CommandPaletteItem ("Run Active Chunk", "Execute current code chunk (Ctrl+Shift+Enter)", "media-playback-start-symbolic", "app.run_cell", "Execution"));
            all_items.add (new CommandPaletteItem ("Run All Chunks", "Execute all notebook code cells sequentially (Ctrl+Alt+R)", "media-seek-forward-symbolic", "app.run_all_cells", "Execution"));
            all_items.add (new CommandPaletteItem ("Run All Chunks Above", "Execute all code chunks above the cursor (Ctrl+Alt+P)", "media-skip-backward-symbolic", "win.run_chunks_above", "Execution"));
            all_items.add (new CommandPaletteItem ("Run Line or Selection", "Execute active line in persistent REPL console (Ctrl+Enter)", "go-next-symbolic", "app.run_line_selection", "Execution"));
            all_items.add (new CommandPaletteItem ("Restart Execution Kernel", "Clear persistent session states for R and Python (Ctrl+Shift+F10)", "view-refresh-symbolic", "app.restart_kernel", "Execution"));
            all_items.add (new CommandPaletteItem ("Interrupt Execution", "Send SIGINT to active background worker", "process-stop-symbolic", "app.interrupt_execution", "Execution"));
            all_items.add (new CommandPaletteItem ("Clear Console and Outputs", "Purge all cell outputs and terminal logs (Ctrl+L)", "edit-clear-symbolic", "win.clear_console", "Execution"));
            all_items.add (new CommandPaletteItem ("Render / Compile Scientific Document", "Compile active Quarto, RMarkdown, or LaTeX document (Ctrl+Shift+K)", "media-playback-start-symbolic", "app.render_scientific", "Execution"));

            // Publishing & Export
            all_items.add (new CommandPaletteItem ("Render to HTML", "Compile document to HTML5 via Quarto or DocumentAdapter", "applications-internet-symbolic", "app.export_html", "Publish"));
            all_items.add (new CommandPaletteItem ("Render to PDF", "Compile document to PDF via typst or wkhtmltopdf", "document-send-symbolic", "app.export_pdf", "Publish"));
            all_items.add (new CommandPaletteItem ("Export to OpenDocument Text (.odt)", "Export formatted manuscript for LibreOffice Writer", "x-office-document-symbolic", "app.export_odt", "Publish"));
            all_items.add (new CommandPaletteItem ("Export to OpenDocument Presentation (.odp)", "Export slides for LibreOffice Impress", "x-office-presentation-symbolic", "app.export_odp", "Publish"));
            all_items.add (new CommandPaletteItem ("Export to PowerPoint (.pptx)", "Export slides to Microsoft PowerPoint OOXML", "x-office-presentation-symbolic", "app.export_pptx", "Publish"));
            all_items.add (new CommandPaletteItem ("Export to PowerPoint 97-2003 (.ppt)", "Export slides to legacy PowerPoint binary format", "x-office-presentation-symbolic", "app.export_ppt", "Publish"));
            all_items.add (new CommandPaletteItem ("Export to Rich Text Format (.rtf)", "Export cross-platform formatted document (.rtf)", "document-save-as-symbolic", "app.export_rtf", "Publish"));
            all_items.add (new CommandPaletteItem ("Export .mallorn Reproducible Bundle", "Package project with lockfile and data into single archive", "package-x-generic-symbolic", "app.export_mallorn", "Publish"));
            all_items.add (new CommandPaletteItem ("Export for RStudio", "Generate .Rproj and renv lockfile manifest", "utilities-terminal-symbolic", "app.export_rstudio", "Publish"));
            all_items.add (new CommandPaletteItem ("Export for Jupyter", "Convert document to .ipynb notebook JSON", "applications-science-symbolic", "app.export_jupyter", "Publish"));
            all_items.add (new CommandPaletteItem ("Share / Sync with Imladris on Web", "Share document, work offline with git-style commits, and sync on reconnect (Ctrl+Shift+W)", "network-server-symbolic", "win.open_web_sync", "Publish"));
            all_items.add (new CommandPaletteItem ("Commit & Sync to Imladris on Web", "Create a git-style commit checkpoint and push or queue offline", "document-send-symbolic", "win.web_sync_commit", "Publish"));

            // Panel & Multi-Screen Workspace Management
            all_items.add (new CommandPaletteItem ("Manage Panels & Independent Windows…", "Rearrange panels across quadrants, pop out to 2-3 screens, or switch layouts (Ctrl+Shift+L)", "view-grid-symbolic", "win.manage_panels", "Workspace"));
            all_items.add (new CommandPaletteItem ("6-Quadrant Ultrawide Layout (21:9 / 34:9)", "Switch workbench to 3×2 six-quadrant grid for ultrawide displays (Ctrl+Alt+6)", "view-grid-symbolic", "win.layout_ultrawide_6", "Workspace"));
            all_items.add (new CommandPaletteItem ("Coding View", "Switch to 3-column IDE layout with Sidebar, Editor, Terminal, and Preview (Ctrl+Alt+3)", "applications-engineering-symbolic", "win.layout_coding_ide", "Workspace"));
            all_items.add (new CommandPaletteItem ("Remote-SSH & HPC Slurm Cluster…", "Connect to HPC login nodes via SSH/SSHFS and monitor squeue jobs (Ctrl+Alt+H)", "network-server-symbolic", "win.open_remote_ssh", "Workspace"));
            all_items.add (new CommandPaletteItem ("2×2 Quad Layout", "Switch workbench to standard four-quadrant layout", "view-grid-symbolic", "win.layout_quad_4", "Workspace"));
            all_items.add (new CommandPaletteItem ("Focus Mode (Single-Pane Writer)", "Toggle distraction-free single-pane writing layout", "edit-find-replace-symbolic", "win.toggle_focus_mode", "Workspace"));
            all_items.add (new CommandPaletteItem ("Re-dock All Floating Panel Windows", "Return all independent multi-screen panels back into the main window", "view-restore-symbolic", "win.redock_all_panels", "Workspace"));

            // Scientific Studios & Bridges
            all_items.add (new CommandPaletteItem ("Qualitative Analysis & Cytoscape Studio", "Domain codebooks, ALCOA+ audit log, SDV, Evidence Matrix, and live CyREST graph bridge", "view-list-bullet-symbolic", "win.open_qual_studio", "Scientific"));
            all_items.add (new CommandPaletteItem ("Qualitative Biostatistics & IRR Dashboard", "Cohen's Kappa, Fleiss' Kappa, Krippendorff's Alpha, Fisher's Exact enrichment, and saturation curves", "view-statistics-symbolic", "win.open_qual_biostats", "Scientific"));
            all_items.add (new CommandPaletteItem ("Help & Documentation Hub (11 Manuals)", "Offline-cacheable R, CRAN, Python, Galaxy, Cytoscape, Markdown, Web, and Bash manuals (F1)", "help-browser-symbolic", "win.open_help_hub", "General"));
            all_items.add (new CommandPaletteItem ("Look Up Symbol in Help", "Open offline documentation for the symbol at cursor", "help-browser-symbolic", "win.lookup_symbol_help", "General"));
            all_items.add (new CommandPaletteItem ("Elbereth Clinical Biostatistics", "ICH E9 sample size, power curves, ADSL Table 1, and survival analysis", "view-statistics-symbolic", "bridge.elbereth", "Scientific"));
            all_items.add (new CommandPaletteItem ("Taniquetil AlphaFold Structural Bridge", "Macromolecular structures, pLDDT metrics, and Bio3D coordinates", "network-cellular-symbolic", "bridge.taniquetil", "Scientific"));
            all_items.add (new CommandPaletteItem ("Yavanna Bio-Entity Inspector", "UniProtKB, Ensembl genes, and RT-qPCR oligo melting curves", "applications-science-symbolic", "bridge.yavanna", "Scientific"));
            all_items.add (new CommandPaletteItem ("Elrond AI Assistant", "Open AI editing and research assistant (Ctrl+Shift+E)", "system-run-symbolic", "app.elrond_assist", "Scientific"));
            all_items.add (new CommandPaletteItem ("Insert Code Chunk", "Insert executable R or Python code chunk at cursor (Ctrl+Alt+I)", "list-add-symbolic", "win.insert_chunk", "Editing"));
            all_items.add (new CommandPaletteItem ("Toggle Line Comment", "Comment or uncomment active line or selection (Ctrl+/)", "edit-copy-symbolic", "win.toggle_comment", "Editing"));
            all_items.add (new CommandPaletteItem ("Add Review Comment", "Add an inline review comment at cursor or selection (Ctrl+Alt+M)", "mail-reply-sender-symbolic", "win.add_review_comment", "Editing"));
            all_items.add (new CommandPaletteItem ("Toggle Review Comments Sidebar", "Show or hide inline review comment threads (Ctrl+Shift+R)", "view-list-symbolic", "win.toggle_review_comments", "Editing"));
            all_items.add (new CommandPaletteItem ("Math and Chemical Reaction Studio", "Natural scientific notation to LaTeX and Markdown formulas (Ctrl+M)", "accessories-text-editor-symbolic", "app.math_chem_editor", "Scientific"));
            all_items.add (new CommandPaletteItem ("Lean 4 and Geometry Studio (2D/3D)", "Verify Lean 4 theorems with interactive 2D/3D math, physics & stats plots", "applications-science-symbolic", "win.open_lean_geometry", "Scientific"));
            all_items.add (new CommandPaletteItem ("Insert Table...", "Quickly insert a table by choosing rows and columns (Ctrl+Alt+T)", "view-grid-symbolic", "win.insert_table", "Editing"));
            all_items.add (new CommandPaletteItem ("Visual Flow and Mermaid Studio", "Mindmaps, flowcharts, and sequence diagrams studio", "view-grid-symbolic", "app.mermaid_studio", "Scientific"));
            all_items.add (new CommandPaletteItem ("Insert Zotero Citation", "Pick references from local Zotero HTTP connector (Ctrl+Shift+I)", "accessories-dictionary-symbolic", "win.zotero_picker", "Scientific"));
            all_items.add (new CommandPaletteItem ("Bibliography & DOI Manager (.bib)", "Generate .bib entries from DOI links (Ctrl+Shift+B)", "document-edit-symbolic", "win.doi_bib_manager", "Scientific"));
            all_items.add (new CommandPaletteItem ("New Markdown (.md)", "Create a new Markdown document", "document-edit-symbolic", "app.new_md", "File"));
            all_items.add (new CommandPaletteItem ("New Rich Text Document (.rtf)", "Create a new WYSIWYG Rich Text (.rtf) document", "x-office-document-symbolic", "app.new_rtf", "File"));
            all_items.add (new CommandPaletteItem ("New Quarto (.qmd)", "Create a new Quarto scientific notebook", "x-office-document-symbolic", "app.new_qmd", "File"));
            all_items.add (new CommandPaletteItem ("New Deck or Poster...", "Create Beamer, Marp/RevealJS, TypeScript, or Typst poster", "x-office-presentation-symbolic", "app.new_presentation", "File"));
            all_items.add (new CommandPaletteItem ("New HTML5 + CSS + LaTeX Document", "Create HTML document with embedded CSS and LaTeX math", "text-html-symbolic", "app.new_html", "File"));
            all_items.add (new CommandPaletteItem ("New BibTeX Bibliography (.bib)", "Create a new .bib bibliography file", "x-office-document-symbolic", "app.new_bib", "File"));
            all_items.add (new CommandPaletteItem ("New CSS Stylesheet (.css)", "Create a new CSS stylesheet file", "preferences-desktop-theme-symbolic", "app.new_css", "File"));
            all_items.add (new CommandPaletteItem ("Print Document", "Print the rendered document preview", "document-print-symbolic", "app.print", "File"));
            all_items.add (new CommandPaletteItem ("Provision Data Science Toolchains", "Install pre-compiled R 4.4, Python 3.12, and Quarto binaries", "preferences-system-symbolic", "app.toolchain_setup", "Scientific"));

            // Accessibility & Speech (TTS / STT)
            all_items.add (new CommandPaletteItem ("Accessibility: Read Selection / Document Aloud", "Speak selected text or active document via TTS (Ctrl+Alt+S)", "audio-speakers-symbolic", "win.speech_read_selection", "Accessibility"));
            all_items.add (new CommandPaletteItem ("Accessibility: Dictate Speech-to-Text (STT)", "Toggle offline voice dictation at editor cursor (Ctrl+Alt+D)", "audio-input-microphone-symbolic", "win.speech_dictate", "Accessibility"));
            all_items.add (new CommandPaletteItem ("Accessibility: Stop Speech / Dictation", "Stop active TTS playback or STT capture (Ctrl+Alt+X)", "media-playback-stop-symbolic", "win.speech_stop", "Accessibility"));
            all_items.add (new CommandPaletteItem ("Focus Next Workbench Pane", "Cycle keyboard focus across Editor, Console, AI, Terminal, and Preview (F6)", "go-next-symbolic", "win.cycle_pane_next", "Workspace"));
            all_items.add (new CommandPaletteItem ("Focus Elrond AI Assistant", "Jump directly to the AI chat pane (Ctrl+3)", "system-run-symbolic", "win.focus_ai", "Workspace"));
            all_items.add (new CommandPaletteItem ("Focus Interactive Terminal", "Jump directly to the shell terminal (Ctrl+4)", "utilities-terminal-symbolic", "win.focus_terminal", "Workspace"));

            // Hardware & Physics Controls
            all_items.add (new CommandPaletteItem ("Switch Physics: Alacritty Crisp (65ms)", "Set micro-transition frame pacing like Alacritty terminal", "utilities-terminal-symbolic", "physics.alacritty", "Hardware"));
            all_items.add (new CommandPaletteItem ("Switch Physics: PuTTY Instant (0ms)", "Set zero-latency instantaneous state snap", "utilities-terminal-symbolic", "physics.putty", "Hardware"));
            all_items.add (new CommandPaletteItem ("Switch Physics: Libadwaita Smooth (180ms)", "Set standard GNOME Libadwaita smooth easing", "emblem-system-symbolic", "physics.adwaita", "Hardware"));
            all_items.add (new CommandPaletteItem ("Toggle Steady Cursor", "Toggle blinking versus non-blinking solid terminal caret", "edit-paste-symbolic", "physics.cursor", "Hardware"));
            all_items.add (new CommandPaletteItem ("Browse Community Plugins…", "Search and install community TypeScript/JavaScript plugins", "application-x-addon-symbolic", "ext.browse", "General"));
            all_items.add (new CommandPaletteItem ("Open Application Preferences", "Configure GPU backend, appearance, and AI credentials (Ctrl+,)", "preferences-system-symbolic", "app.preferences", "General"));
            all_items.add (new CommandPaletteItem ("Feature Tour...", "Walk through Imladris scientific workbench capabilities", "help-about-symbolic", "app.show_tour", "General"));
            all_items.add (new CommandPaletteItem ("Keyboard Shortcuts", "View all editor, execution, and scientific shortcuts (Ctrl+?)", "preferences-desktop-keyboard-shortcuts-symbolic", "app.shortcuts", "General"));
        }

        private Gtk.Stack results_stack;

        private void setup_ui () {
            var toolbar_view = new Adw.ToolbarView ();
            var header_bar = new Adw.HeaderBar ();

            search_entry = new Gtk.SearchEntry () {
                placeholder_text = "Type a command, tool, or shortcut...",
                hexpand = true
            };
            search_entry.search_changed.connect (filter_items);
            search_entry.activate.connect (activate_top_row);

            var key_ctrl = new Gtk.EventControllerKey ();
            key_ctrl.key_pressed.connect ((keyval, keycode, state) => {
                if (keyval == Gdk.Key.Escape) {
                    this.close ();
                    return true;
                }
                if (keyval == Gdk.Key.Down) {
                    var first_row = list_box.get_row_at_index (0);
                    if (first_row != null) {
                        first_row.grab_focus ();
                        return true;
                    }
                }
                return false;
            });
            search_entry.add_controller (key_ctrl);

            header_bar.title_widget = search_entry;
            toolbar_view.add_top_bar (header_bar);

            list_box = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.SINGLE,
                hexpand = true,
                vexpand = true
            };
            list_box.add_css_class ("boxed-list");
            list_box.row_activated.connect (on_row_activated);

            var scroller = new Gtk.ScrolledWindow () {
                child = list_box,
                hexpand = true,
                vexpand = true,
                min_content_height = 320,
                margin_top = 8,
                margin_bottom = 12,
                margin_start = 12,
                margin_end = 12
            };

            var empty_status = new Adw.StatusPage () {
                icon_name = "system-search-symbolic",
                title = "No Matching Commands",
                description = "Try a different keyword or clear the search filter."
            };
            empty_status.add_css_class ("compact");

            results_stack = new Gtk.Stack () {
                hexpand = true,
                vexpand = true
            };
            results_stack.add_named (scroller, "list");
            results_stack.add_named (empty_status, "empty");

            toolbar_view.set_content (results_stack);
            this.set_child (toolbar_view);
            filter_items ();
            this.map.connect (() => {
                search_entry.grab_focus ();
            });
        }

        private void filter_items () {
            // Remove existing rows
            var child = list_box.get_first_child ();
            while (child != null) {
                var next = child.get_next_sibling ();
                list_box.remove (child);
                child = next;
            }

            string query = search_entry.text.strip ().down ();
            string[] tokens = (query == "") ? new string[0] : query.split (" ");
            int count = 0;

            foreach (var item in all_items) {
                bool match = true;
                if (tokens.length > 0) {
                    string haystack = @"$(item.title) $(item.subtitle) $(item.category)".down ();
                    foreach (var tok in tokens) {
                        string clean_tok = tok.strip ();
                        if (clean_tok != "" && !haystack.contains (clean_tok)) {
                            match = false;
                            break;
                        }
                    }
                }

                if (match) {
                    var row = new Adw.ActionRow () {
                        use_markup = false,
                        title = item.title,
                        subtitle = item.subtitle,
                        activatable = true
                    };
                    row.add_prefix (new Gtk.Image.from_icon_name (item.icon_name) { pixel_size = 18 });
                    row.set_data<string> ("action_id", item.action_id);

                    var cat_badge = new Gtk.Label (item.category) {
                        css_classes = { "caption", "dim-label" },
                        valign = Gtk.Align.CENTER
                    };
                    row.add_suffix (cat_badge);
                    list_box.append (row);

                    count++;
                }
            }

            results_stack.visible_child_name = (count == 0) ? "empty" : "list";
        }

        private void activate_top_row () {
            var first_row = list_box.get_row_at_index (0);
            if (first_row != null) {
                on_row_activated (first_row);
            }
        }

        private void on_row_activated (Gtk.ListBoxRow row) {
            string? action_id = row.get_data<string> ("action_id");
            this.close ();
            if (action_id == null) return;

            dispatch_action (action_id);
        }

        private void dispatch_action (string action_id) {
            var sm = Core.SettingsManager.get_default ();

            if (action_id == "ext.browse") {
                if (parent_window != null) {
                    var prefs = new PreferencesDialog ();
                    prefs.open_extensions_page ();
                    prefs.present (parent_window);
                }
            } else if (action_id == "physics.alacritty") {
                sm.animation_physics = Core.AnimationPhysicsMode.ALACRITTY_CRISP;
                if (parent_window != null) parent_window.show_toast ("Switched to Alacritty Crisp Physics (65ms)");
            } else if (action_id == "physics.putty") {
                sm.animation_physics = Core.AnimationPhysicsMode.PUTTY_INSTANT;
                if (parent_window != null) parent_window.show_toast ("Switched to PuTTY Instant Physics (0ms)");
            } else if (action_id == "physics.adwaita") {
                sm.animation_physics = Core.AnimationPhysicsMode.ADWAITA_SMOOTH;
                if (parent_window != null) parent_window.show_toast ("Switched to Libadwaita Smooth Physics (180ms)");
            } else if (action_id == "physics.cursor") {
                sm.steady_cursor = !sm.steady_cursor;
                if (parent_window != null) parent_window.show_toast (sm.steady_cursor ? "Steady Cursor Enabled" : "Blinking Cursor Enabled");
            } else if (action_id.has_prefix ("win.")) {
                if (parent_window != null) {
                    parent_window.activate_action (action_id.substring (4), null);
                }
            } else if (action_id.has_prefix ("bridge.")) {
                if (parent_window != null) {
                    open_bridge_popover (action_id.substring (7));
                }
            } else if (action_id.has_prefix ("app.")) {
                var app = GLib.Application.get_default () as Gtk.Application;
                if (app != null) {
                    string act = action_id.substring (4);
                    app.activate_action (act, null);
                }
            }
        }

        private void open_bridge_popover (string bridge_id) {
            Gtk.Popover? p = null;
            string toast_msg = "Inserted record into document";
            if (bridge_id == "elbereth") {
                var e = new Bridges.Elbereth.ClinicalBiostatsPopover ();
                e.insert_snippet_requested.connect (on_bridge_snippet);
                p = e;
                toast_msg = "Inserted clinical biostatistics record into document";
            } else if (bridge_id == "yavanna") {
                var y = new Bridges.Yavanna.BioEntityPopover ();
                y.insert_snippet_requested.connect (on_bridge_snippet);
                p = y;
                toast_msg = "Inserted biological provenance record into document";
            } else if (bridge_id == "taniquetil") {
                var t = new Bridges.Taniquetil.AlphaFoldBridgePopover ();
                t.insert_snippet_requested.connect (on_bridge_snippet);
                p = t;
                toast_msg = "Inserted AlphaFold structural provenance record";
            }
            if (p == null) return;
            bridge_toast_msg = toast_msg;
            p.set_parent (parent_window);
            p.closed.connect ((pop) => { pop.unparent (); });
            p.popup ();
        }

        private string bridge_toast_msg = "";

        private void on_bridge_snippet (string snippet) {
            if (parent_window == null) return;
            parent_window.insert_in_active_editor (snippet);
            parent_window.show_toast (bridge_toast_msg);
        }
    }
}
