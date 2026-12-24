// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

/**
 * Single Responsibility: Main application life-cycle manager and action dispatcher.
 * Architecture: Upstream entry point from main.vala; coordinates windows, settings, and desktop integrations.
 * Concurrency: Executes on the GLib MainContext thread.
 */
namespace Imladris {

    public class Application : Adw.Application {

        public const string APP_VERSION = "0.49.2";
        private bool first_launch_toolchain_checked = false;
        private uint mcp_dbus_id = 0;

        private const GLib.ActionEntry[] APP_ACTIONS = {
            { "new_project_modal", on_new_project_modal },
            { "new_rproj", on_new_rproj },
            { "new_md", on_new_md },
            { "new_qmd", on_new_qmd },
            { "new_rmd", on_new_rmd },
            { "new_ipynb", on_new_ipynb },
            { "new_tex", on_new_tex },
            { "new_tex_template", on_new_tex_template },
            { "new_presentation", on_new_presentation },
            { "new_r", on_new_r },
            { "new_shiny", on_new_shiny },
            { "run_shiny_app", on_run_shiny_app },
            { "new_py", on_new_py },
            { "new_ts", on_new_ts },
            { "new_html", on_new_html },
            { "new_css", on_new_css },
            { "new_bib", on_new_bib },
            { "new_rtf", on_new_rtf },
            { "open", on_open_document },
            { "save", on_save_document },
            { "export_pdf", on_export_pdf },
            { "export_html", on_export_html },
            { "export_odt", on_export_odt },
            { "export_odp", on_export_odp },
            { "export_pptx", on_export_pptx },
            { "export_ppt", on_export_ppt },
            { "export_rtf", on_export_rtf },
            { "render_scientific", on_render_scientific },
            { "export_mallorn", on_export_mallorn },
            { "export_rstudio", on_export_rstudio },
            { "export_jupyter", on_export_jupyter },
            { "package_installer", on_package_installer },
            { "elrond_assist", on_elrond_assist },
            { "toolchain_setup", on_toolchain_setup },
            { "snapshot_environment", on_snapshot_environment },
            { "restore_environment", on_restore_environment },
            { "restart_kernel", on_restart_kernel },
            { "run_cell", on_run_cell },
            { "run_all_cells", on_run_all_cells },
            { "run_line_selection", on_run_line_selection },
            { "interrupt_execution", on_interrupt_execution },
            { "command_palette", on_command_palette },
            { "preferences", on_preferences },
            { "shortcuts", on_shortcuts },
            { "show_tour", on_show_tour },
            { "about", on_about },
            { "math_chem_editor", on_math_chem_editor },
            { "mermaid_studio", on_mermaid_studio },
            { "insert_image", on_insert_image },
            { "insert_video", on_insert_video },
            { "print", on_print_document },
            { "quit", on_quit }
        };

        public Application () {
            Object (
                application_id: "io.github.Antux912012.Imladris",
                flags: GLib.ApplicationFlags.HANDLES_OPEN
            );

            add_main_option (
                "version",
                'v',
                GLib.OptionFlags.NONE,
                GLib.OptionArg.NONE,
                "Print application version and exit",
                null
            );

            add_main_option (
                "purge-user-data",
                0,
                GLib.OptionFlags.NONE,
                GLib.OptionArg.NONE,
                "Erase all local user data, cache, and state (GDPR Art. 17)",
                null
            );

            add_main_option (
                "mcp-server",
                0,
                GLib.OptionFlags.NONE,
                GLib.OptionArg.NONE,
                "Run Model Context Protocol (MCP) JSON-RPC 2.0 stdio server",
                null
            );
        }

        protected override bool dbus_register (GLib.DBusConnection connection, string object_path) throws GLib.Error {
            if (!base.dbus_register (connection, object_path)) {
                return false;
            }
            try {
                var bridge = new McpDbusBridge (this);
                mcp_dbus_id = connection.register_object (McpServer.DBUS_OBJECT_PATH, bridge);
            } catch (GLib.IOError e) {
                GLib.warning ("Failed to register MCP D-Bus bridge: %s", e.message);
            }
            return true;
        }

        protected override void dbus_unregister (GLib.DBusConnection connection, string object_path) {
            if (mcp_dbus_id != 0) {
                connection.unregister_object (mcp_dbus_id);
                mcp_dbus_id = 0;
            }
            base.dbus_unregister (connection, object_path);
        }

        protected override int handle_local_options (GLib.VariantDict options) {
            if (options.contains ("version")) {
                stdout.printf ("Imladris %s\n", APP_VERSION);
                return 0;
            }

            if (options.contains ("purge-user-data")) {
                purge_all_user_data ();
                return 0;
            }

            return -1;
        }

        /**
         * Right to Erasure implementation complying with GDPR Article 17.
         * Deterministically deletes all local application state, cache, and configurations.
         */
        public static void purge_all_user_data () {
            string config_dir = GLib.Path.build_filename (GLib.Environment.get_user_config_dir (), "imladris");
            string data_dir = GLib.Path.build_filename (GLib.Environment.get_user_data_dir (), "imladris");
            string cache_dir = GLib.Path.build_filename (GLib.Environment.get_user_cache_dir (), "imladris");

            Core.PlatformUtils.delete_directory_recursive (GLib.File.new_for_path (config_dir));
            Core.PlatformUtils.delete_directory_recursive (GLib.File.new_for_path (data_dir));
            Core.PlatformUtils.delete_directory_recursive (GLib.File.new_for_path (cache_dir));

            var schema_source = GLib.SettingsSchemaSource.get_default ();
            if (schema_source != null) {
                var schema = schema_source.lookup ("io.github.Antux912012.Imladris", true);
                if (schema != null) {
                    var settings = new GLib.Settings ("io.github.Antux912012.Imladris");
                    foreach (string key in schema.list_keys ()) {
                        settings.reset (key);
                    }
                }
            }

            try {
                var copilot_schema = new Secret.Schema (
                    "io.github.Antux912012.Imladris.Copilot",
                    Secret.SchemaFlags.NONE,
                    "account", Secret.SchemaAttributeType.STRING
                );
                Secret.password_clear_sync (copilot_schema, null, "account", "github_copilot");
            } catch (GLib.Error e) {}

            try {
                var galaxy_schema = new Secret.Schema (
                    "io.github.Antux912012.Imladris.GalaxyApiKey",
                    Secret.SchemaFlags.NONE,
                    "server_url", Secret.SchemaAttributeType.STRING
                );
                Secret.password_clear_sync (galaxy_schema, null);
            } catch (GLib.Error e) {}

            try {
                var websync_schema = new Secret.Schema (
                    "io.github.Antux912012.Imladris.WebSyncSession",
                    Secret.SchemaFlags.NONE,
                    "instance_url", Secret.SchemaAttributeType.STRING
                );
                Secret.password_clear_sync (websync_schema, null);
            } catch (GLib.Error e) {}

            stdout.printf ("[GDPR Art. 17] All local user data, keyring entries, cache, and state files erased successfully.\n");
        }

        protected override void startup () {
            base.startup ();

            setup_papirus_icon_theme ();

            this.add_action_entries (APP_ACTIONS, this);
            this.set_accels_for_action ("app.new_project_modal", { "<Control>n", "<Control><Shift>n" });
            this.set_accels_for_action ("app.open", { "<Control>o" });
            this.set_accels_for_action ("app.save", { "<Control>s" });
            this.set_accels_for_action ("app.package_installer", { "<Control><Alt>k" });
            this.set_accels_for_action ("app.render_scientific", { "<Control><Shift>k" });
            this.set_accels_for_action ("app.run_shiny_app", { "<Control><Shift>a" });
            this.set_accels_for_action ("app.elrond_assist", { "<Control><Shift>e" });
            this.set_accels_for_action ("app.command_palette", { "<Control><Shift>p", "<Control>k" });
            this.set_accels_for_action ("app.preferences", { "<Control>comma" });
            this.set_accels_for_action ("app.shortcuts", { "<Control>question" });
            this.set_accels_for_action ("app.math_chem_editor", { "<Control>m" });
            this.set_accels_for_action ("app.mermaid_studio", { "<Control><Shift>d" });
            this.set_accels_for_action ("win.insert_chunk", { "<Control><Alt>i" });
            this.set_accels_for_action ("win.insert_table", { "<Control><Alt>t" });
            this.set_accels_for_action ("win.insert_pipe", { "<Control><Shift>m" });
            this.set_accels_for_action ("win.toggle_comment", { "<Control>slash" });
            this.set_accels_for_action ("win.insert_assignment", { "<Alt>minus" });
            this.set_accels_for_action ("win.focus_editor", { "<Control>1" });
            this.set_accels_for_action ("win.focus_console", { "<Control>2" });
            this.set_accels_for_action ("win.focus_ai", { "<Control>3" });
            this.set_accels_for_action ("win.focus_terminal", { "<Control>4" });
            this.set_accels_for_action ("win.cycle_pane_next", { "F6" });
            this.set_accels_for_action ("win.cycle_pane_prev", { "<Shift>F6" });
            this.set_accels_for_action ("win.speech_read_selection", { "<Control><Alt>s" });
            this.set_accels_for_action ("win.speech_dictate", { "<Control><Alt>d" });
            this.set_accels_for_action ("win.speech_stop", { "<Control><Alt>x" });
            this.set_accels_for_action ("win.zotero_picker", { "<Control><Shift>i" });
            this.set_accels_for_action ("win.doi_bib_manager", { "<Control><Shift>b" });
            this.set_accels_for_action ("win.manage_panels", { "<Control><Shift>l" });
            this.set_accels_for_action ("win.open_web_sync", { "<Control><Shift>w" });
            this.set_accels_for_action ("win.layout_ultrawide_6", { "<Control><Alt>6" });
            this.set_accels_for_action ("win.layout_coding_ide", { "<Control><Alt>3" });
            this.set_accels_for_action ("win.open_remote_ssh", { "<Control><Alt>h" });
            this.set_accels_for_action ("app.insert_video", { "<Control><Alt>v" });
            this.set_accels_for_action ("app.quit", { "<Control>q" });
            this.set_accels_for_action ("win.undo", { "<Control>z" });
            this.set_accels_for_action ("win.redo", { "<Control><Shift>z", "<Control>y" });
            this.set_accels_for_action ("win.collapse_ribbon", { "<Control>F1" });
            this.set_accels_for_action ("win.zoom_in", { "<Control>plus", "<Control>equal" });
            this.set_accels_for_action ("win.zoom_out", { "<Control>minus" });
            this.set_accels_for_action ("win.zoom_reset", { "<Control>0" });
            this.set_accels_for_action ("win.run_chunk", { "<Control><Shift>Return" });
            this.set_accels_for_action ("win.run_line", { "<Control>Return" });
            this.set_accels_for_action ("app.run_all_cells", { "<Control><Alt>r" });
            this.set_accels_for_action ("win.run_chunks_above", { "<Control><Alt>p" });
            this.set_accels_for_action ("win.clear_console", { "<Control>l" });
            this.set_accels_for_action ("app.restart_kernel", { "<Control><Shift>F10" });
            this.set_accels_for_action ("win.add_review_comment", { "<Control><Alt>m" });
            this.set_accels_for_action ("win.toggle_review_comments", { "<Control><Shift>r" });

            var provider = new Gtk.CssProvider ();
            provider.load_from_resource ("/org/imladris/app/style.css");
            var display = Gdk.Display.get_default ();
            if (display != null) {
                Core.SettingsManager.add_css_provider_for_display (
                    display,
                    provider,
                    Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
                );
            }

            Core.SettingsManager.get_default ().apply_theme (Core.SettingsManager.get_default ().app_theme);
            Core.SettingsManager.get_default ().apply_palette (Core.SettingsManager.get_default ().color_palette);
            Core.SettingsManager.get_default ().apply_accent_color (Core.SettingsManager.get_default ().accent_color);

            // WebKitGTK 6.0 (WebKit 2.52+) must initialize WebKit2 before any standalone
            // JSC.Context is created in the UI process, otherwise WTF/JSC initialization
            // runs without WebKit2 IPC/RunLoop setup and every WebKit.WebView stalls at 10%.
            WebKit.WebContext.get_default ();

            Imladris.Plugins.PluginManager.get_default ().initialize ();
        }

        protected override void activate () {
            var win = this.active_window as Window;
            if (win == null) {
                win = new Window (this);
            }
            win.present ();
            ensure_toolchain_ready_on_first_launch (win);
        }

        protected override void shutdown () {
            Services.PersistentSessionManager.get_default ().shutdown_all ();
            Services.PersistentSessionManager.shutdown_all_pooled ();
            Services.ShinyService.get_default ().stop_app ();
            Services.RemoteSshService.get_default ().unmount_all_sync ();
            base.shutdown ();
        }

        protected override void open (GLib.File[] files, string hint) {
            var win = this.active_window as Window;
            if (win == null) {
                win = new Window (this);
            }
            foreach (var file in files) {
                string? path = file.get_path ();
                if (path != null && path.length > 0) {
                    win.open_file_from_path.begin (path);
                }
            }
            win.present ();
            ensure_toolchain_ready_on_first_launch (win);
        }

        private void ensure_toolchain_ready_on_first_launch (Window win) {
            if (first_launch_toolchain_checked) {
                return;
            }
            first_launch_toolchain_checked = true;
            if (!Core.SettingsManager.get_default ().onboarding_tour_completed) {
                win.show_onboarding_tour_dialog (true);
                return;
            }
            if (!Core.ToolchainManager.get_default ().is_base_environment_installed ()) {
                win.show_toolchain_setup_dialog (false, true);
            }
        }

        private void on_show_tour () {
            var win = this.active_window as Window;
            if (win != null) win.show_onboarding_tour_dialog (false);
        }

        private void on_new_project_modal () {
            var win = this.active_window as Window;
            if (win != null) win.show_new_project_modal ();
        }

        private void on_new_rproj () {
            var win = this.active_window as Window;
            if (win != null) win.show_new_rproj_modal ();
        }

        private void on_new_md () {
            var win = this.active_window as Window;
            if (win != null) win.add_document_tab ("notes.md", "markdown");
        }

        private void on_new_qmd () {
            var win = this.active_window as Window;
            if (win != null) win.add_document_tab ("analysis.qmd", "quarto");
        }

        private void on_new_rmd () {
            var win = this.active_window as Window;
            if (win != null) win.add_document_tab ("report.Rmd", "rmd");
        }

        private void on_new_ipynb () {
            var win = this.active_window as Window;
            if (win != null) {
                string template = Core.NotebookSerializer.get_default_ipynb_markdown_template ();
                win.add_document_tab ("notebook.ipynb", "quarto", template);
            }
        }

        private void on_new_tex () {
            var win = this.active_window as Window;
            if (win != null) win.add_document_tab ("document.tex", "latex");
        }

        private void on_new_tex_template () {
            var win = this.active_window as Window;
            if (win != null) win.show_latex_template_dialog ();
        }

        private void on_new_presentation () {
            var win = this.active_window as Window;
            if (win != null) win.show_presentation_template_dialog ();
        }

        private void on_new_r () {
            var win = this.active_window as Window;
            if (win != null) win.add_document_tab ("script.R", "r");
        }

        private void on_new_shiny () {
            var win = this.active_window as Window;
            if (win != null) {
                string template = ProjectScaffolder.get_shiny_template ();
                win.add_document_tab ("app.R", "r", template);
            }
        }

        private void on_run_shiny_app () {
            var win = this.active_window as Window;
            if (win != null) {
                win.toggle_shiny_app_execution ();
            }
        }

        private void on_new_py () {
            var win = this.active_window as Window;
            if (win != null) win.add_document_tab ("script.py", "python3");
        }

        private void on_new_ts () {
            var win = this.active_window as Window;
            if (win != null) win.add_document_tab ("module.ts", "typescript");
        }

        private void on_new_html () {
            var win = this.active_window as Window;
            if (win != null) {
                string html_starter = """<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Scientific HTML Report</title>
  <style>
    :root {
      --bg: #ffffff;
      --fg: #1e293b;
      --accent: #0284c7;
      --card: #f8fafc;
      --border: #e2e8f0;
    }
    body {
      font-family: 'Inter', system-ui, -apple-system, sans-serif;
      color: var(--fg);
      background: var(--bg);
      max-width: 820px;
      margin: 0 auto;
      padding: 40px 24px;
      line-height: 1.65;
    }
    h1 { color: #0f172a; border-bottom: 2px solid var(--border); padding-bottom: 8px; }
    .callout {
      background: var(--card);
      border-left: 4px solid var(--accent);
      padding: 14px 18px;
      border-radius: 6px;
      margin: 20px 0;
    }
  </style>
</head>
<body>
  <h1>Scientific HTML Report</h1>
  <p>Inline LaTeX math: $\alpha + \beta = \gamma$ and chemical formulas $\ce{H2O}$.</p>
  <div class="callout">
    <strong>Display Equation:</strong>
    $$E = mc^2$$
  </div>
</body>
</html>
""";
                win.add_document_tab ("index.html", "html", html_starter);
            }
        }

        private void on_new_css () {
            var win = this.active_window as Window;
            if (win != null) win.add_document_tab ("style.css", "css", "/* Imladris Stylesheet */\nbody {\n  font-family: system-ui, sans-serif;\n  line-height: 1.6;\n}\n");
        }

        private void on_new_bib () {
            var win = this.active_window as Window;
            if (win != null) win.add_document_tab ("references.bib", "bibtex", "% BibTeX Bibliography managed by Imladris\n% Use Ctrl+Shift+B (DOI / .bib Manager) to generate entries from a DOI link.\n\n");
        }

        private void on_new_rtf () {
            var win = this.active_window as Window;
            if (win != null) win.add_document_tab ("untitled.rtf", "rtf");
        }

        private void on_open_document () {
            var win = this.active_window as Window;
            if (win != null) win.open_document_async.begin ();
        }

        private void on_save_document () {
            var win = this.active_window as Window;
            if (win != null) win.save_document_async.begin ();
        }

        private void on_export_pdf () {
            var win = this.active_window as Window;
            if (win != null) win.export_document_dialog_async.begin ("pdf");
        }

        private void on_export_html () {
            var win = this.active_window as Window;
            if (win != null) win.export_document_dialog_async.begin ("html");
        }

        private void on_export_odt () {
            var win = this.active_window as Window;
            if (win != null) win.export_document_dialog_async.begin ("odt");
        }

        private void on_export_odp () {
            var win = this.active_window as Window;
            if (win != null) win.export_document_dialog_async.begin ("odp");
        }

        private void on_export_pptx () {
            var win = this.active_window as Window;
            if (win != null) win.export_document_dialog_async.begin ("pptx");
        }

        private void on_export_ppt () {
            var win = this.active_window as Window;
            if (win != null) win.export_document_dialog_async.begin ("ppt");
        }

        private void on_export_rtf () {
            var win = this.active_window as Window;
            if (win != null) win.export_document_dialog_async.begin ("rtf");
        }

        private void on_render_scientific () {
            var win = this.active_window as Window;
            if (win != null) win.trigger_selected_scientific_render ();
        }

        private void on_export_mallorn () {
            var win = this.active_window as Window;
            if (win != null) win.export_mallorn_archive_async.begin ();
        }

        private void on_export_rstudio () {
            var win = this.active_window as Window;
            if (win != null) win.export_to_rstudio_async.begin ();
        }

        private void on_export_jupyter () {
            var win = this.active_window as Window;
            if (win != null) win.export_to_jupyter_async.begin ();
        }

        private void on_package_installer () {
            var win = this.active_window as Window;
            if (win != null) win.show_package_installer_dialog ();
        }

        private void on_elrond_assist () {
            var win = this.active_window as Window;
            if (win != null) win.trigger_elrond_assistance ();
        }

        private void on_toolchain_setup () {
            var win = this.active_window as Window;
            if (win != null) win.show_toolchain_setup_dialog ();
        }

        private void on_snapshot_environment () {
            var win = this.active_window as Window;
            if (win != null) win.snapshot_current_environment ();
        }

        private void on_restore_environment () {
            var win = this.active_window as Window;
            if (win != null) win.restore_current_environment ();
        }

        private void on_restart_kernel () {
            var win = this.active_window as Window;
            if (win != null) win.restart_active_kernel ();
        }

        private void on_run_cell () {
            var win = this.active_window as Window;
            if (win != null) win.run_active_chunk ();
        }

        private void on_run_all_cells () {
            var win = this.active_window as Window;
            if (win != null) win.run_all_chunks ();
        }

        private void on_run_line_selection () {
            var win = this.active_window as Window;
            if (win != null) win.run_line_or_selection ();
        }

        private void on_interrupt_execution () {
            var win = this.active_window as Window;
            if (win != null) win.interrupt_active_execution ();
        }

        private void on_command_palette () {
            var win = this.active_window as Window;
            if (win != null) {
                var dlg = new UI.CommandPaletteDialog (win);
                dlg.present (win);
            }
        }

        private void on_preferences () {
            var win = this.active_window;
            if (win != null) new UI.PreferencesDialog ().present (win);
        }

        private void on_shortcuts () {
            var win = this.active_window as Window;
            if (win != null) win.show_shortcuts_window ();
        }

        private void on_about () {
            var win = this.active_window as Window;
            if (win != null) win.show_about_dialog ();
        }

        private void on_math_chem_editor () {
            var win = this.active_window as Window;
            if (win != null) win.show_math_chem_editor_dialog ();
        }

        private void on_mermaid_studio () {
            var win = this.active_window as Window;
            if (win != null) win.show_mermaid_flow_studio_dialog ();
        }

        private void on_insert_image () {
            var win = this.active_window as Window;
            if (win != null) win.prompt_insert_media.begin (false);
        }

        private void on_insert_video () {
            var win = this.active_window as Window;
            if (win != null) win.prompt_insert_media.begin (true);
        }

        private void on_print_document () {
            var win = this.active_window as Window;
            if (win != null) win.print_active_document ();
        }

        private void setup_papirus_icon_theme () {
            // Always use the shipped-in Papirus symbolic icons instead of the user's system icon theme
            // so interface symbols never break across different GNOME icon themes.
            var gtk_settings = Gtk.Settings.get_default ();
            if (gtk_settings != null) {
                gtk_settings.gtk_icon_theme_name = "Papirus";
            }

            var display = Gdk.Display.get_default ();
            if (display != null) {
                var icon_theme = Gtk.IconTheme.get_for_display (display);
                icon_theme.set_search_path ({});
                icon_theme.add_resource_path ("/org/imladris/icons/hicolor");

                // Add standalone Papirus and AI provider icon directories (not compiled into binary GResource)
                foreach (string data_dir in GLib.Environment.get_system_data_dirs ()) {
                    string iml_icons = GLib.Path.build_filename (data_dir, "imladris", "icons");
                    if (GLib.FileUtils.test (iml_icons, GLib.FileTest.IS_DIR)) {
                        icon_theme.add_search_path (iml_icons);
                        string ai_icons = GLib.Path.build_filename (iml_icons, "ai-providers");
                        if (GLib.FileUtils.test (ai_icons, GLib.FileTest.IS_DIR)) {
                            icon_theme.add_search_path (ai_icons);
                        }
                    }
                }

                // Also add local project data/icons path if running in development mode
                var cur_dir = GLib.Environment.get_current_dir ();
                var local_icons_root = GLib.Path.build_filename (cur_dir, "data", "icons");
                if (GLib.FileUtils.test (local_icons_root, GLib.FileTest.IS_DIR)) {
                    icon_theme.add_search_path (local_icons_root);
                    string local_ai = GLib.Path.build_filename (local_icons_root, "ai-providers");
                    if (GLib.FileUtils.test (local_ai, GLib.FileTest.IS_DIR)) {
                        icon_theme.add_search_path (local_ai);
                    }
                }
                icon_theme.add_search_path ("/app/share/imladris/icons");
                icon_theme.add_search_path ("/app/share/imladris/icons/ai-providers");
                icon_theme.add_search_path ("/app/share/icons");
                icon_theme.add_search_path ("/usr/share/imladris/icons");
                icon_theme.add_search_path ("/usr/share/imladris/icons/ai-providers");
                icon_theme.add_search_path ("/usr/share/icons/hicolor");
            }
        }

        private void on_quit () {
            this.quit ();
        }
    }
}
