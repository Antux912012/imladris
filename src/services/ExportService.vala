// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

namespace Imladris.Services {

    [CCode (cname = "imladris_export_write_oasis_zip", cheader_filename = "export_native.h")]
    internal extern bool imladris_export_write_oasis_zip (
        string output_path,
        string mimetype,
        string content_xml,
        string styles_xml,
        string manifest_xml
    ) throws GLib.Error;

    [CCode (cname = "imladris_export_write_zip_entries", cheader_filename = "export_native.h")]
    internal extern bool imladris_export_write_zip_entries (
        string output_path,
        [CCode (array_length = false)] string[] entry_names,
        [CCode (array_length = false)] string[] entry_contents,
        int entry_count
    ) throws GLib.Error;

    [CCode (cname = "imladris_export_render_pdf", cheader_filename = "export_native.h")]
    internal extern bool imladris_export_render_pdf (
        string output_path,
        string? title,
        string? author,
        string? date,
        string markdown_body
    ) throws GLib.Error;

    /**
     * Exports documents to HTML, PDF, ODT, ODP, PPTX, and RTF formats.
     */
    public class ExportService : GLib.Object {

        private static string escape_r_single_quoted (string s) {
            return s.replace ("\\", "\\\\").replace ("'", "\\'");
        }

        private static bool run_tool_process (string tool_name, string[] sub_args, string working_dir) {
            string unused_log;
            return run_tool_process_with_output (tool_name, sub_args, working_dir, out unused_log);
        }

        private static bool run_tool_process_with_output (string tool_name, string[] sub_args, string working_dir, out string output_log, Gee.HashMap<string, string>? extra_env = null) {
            output_log = "";
            string? resolved_path = null;
            string? env_prefix = null;
            var source = Core.PlatformUtils.resolve_runtime (tool_name, working_dir, out resolved_path, out env_prefix);
            if (source == Core.RuntimeSource.MISSING) {
                return false;
            }

            try {
                var launcher = new GLib.SubprocessLauncher (GLib.SubprocessFlags.STDOUT_PIPE | GLib.SubprocessFlags.STDERR_MERGE);
                if (extra_env != null) {
                    foreach (var entry in extra_env.entries) {
                        launcher.setenv (entry.key, entry.value, true);
                    }
                }
                launcher.set_cwd (working_dir);

                string[] full_raw = new string[1 + sub_args.length];
                full_raw[0] = (resolved_path != null) ? resolved_path : tool_name;
                for (int i = 0; i < sub_args.length; i++) full_raw[i + 1] = sub_args[i];

                string[] argv;
                if (source == Core.RuntimeSource.HOST_FLATPAK_SPAWN) {
                    string[] host_raw = new string[1 + sub_args.length];
                    host_raw[0] = tool_name;
                    for (int i = 0; i < sub_args.length; i++) host_raw[i + 1] = sub_args[i];
                    argv = Core.PlatformUtils.build_host_command (host_raw, working_dir);
                } else {
                    Core.PlatformUtils.configure_managed_env (launcher, env_prefix);
                    argv = full_raw;
                }

                var proc = launcher.spawnv (argv);
                string? stdout_buf = null;
                proc.communicate_utf8 (null, null, out stdout_buf, null);
                output_log = stdout_buf ?? "";
                return proc.get_successful ();
            } catch (GLib.Error e) {
                output_log = e.message;
                return false;
            }
        }

        private static string resolve_pandoc_from (DocumentFormat fmt) {
            switch (fmt) {
                case DocumentFormat.IPYNB:
                    return "ipynb";
                case DocumentFormat.HTML:
                    return "html";
                case DocumentFormat.TEX:
                    return "latex";
                case DocumentFormat.MD:
                    return "gfm";
                case DocumentFormat.RTF:
                    return "rtf";
                default:
                    return "markdown";
            }
        }

        private static string materialize_input (string input_path, string? raw_buffer_fallback, out string? temp_file) throws GLib.Error {
            temp_file = null;
            if (raw_buffer_fallback == null && GLib.FileUtils.test (input_path, GLib.FileTest.EXISTS)) {
                return input_path;
            }
            if (raw_buffer_fallback == null) {
                throw new GLib.FileError.NOENT (@"Source document does not exist: $input_path");
            }
            string base_name = GLib.Path.get_basename (input_path);
            int dot_idx = base_name.last_index_of_char ('.');
            string ext = (dot_idx >= 0) ? base_name.substring (dot_idx) : ".md";
            string parent_dir = GLib.Path.get_dirname (input_path);
            string staging_dir;
            if (parent_dir != "" && parent_dir != "." && GLib.FileUtils.test (parent_dir, GLib.FileTest.IS_DIR)) {
                staging_dir = parent_dir;
            } else {
                staging_dir = GLib.Path.build_filename (GLib.Environment.get_user_runtime_dir (), "imladris", "export");
                GLib.DirUtils.create_with_parents (staging_dir, 0700);
            }
            temp_file = GLib.Path.build_filename (
                staging_dir,
                @".imladris_export_$(GLib.Random.next_int ())$(ext)"
            );
            string payload = raw_buffer_fallback;
            if (ext.down () == ".ipynb") {
                payload = Adapters.DocumentAdapter.save_from_editor_buffer (raw_buffer_fallback, DocumentFormat.IPYNB);
            }
            GLib.FileUtils.set_contents (temp_file, payload);
            GLib.FileUtils.chmod (temp_file, 0600);
            return temp_file;
        }

        private static bool move_quarto_output_if_needed (string src_dir, string out_file, string output_path) {
            if (GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                return true;
            }
            string candidate = GLib.Path.build_filename (src_dir, out_file);
            if (GLib.FileUtils.test (candidate, GLib.FileTest.EXISTS)) {
                try {
                    var src_f = GLib.File.new_for_path (candidate);
                    var dst_f = GLib.File.new_for_path (output_path);
                    try {
                        src_f.move (dst_f, GLib.FileCopyFlags.OVERWRITE, null, null);
                    } catch (GLib.Error move_err) {
                        // Cross-device fallback (e.g., cache dir on tmpfs vs project on disk)
                        src_f.copy (dst_f, GLib.FileCopyFlags.OVERWRITE, null, null);
                        src_f.delete (null);
                    }
                    return true;
                } catch (GLib.Error e) {
                    GLib.warning ("Failed to move Quarto output from %s to %s: %s", candidate, output_path, e.message);
                }
            }
            return false;
        }

        /**
         * Exports a source document (.md, .Rmd, .Qmd, .ipynb) to OpenDocument Text (.odt).
         * Automatically selects quarto, Rscript (rmarkdown), or pandoc based on extension,
         * falling back to the built-in OASIS OpenDocument Text ZIP packager if CLI tools
         * are unavailable on the host.
         */
        public static void export_to_odt (string input_path, string output_path, string? raw_buffer_fallback = null) throws GLib.Error {
            var fmt = DocumentFormat.from_filename (input_path);
            bool cli_succeeded = false;

            string out_file = GLib.Path.get_basename (output_path);
            ensure_parent_dir (output_path);

            string? temp_src = null;
            string actual_input = materialize_input (input_path, raw_buffer_fallback, out temp_src);
            string src_dir = GLib.Path.get_dirname (actual_input);
            string pandoc_from = resolve_pandoc_from (fmt);

            bool cli_attempted = false;
            try {
                if ((fmt == DocumentFormat.QMD || fmt == DocumentFormat.IPYNB) &&
                    Core.PlatformUtils.is_program_available ("quarto", src_dir)) {
                    cli_attempted = true;
                    cli_succeeded = run_tool_process ("quarto", { "render", actual_input, "--to", "odt", "--output", out_file }, src_dir)
                                    && move_quarto_output_if_needed (src_dir, out_file, output_path);
                } else if (fmt == DocumentFormat.RMD &&
                           Core.PlatformUtils.is_program_available ("Rscript", src_dir)) {
                    cli_attempted = true;
                    string r_expr = "if (requireNamespace('rmarkdown', quietly=TRUE)) rmarkdown::render('%s', output_format = 'odt_document', output_file = '%s', quiet = TRUE) else stop('no rmarkdown')".printf (
                        escape_r_single_quoted (actual_input),
                        escape_r_single_quoted (output_path)
                    );
                    cli_succeeded = run_tool_process ("Rscript", { "-e", r_expr }, src_dir);
                }

                if (!cli_succeeded && Core.PlatformUtils.is_program_available ("pandoc", src_dir)) {
                    cli_attempted = true;
                    cli_succeeded = run_tool_process ("pandoc", { actual_input, "-f", pandoc_from, "-t", "odt", "-o", output_path, "--standalone" }, src_dir);
                }
            } finally {
                if (temp_src != null) {
                    if (GLib.FileUtils.test (temp_src, GLib.FileTest.EXISTS)) {
                        GLib.FileUtils.remove (temp_src);
                    }
                    if (temp_src.has_suffix (".tex")) {
                        string t_dir = GLib.Path.get_dirname (temp_src);
                        string t_base = GLib.Path.get_basename (temp_src);
                        string t_stem = t_base.substring (0, t_base.length - 4);
                        foreach (string aux_ext in new string[] { ".pdf", ".aux", ".log", ".bbl", ".blg", ".out", ".toc", ".bcf", ".run.xml" }) {
                            string aux_p = GLib.Path.build_filename (t_dir, t_stem + aux_ext);
                            if (aux_p != output_path && GLib.FileUtils.test (aux_p, GLib.FileTest.EXISTS)) {
                                GLib.FileUtils.remove (aux_p);
                            }
                        }
                    } else if (temp_src.has_suffix (".qmd") || temp_src.has_suffix (".rmd") || temp_src.has_suffix (".Rmd")) {
                        string t_dir = GLib.Path.get_dirname (temp_src);
                        string t_base = GLib.Path.get_basename (temp_src);
                        int dot = t_base.last_index_of (".");
                        if (dot > 0) {
                            string files_dir = GLib.Path.build_filename (t_dir, t_base.substring (0, dot) + "_files");
                            if (GLib.FileUtils.test (files_dir, GLib.FileTest.IS_DIR)) {
                                try {
                                    var df = GLib.File.new_for_path (files_dir);
                                    var en = df.enumerate_children ("standard::name", GLib.FileQueryInfoFlags.NONE, null);
                                    GLib.FileInfo? info;
                                    while ((info = en.next_file (null)) != null) {
                                        GLib.FileUtils.remove (GLib.Path.build_filename (files_dir, info.get_name ()));
                                    }
                                    GLib.DirUtils.remove (files_dir);
                                } catch (GLib.Error ce) {}
                            }
                        }
                    }
                }
            }

            if (!cli_succeeded || !GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                string source_text = read_source_or_fallback (input_path, raw_buffer_fallback);
                build_oasis_odt_container (source_text, output_path, fmt);
            }
        }

        /**
         * Exports a source document (.md, .Rmd, .qmd, .ipynb) to Word (.docx).
         * Primary bridge: Quarto -> RMarkdown -> Pandoc -> LibreOffice headless fallback.
         */
        public static void export_to_docx (string input_path, string output_path, string? raw_buffer_fallback = null) throws GLib.Error {
            var fmt = DocumentFormat.from_filename (input_path);
            bool cli_succeeded = false;
            string out_file = GLib.Path.get_basename (output_path);
            ensure_parent_dir (output_path);

            string? temp_src = null;
            string actual_input = materialize_input (input_path, raw_buffer_fallback, out temp_src);
            string src_dir = GLib.Path.get_dirname (actual_input);
            string pandoc_from = resolve_pandoc_from (fmt);

            try {
                if ((fmt == DocumentFormat.QMD || fmt == DocumentFormat.IPYNB) &&
                    Core.PlatformUtils.is_program_available ("quarto", src_dir)) {
                    cli_succeeded = run_tool_process ("quarto", { "render", actual_input, "--to", "docx", "--output", out_file }, src_dir)
                                    && move_quarto_output_if_needed (src_dir, out_file, output_path);
                } else if (fmt == DocumentFormat.RMD &&
                           Core.PlatformUtils.is_program_available ("Rscript", src_dir)) {
                    string r_expr = "if (requireNamespace('rmarkdown', quietly=TRUE)) rmarkdown::render('%s', output_format = 'word_document', output_file = '%s', quiet = TRUE) else stop('no rmarkdown')".printf (
                        escape_r_single_quoted (actual_input),
                        escape_r_single_quoted (output_path)
                    );
                    cli_succeeded = run_tool_process ("Rscript", { "-e", r_expr }, src_dir);
                }

                if (!cli_succeeded && fmt != DocumentFormat.RTF && Core.PlatformUtils.is_program_available ("pandoc", src_dir)) {
                    cli_succeeded = run_tool_process ("pandoc", { actual_input, "-f", pandoc_from, "-t", "docx", "-o", output_path, "--standalone" }, src_dir);
                }

                if (!cli_succeeded) {
                    string? soffice_bin = Core.PlatformUtils.is_program_available ("soffice", src_dir)
                        ? "soffice"
                        : (Core.PlatformUtils.is_program_available ("libreoffice", src_dir) ? "libreoffice" : null);
                    if (soffice_bin != null) {
                        string out_dir = GLib.Path.get_dirname (output_path);
                        string tmp_odt = GLib.Path.build_filename (out_dir, @".imladris_tmp_docx_$(GLib.Random.next_int ()).odt");
                        try {
                            string source_text = read_source_or_fallback (input_path, raw_buffer_fallback);
                            build_oasis_odt_container (source_text, tmp_odt, fmt);
                            cli_succeeded = convert_with_libreoffice (soffice_bin, tmp_odt, "docx", out_dir, output_path);
                        } finally {
                            if (GLib.FileUtils.test (tmp_odt, GLib.FileTest.EXISTS)) GLib.FileUtils.remove (tmp_odt);
                        }
                    }
                }
            } finally {
                if (temp_src != null && GLib.FileUtils.test (temp_src, GLib.FileTest.EXISTS)) {
                    GLib.FileUtils.remove (temp_src);
                }
            }

            if (!cli_succeeded || !GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                throw new GLib.IOError.FAILED ("DOCX export requires Quarto, RMarkdown, Pandoc, or LibreOffice.");
            }
        }

        /**
         * Exports a source document (.md, .Rmd, .Qmd, .ipynb) to OpenDocument Presentation (.odp).
         * Primary bridge: Quarto/Pandoc -> intermediate .pptx -> LibreOffice headless (--convert-to odp).
         * Fallback: Native OASIS application/vnd.oasis.opendocument.presentation ZIP container builder.
         */
        public static void export_to_odp (string input_path, string output_path, string? raw_buffer_fallback = null) throws GLib.Error {
            var fmt = DocumentFormat.from_filename (input_path);
            bool bridge_succeeded = false;

            string out_dir = GLib.Path.get_dirname (output_path);
            ensure_parent_dir (output_path);

            string? temp_src = null;
            string actual_input = materialize_input (input_path, raw_buffer_fallback, out temp_src);
            string src_dir = GLib.Path.get_dirname (actual_input);
            string pandoc_from = resolve_pandoc_from (fmt);

            try {
                string? soffice_bin = Core.PlatformUtils.find_program ("soffice", src_dir)
                    ?? Core.PlatformUtils.find_program ("libreoffice", src_dir);

                if (soffice_bin != null) {
                    string tmp_pptx = GLib.Path.build_filename (
                        Core.PlatformUtils.get_shared_cache_dir ("tmp"),
                        @"imladris_slides_$(GLib.Random.next_int ()).pptx"
                    );
                    bool pptx_ready = false;

                    if ((fmt == DocumentFormat.QMD || fmt == DocumentFormat.IPYNB) &&
                        Core.PlatformUtils.is_program_available ("quarto", src_dir)) {
                        string tmp_pptx_name = GLib.Path.get_basename (tmp_pptx);
                        pptx_ready = run_tool_process ("quarto", { "render", actual_input, "--to", "pptx", "--output", tmp_pptx_name }, src_dir)
                                     && move_quarto_output_if_needed (src_dir, tmp_pptx_name, tmp_pptx);
                    }

                    if (!pptx_ready && Core.PlatformUtils.is_program_available ("pandoc", src_dir)) {
                        pptx_ready = run_tool_process ("pandoc", { actual_input, "-f", pandoc_from, "-t", "pptx", "-o", tmp_pptx, "--standalone" }, src_dir)
                                     && GLib.FileUtils.test (tmp_pptx, GLib.FileTest.EXISTS);
                    }

                    if (pptx_ready) {
                        bridge_succeeded = convert_with_libreoffice (soffice_bin, tmp_pptx, "odp", out_dir, output_path);
                    }

                    if (GLib.FileUtils.test (tmp_pptx, GLib.FileTest.EXISTS)) {
                        GLib.FileUtils.remove (tmp_pptx);
                    }
                }
            } finally {
                if (temp_src != null) {
                    if (GLib.FileUtils.test (temp_src, GLib.FileTest.EXISTS)) {
                        GLib.FileUtils.remove (temp_src);
                    }
                    if (temp_src.has_suffix (".tex")) {
                        string t_dir = GLib.Path.get_dirname (temp_src);
                        string t_base = GLib.Path.get_basename (temp_src);
                        string t_stem = t_base.substring (0, t_base.length - 4);
                        foreach (string aux_ext in new string[] { ".pdf", ".aux", ".log", ".bbl", ".blg", ".out", ".toc", ".bcf", ".run.xml" }) {
                            string aux_p = GLib.Path.build_filename (t_dir, t_stem + aux_ext);
                            if (aux_p != output_path && GLib.FileUtils.test (aux_p, GLib.FileTest.EXISTS)) {
                                GLib.FileUtils.remove (aux_p);
                            }
                        }
                    } else if (temp_src.has_suffix (".qmd") || temp_src.has_suffix (".rmd") || temp_src.has_suffix (".Rmd")) {
                        string t_dir = GLib.Path.get_dirname (temp_src);
                        string t_base = GLib.Path.get_basename (temp_src);
                        int dot = t_base.last_index_of (".");
                        if (dot > 0) {
                            string files_dir = GLib.Path.build_filename (t_dir, t_base.substring (0, dot) + "_files");
                            if (GLib.FileUtils.test (files_dir, GLib.FileTest.IS_DIR)) {
                                try {
                                    var df = GLib.File.new_for_path (files_dir);
                                    var en = df.enumerate_children ("standard::name", GLib.FileQueryInfoFlags.NONE, null);
                                    GLib.FileInfo? info;
                                    while ((info = en.next_file (null)) != null) {
                                        GLib.FileUtils.remove (GLib.Path.build_filename (files_dir, info.get_name ()));
                                    }
                                    GLib.DirUtils.remove (files_dir);
                                } catch (GLib.Error ce) {}
                            }
                        }
                    }
                }
            }

            if (!bridge_succeeded || !GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                string source_text = read_source_or_fallback (input_path, raw_buffer_fallback);
                build_oasis_odp_container (source_text, output_path, fmt);
            }
        }

        /**
         * Exports a source document (.md, .Rmd, .Qmd, .ipynb) to PowerPoint (.pptx).
         * Primary: Quarto or Pandoc if available; fallback: built-in pure-Vala OOXML .pptx ZIP generator.
         */
        public static void export_to_pptx (string input_path, string output_path, string? raw_buffer_fallback = null) throws GLib.Error {
            var fmt = DocumentFormat.from_filename (input_path);
            bool cli_succeeded = false;

            ensure_parent_dir (output_path);

            string? temp_src = null;
            string actual_input = materialize_input (input_path, raw_buffer_fallback, out temp_src);
            string src_dir = GLib.Path.get_dirname (actual_input);
            string pandoc_from = resolve_pandoc_from (fmt);

            try {
                if ((fmt == DocumentFormat.QMD || fmt == DocumentFormat.IPYNB) &&
                    Core.PlatformUtils.is_program_available ("quarto", src_dir)) {
                    string out_name = GLib.Path.get_basename (output_path);
                    cli_succeeded = run_tool_process ("quarto", { "render", actual_input, "--to", "pptx", "--output", out_name }, src_dir)
                                    && move_quarto_output_if_needed (src_dir, out_name, output_path);
                }

                if (!cli_succeeded && Core.PlatformUtils.is_program_available ("pandoc", src_dir)) {
                    cli_succeeded = run_tool_process ("pandoc", { actual_input, "-f", pandoc_from, "-t", "pptx", "-o", output_path, "--standalone" }, src_dir)
                                    && GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS);
                }
            } finally {
                cleanup_temp_source (temp_src, output_path);
            }

            if (!cli_succeeded || !GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                string source_text = read_source_or_fallback (input_path, raw_buffer_fallback);
                build_ooxml_pptx_container (source_text, output_path, fmt);
            }
        }

        /**
         * Exports a source document (.md, .Rmd, .Qmd, .ipynb) to legacy PowerPoint 97-2003 (.ppt).
         * Primary: intermediate .pptx -> LibreOffice headless (--convert-to ppt);
         * Fallback: built-in pure-Vala OLE2 Compound Binary File writer.
         */
        public static void export_to_ppt (string input_path, string output_path, string? raw_buffer_fallback = null) throws GLib.Error {
            var fmt = DocumentFormat.from_filename (input_path);
            bool bridge_succeeded = false;

            string out_dir = GLib.Path.get_dirname (output_path);
            ensure_parent_dir (output_path);

            string? temp_src = null;
            string actual_input = materialize_input (input_path, raw_buffer_fallback, out temp_src);
            string src_dir = GLib.Path.get_dirname (actual_input);

            try {
                string? soffice_bin = Core.PlatformUtils.find_program ("soffice", src_dir)
                    ?? Core.PlatformUtils.find_program ("libreoffice", src_dir);

                if (soffice_bin != null) {
                    string tmp_pptx = GLib.Path.build_filename (
                        Core.PlatformUtils.get_shared_cache_dir ("tmp"),
                        @"imladris_slides_$(GLib.Random.next_int ()).pptx"
                    );
                    try {
                        export_to_pptx (actual_input, tmp_pptx, raw_buffer_fallback);
                        if (GLib.FileUtils.test (tmp_pptx, GLib.FileTest.EXISTS)) {
                            bridge_succeeded = convert_with_libreoffice (soffice_bin, tmp_pptx, "ppt", out_dir, output_path);
                        }
                    } finally {
                        if (GLib.FileUtils.test (tmp_pptx, GLib.FileTest.EXISTS)) {
                            GLib.FileUtils.remove (tmp_pptx);
                        }
                    }
                }
            } finally {
                cleanup_temp_source (temp_src, output_path);
            }

            if (!bridge_succeeded || !GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                string source_text = read_source_or_fallback (input_path, raw_buffer_fallback);
                build_ole2_ppt_container (source_text, output_path, fmt);
            }
        }

        private static void cleanup_temp_source (string? temp_src, string output_path) {
            if (temp_src == null) return;
            if (GLib.FileUtils.test (temp_src, GLib.FileTest.EXISTS)) {
                GLib.FileUtils.remove (temp_src);
            }
            if (temp_src.has_suffix (".tex")) {
                string t_dir = GLib.Path.get_dirname (temp_src);
                string t_base = GLib.Path.get_basename (temp_src);
                string t_stem = t_base.substring (0, t_base.length - 4);
                foreach (string aux_ext in new string[] { ".pdf", ".aux", ".log", ".bbl", ".blg", ".out", ".toc", ".bcf", ".run.xml" }) {
                    string aux_p = GLib.Path.build_filename (t_dir, t_stem + aux_ext);
                    if (aux_p != output_path && GLib.FileUtils.test (aux_p, GLib.FileTest.EXISTS)) {
                        GLib.FileUtils.remove (aux_p);
                    }
                }
            }
        }

        /**
         * Exports a document to standalone HTML using Pandoc (or Quarto/RMarkdown for notebooks),
         * with fallback to the high-fidelity internal DocumentAdapter HTML generator.
         */
        public static void export_to_html (string input_path, string output_path, string? raw_buffer_fallback = null) throws GLib.Error {
            var fmt = DocumentFormat.from_filename (input_path);
            bool cli_succeeded = false;

            string out_file = GLib.Path.get_basename (output_path);
            ensure_parent_dir (output_path);

            if (fmt == DocumentFormat.HTML) {
                string source_html = raw_buffer_fallback ?? "";
                if (source_html == "" && GLib.FileUtils.test (input_path, GLib.FileTest.EXISTS)) {
                    GLib.FileUtils.get_contents (input_path, out source_html);
                }
                string rendered = Adapters.DocumentAdapter.render_html_with_latex (source_html);
                GLib.FileUtils.set_contents (output_path, rendered);
                return;
            }

            bool skip_cli_to_html = (fmt == DocumentFormat.RTF) ||
                (fmt == DocumentFormat.RSCRIPT || fmt == DocumentFormat.PYSCRIPT || fmt == DocumentFormat.TS ||
                 fmt == DocumentFormat.CSS || fmt == DocumentFormat.BIB || fmt == DocumentFormat.BIBLIOGRAPHY ||
                 fmt == DocumentFormat.CSV || fmt == DocumentFormat.TSV || fmt == DocumentFormat.TXT ||
                 fmt == DocumentFormat.RPROJ);

            string? temp_src = null;
            string actual_input = skip_cli_to_html ? input_path : materialize_input (input_path, raw_buffer_fallback, out temp_src);
            string src_dir = GLib.Path.get_dirname (actual_input);
            string pandoc_from = resolve_pandoc_from (fmt);

            try {
                if (!skip_cli_to_html) {
                    if ((fmt == DocumentFormat.QMD || fmt == DocumentFormat.IPYNB) &&
                        Core.PlatformUtils.is_program_available ("quarto", src_dir)) {
                        cli_succeeded = run_tool_process ("quarto", { "render", actual_input, "--to", "html", "--output", out_file }, src_dir)
                                        && move_quarto_output_if_needed (src_dir, out_file, output_path);
                    } else if (fmt == DocumentFormat.RMD &&
                               Core.PlatformUtils.is_program_available ("Rscript", src_dir)) {
                        string r_expr = "if (requireNamespace('rmarkdown', quietly=TRUE)) rmarkdown::render('%s', output_format = 'html_document', output_file = '%s', quiet = TRUE) else stop('no rmarkdown')".printf (
                            escape_r_single_quoted (actual_input),
                            escape_r_single_quoted (output_path)
                        );
                        cli_succeeded = run_tool_process ("Rscript", { "-e", r_expr }, src_dir);
                    }

                    if (!cli_succeeded && Core.PlatformUtils.is_program_available ("pandoc", src_dir)) {
                        cli_succeeded = run_tool_process ("pandoc", { actual_input, "-f", pandoc_from, "-t", "html5", "--standalone", "--embed-resources", "-o", output_path }, src_dir);
                        if (!cli_succeeded) {
                            cli_succeeded = run_tool_process ("pandoc", { actual_input, "-f", pandoc_from, "-t", "html5", "--standalone", "-o", output_path }, src_dir);
                        }
                    }
                }
            } finally {
                if (temp_src != null) {
                    if (GLib.FileUtils.test (temp_src, GLib.FileTest.EXISTS)) {
                        GLib.FileUtils.remove (temp_src);
                    }
                    if (temp_src.has_suffix (".tex")) {
                        string t_dir = GLib.Path.get_dirname (temp_src);
                        string t_base = GLib.Path.get_basename (temp_src);
                        string t_stem = t_base.substring (0, t_base.length - 4);
                        foreach (string aux_ext in new string[] { ".pdf", ".aux", ".log", ".bbl", ".blg", ".out", ".toc", ".bcf", ".run.xml" }) {
                            string aux_p = GLib.Path.build_filename (t_dir, t_stem + aux_ext);
                            if (aux_p != output_path && GLib.FileUtils.test (aux_p, GLib.FileTest.EXISTS)) {
                                GLib.FileUtils.remove (aux_p);
                            }
                        }
                    } else if (temp_src.has_suffix (".qmd") || temp_src.has_suffix (".rmd") || temp_src.has_suffix (".Rmd")) {
                        string t_dir = GLib.Path.get_dirname (temp_src);
                        string t_base = GLib.Path.get_basename (temp_src);
                        int dot = t_base.last_index_of (".");
                        if (dot > 0) {
                            string files_dir = GLib.Path.build_filename (t_dir, t_base.substring (0, dot) + "_files");
                            if (GLib.FileUtils.test (files_dir, GLib.FileTest.IS_DIR)) {
                                try {
                                    var df = GLib.File.new_for_path (files_dir);
                                    var en = df.enumerate_children ("standard::name", GLib.FileQueryInfoFlags.NONE, null);
                                    GLib.FileInfo? info;
                                    while ((info = en.next_file (null)) != null) {
                                        GLib.FileUtils.remove (GLib.Path.build_filename (files_dir, info.get_name ()));
                                    }
                                    GLib.DirUtils.remove (files_dir);
                                } catch (GLib.Error ce) {}
                            }
                        }
                    }
                }
            }

            if (!cli_succeeded || !GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                string source_text = read_source_or_fallback (input_path, raw_buffer_fallback);
                string body_html;
                if (fmt == DocumentFormat.CSV || fmt == DocumentFormat.TSV) {
                    char delim = (fmt == DocumentFormat.TSV) ? '\t' : ',';
                    var tbl_sb = new GLib.StringBuilder ("<table>\n");
                    string[] csv_lines = source_text.split ("\n");
                    bool in_head = true;
                    foreach (string rl in csv_lines) {
                        string clean_l = rl.replace ("\r", "");
                        if (clean_l.strip () == "") continue;
                        string[] cells = parse_csv_row (clean_l, delim);
                        tbl_sb.append (in_head ? "<thead><tr>" : "<tr>");
                        string tag = in_head ? "th" : "td";
                        foreach (string c in cells) {
                            tbl_sb.append (@"<$tag>").append (GLib.Markup.escape_text (c.strip ())).append (@"</$tag>");
                        }
                        tbl_sb.append (in_head ? "</tr></thead><tbody>\n" : "</tr>\n");
                        in_head = false;
                    }
                    tbl_sb.append ("</tbody></table>\n");
                    body_html = tbl_sb.str;
                } else if (fmt == DocumentFormat.RSCRIPT || fmt == DocumentFormat.PYSCRIPT || fmt == DocumentFormat.CSS ||
                    fmt == DocumentFormat.BIB || fmt == DocumentFormat.BIBLIOGRAPHY ||
                    fmt == DocumentFormat.TXT || fmt == DocumentFormat.RPROJ) {
                    body_html = "<pre><code>" + GLib.Markup.escape_text (source_text) + "</code></pre>";
                } else {
                    body_html = Adapters.DocumentAdapter.render_html (source_text, fmt);
                }
                string doc_title = GLib.Markup.escape_text (GLib.Path.get_basename (input_path));
                string html = """<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>%s</title>
  <style>
    body {
      font-family: 'Inter', system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
      line-height: 1.6;
      color: #1e293b;
      background: #ffffff;
      max-width: 860px;
      margin: 0 auto;
      padding: 40px 24px;
    }
    h1, h2, h3, h4 { color: #0f172a; margin-top: 1.5em; margin-bottom: 0.5em; font-weight: 700; }
    h1 { font-size: 2.25rem; border-bottom: 1px solid #e2e8f0; padding-bottom: 0.3em; }
    h2 { font-size: 1.75rem; border-bottom: 1px solid #f1f5f9; padding-bottom: 0.2em; }
    p, li { font-size: 1.05rem; }
    pre {
      background: #f8fafc;
      border: 1px solid #e2e8f0;
      border-radius: 8px;
      padding: 16px;
      overflow-x: auto;
      font-family: 'JetBrains Mono', 'Fira Code', monospace;
      font-size: 0.92rem;
    }
    code { font-family: monospace; background: #f1f5f9; padding: 2px 6px; border-radius: 4px; }
    pre code { background: transparent; padding: 0; }
    .badge { display: inline-block; background: #e0f2fe; color: #0284c7; padding: 2px 8px; border-radius: 4px; font-weight: 600; font-size: 0.8rem; }
    .code-chunk-card { background: #f8fafc; border: 1px solid #cbd5e1; border-radius: 8px; margin: 16px 0; overflow: hidden; }
    .code-chunk-header { background: #e2e8f0; padding: 6px 12px; font-size: 12px; font-weight: 600; color: #475569; }
    blockquote { border-left: 4px solid #38bdf8; margin: 16px 0; padding-left: 16px; color: #64748b; }
    table { border-collapse: collapse; width: 100%%; margin: 20px 0; }
    th, td { border: 1px solid #cbd5e1; padding: 8px 12px; text-align: left; }
    th { background: #f1f5f9; font-weight: 600; }
    @media (prefers-color-scheme: dark) {
      body { color: #e2e8f0; background: #0f172a; }
      h1, h2, h3, h4 { color: #f8fafc; border-bottom-color: #334155; }
      pre, .code-chunk-card { background: #1e293b; border-color: #334155; }
      .code-chunk-header { background: #334155; color: #cbd5e1; }
      code { background: #1e293b; }
      th, td { border-color: #334155; }
      th { background: #1e293b; }
    }
    %s
  </style>
</head>
<body>
%s
</body>
</html>""".printf (doc_title, Core.MathChemEngine.get_math_chem_css (), body_html);

                GLib.FileUtils.set_contents (output_path, html);
            }
        }

        /**
         * Exports a document to PDF using Quarto/RMarkdown, Pandoc (with typst/latex/weasyprint engine),
         * or headless LibreOffice via intermediate ODT.
         */
        public static void export_to_pdf (string input_path, string output_path, string? raw_buffer_fallback = null) throws GLib.Error {
            var fmt = DocumentFormat.from_filename (input_path);
            bool cli_succeeded = false;

            string out_dir = GLib.Path.get_dirname (output_path);
            string out_file = GLib.Path.get_basename (output_path);
            ensure_parent_dir (output_path);

            string? temp_src = null;
            string actual_input = materialize_input (input_path, raw_buffer_fallback, out temp_src);
            string src_dir = GLib.Path.get_dirname (actual_input);
            string pandoc_from = resolve_pandoc_from (fmt);

            try {
                if (fmt == DocumentFormat.TEX) {
                    string? engine = null;
                    string[] tex_engines = { "latexmk", "xelatex", "lualatex", "pdflatex", "tectonic" };
                    foreach (var cand in tex_engines) {
                        if (Core.PlatformUtils.is_program_available (cand, src_dir)) {
                            engine = cand;
                            break;
                        }
                    }
                    if (engine != null) {
                        string base_name = GLib.Path.get_basename (actual_input);
                        string stem = base_name;
                        int dot_pos = stem.last_index_of (".");
                        if (dot_pos > 0) stem = stem.substring (0, dot_pos);

                        string tex_log = "";
                        bool tex_ok = false;
                        Gee.HashMap<string, string>? tex_env = null;
                        if (raw_buffer_fallback != null) {
                            string orig_dir = GLib.Path.get_dirname (input_path);
                            if (orig_dir != "" && orig_dir != "." && orig_dir != src_dir) {
                                tex_env = new Gee.HashMap<string, string> ();
                                string cur_texinputs = GLib.Environment.get_variable ("TEXINPUTS") ?? "";
                                string cur_bibinputs = GLib.Environment.get_variable ("BIBINPUTS") ?? "";
                                tex_env.set ("TEXINPUTS", @"$(orig_dir):$(cur_texinputs)");
                                tex_env.set ("BIBINPUTS", @"$(orig_dir):$(cur_bibinputs)");
                            }
                        }

                        string tex_src = "";
                        try { GLib.FileUtils.get_contents (actual_input, out tex_src); } catch (GLib.Error e) {}
                        if (engine == "latexmk") {
                            string latexmk_mode = "-pdf";
                            if (tex_src.contains ("luacode") || tex_src.contains ("\\directlua") || tex_src.contains ("luatexbase")) {
                                latexmk_mode = "-lualatex";
                            } else if (tex_src.contains ("fontspec") || tex_src.contains ("unicode-math") || tex_src.contains ("\\setmainfont")) {
                                latexmk_mode = "-xelatex";
                            }
                            tex_ok = run_tool_process_with_output ("latexmk", { latexmk_mode, "-norc", "-no-shell-escape", "-interaction=nonstopmode", "-file-line-error", base_name }, src_dir, out tex_log, tex_env);
                        } else if (engine == "tectonic") {
                            tex_ok = run_tool_process_with_output ("tectonic", { "--keep-logs", base_name }, src_dir, out tex_log, tex_env);
                        } else {
                            tex_ok = run_tool_process_with_output (engine, { "-no-shell-escape", "-interaction=nonstopmode", "-file-line-error", base_name }, src_dir, out tex_log, tex_env);
                            bool has_bib = has_uncommented_tex_cmd (tex_src, "\\bibliography{") || has_uncommented_tex_cmd (tex_src, "\\addbibresource");
                            if (tex_ok && has_bib) {
                                string bib_tool = (has_uncommented_tex_cmd (tex_src, "\\addbibresource") && !tex_src.contains ("backend=bibtex")) ? "biber" : "bibtex";
                                string bib_log = "";
                                bool bib_ok = run_tool_process_with_output (bib_tool, { stem }, src_dir, out bib_log, tex_env);
                                if (!bib_ok) {
                                    throw new GLib.IOError.FAILED (@"$(bib_tool) failed for '$(stem)': $(bib_log.strip ())");
                                }
                                tex_ok = run_tool_process_with_output (engine, { "-no-shell-escape", "-interaction=nonstopmode", "-file-line-error", base_name }, src_dir, out tex_log, tex_env);
                                if (tex_ok) {
                                    tex_ok = run_tool_process_with_output (engine, { "-no-shell-escape", "-interaction=nonstopmode", "-file-line-error", base_name }, src_dir, out tex_log, tex_env);
                                }
                            }
                            string log_file_path = GLib.Path.build_filename (src_dir, @"$(stem).log");
                            int extra_passes = 0;
                            while (tex_ok && extra_passes < 2 && GLib.FileUtils.test (log_file_path, GLib.FileTest.EXISTS)) {
                                string log_tmp = "";
                                try { GLib.FileUtils.get_contents (log_file_path, out log_tmp); } catch (GLib.Error e) {}
                                if (!log_tmp.contains ("Rerun to get")) break;
                                tex_ok = run_tool_process_with_output (engine, { "-no-shell-escape", "-interaction=nonstopmode", "-file-line-error", base_name }, src_dir, out tex_log, tex_env);
                                extra_passes++;
                            }
                        }

                        string built_pdf = GLib.Path.build_filename (src_dir, @"$(stem).pdf");
                        if (!tex_ok || !GLib.FileUtils.test (built_pdf, GLib.FileTest.EXISTS)) {
                            throw new GLib.IOError.FAILED (@"LaTeX PDF build failed using $(engine).");
                        }

                        if (built_pdf != output_path) {
                            var src_pdf = GLib.File.new_for_path (built_pdf);
                            var dst_pdf = GLib.File.new_for_path (output_path);
                            src_pdf.copy (dst_pdf, GLib.FileCopyFlags.OVERWRITE, null, null);
                        }
                        return;
                    }
                    GLib.message ("No LaTeX toolchain found; falling back to Pandoc/native PDF renderer for .tex.");
                }

                // Stage 1: Try Quarto / RMarkdown direct PDF render if notebook
                if ((fmt == DocumentFormat.QMD || fmt == DocumentFormat.IPYNB) &&
                    Core.PlatformUtils.is_program_available ("quarto", src_dir)) {
                    string quarto_log = "";
                    cli_succeeded = run_tool_process_with_output ("quarto", { "render", actual_input, "--to", "pdf", "--output", out_file }, src_dir, out quarto_log)
                                    && move_quarto_output_if_needed (src_dir, out_file, output_path);

                    if (!cli_succeeded) {
                        // If LaTeX/TinyTeX failed (e.g. offline), try Quarto's built-in Typst PDF backend
                        if (Core.PlatformUtils.is_program_available ("typst", src_dir)) {
                            string typst_log = "";
                            cli_succeeded = run_tool_process_with_output ("quarto", { "render", actual_input, "--to", "typst", "--output", out_file }, src_dir, out typst_log)
                                            && move_quarto_output_if_needed (src_dir, out_file, output_path);
                        }

                        if (!cli_succeeded && quarto_log != "") {
                            GLib.warning ("Quarto PDF render failed: %s", quarto_log);
                        }
                    }
                } else if (fmt == DocumentFormat.RMD &&
                           Core.PlatformUtils.is_program_available ("Rscript", src_dir)) {
                    string r_expr = "if (requireNamespace('rmarkdown', quietly=TRUE)) rmarkdown::render('%s', output_format = 'pdf_document', output_file = '%s', quiet = TRUE) else stop('no rmarkdown')".printf (
                        escape_r_single_quoted (actual_input),
                        escape_r_single_quoted (output_path)
                    );
                    cli_succeeded = run_tool_process ("Rscript", { "-e", r_expr }, src_dir);
                }

                // Stage 2: Try Pandoc with detected PDF engines
                if (!cli_succeeded && Core.PlatformUtils.is_program_available ("pandoc", src_dir)) {
                    string[] pdf_engines = { "typst", "weasyprint", "xelatex", "pdflatex", "lualatex", "wkhtmltopdf" };
                    string? detected_engine = null;
                    foreach (var eng in pdf_engines) {
                        if (Core.PlatformUtils.is_program_available (eng, src_dir)) {
                            detected_engine = eng;
                            break;
                        }
                    }

                    if (detected_engine != null) {
                        cli_succeeded = run_tool_process ("pandoc", { actual_input, "-f", pandoc_from, @"--pdf-engine=$detected_engine", "--standalone", "-o", output_path }, src_dir);
                    } else {
                        cli_succeeded = run_tool_process ("pandoc", { actual_input, "-f", pandoc_from, "--standalone", "-o", output_path }, src_dir);
                    }
                }

                // Stage 3: High-fidelity LibreOffice headless fallback (direct for RTF, via ODT otherwise)
                if (!cli_succeeded || !GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                    string? soffice_bin = Core.PlatformUtils.find_program ("soffice", src_dir)
                        ?? Core.PlatformUtils.find_program ("libreoffice", src_dir);

                    if (soffice_bin != null) {
                        if (fmt == DocumentFormat.RTF) {
                            cli_succeeded = convert_with_libreoffice (soffice_bin, actual_input, "pdf", out_dir, output_path);
                        } else {
                            string tmp_odt = GLib.Path.build_filename (
                                Core.PlatformUtils.get_shared_cache_dir ("tmp"),
                                @"imladris_pdf_$(GLib.Random.next_int ()).odt"
                            );
                            export_to_odt (actual_input, tmp_odt, raw_buffer_fallback);
                            if (GLib.FileUtils.test (tmp_odt, GLib.FileTest.EXISTS)) {
                                cli_succeeded = convert_with_libreoffice (soffice_bin, tmp_odt, "pdf", out_dir, output_path);
                                GLib.FileUtils.remove (tmp_odt);
                            }
                        }
                    }
                }
            } finally {
                if (temp_src != null) {
                    if (GLib.FileUtils.test (temp_src, GLib.FileTest.EXISTS)) {
                        GLib.FileUtils.remove (temp_src);
                    }
                    if (temp_src.has_suffix (".tex")) {
                        string t_dir = GLib.Path.get_dirname (temp_src);
                        string t_base = GLib.Path.get_basename (temp_src);
                        string t_stem = t_base.substring (0, t_base.length - 4);
                        foreach (string aux_ext in new string[] { ".pdf", ".aux", ".log", ".bbl", ".blg", ".out", ".toc", ".bcf", ".run.xml" }) {
                            string aux_p = GLib.Path.build_filename (t_dir, t_stem + aux_ext);
                            if (aux_p != output_path && GLib.FileUtils.test (aux_p, GLib.FileTest.EXISTS)) {
                                GLib.FileUtils.remove (aux_p);
                            }
                        }
                    } else if (temp_src.has_suffix (".qmd") || temp_src.has_suffix (".rmd") || temp_src.has_suffix (".Rmd")) {
                        string t_dir = GLib.Path.get_dirname (temp_src);
                        string t_base = GLib.Path.get_basename (temp_src);
                        int dot = t_base.last_index_of (".");
                        if (dot > 0) {
                            string files_dir = GLib.Path.build_filename (t_dir, t_base.substring (0, dot) + "_files");
                            if (GLib.FileUtils.test (files_dir, GLib.FileTest.IS_DIR)) {
                                try {
                                    var df = GLib.File.new_for_path (files_dir);
                                    var en = df.enumerate_children ("standard::name", GLib.FileQueryInfoFlags.NONE, null);
                                    GLib.FileInfo? info;
                                    while ((info = en.next_file (null)) != null) {
                                        GLib.FileUtils.remove (GLib.Path.build_filename (files_dir, info.get_name ()));
                                    }
                                    GLib.DirUtils.remove (files_dir);
                                } catch (GLib.Error ce) {}
                            }
                        }
                    }
                }
            }

            if (!cli_succeeded || !GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                string source_text = read_source_or_fallback (input_path, raw_buffer_fallback);
                build_native_pdf_document (source_text, output_path, fmt);
            }
        }

        /**
         * Exports a source document (.md, .Rmd, .qmd, .ipynb, .rtf, etc.) to Rich Text Format (.rtf).
         * Passes through existing RTF content directly, or uses Pandoc / LibreOffice, falling back
         * to the built-in native RTF 1.0 generator so RTF export always succeeds offline.
         */
        public static void export_to_rtf (string input_path, string output_path, string? raw_buffer_fallback = null) throws GLib.Error {
            var fmt = DocumentFormat.from_filename (input_path);
            bool cli_succeeded = false;

            string out_dir = GLib.Path.get_dirname (output_path);
            ensure_parent_dir (output_path);

            if (fmt == DocumentFormat.RTF) {
                string rtf_text = read_source_or_fallback (input_path, raw_buffer_fallback);
                if (rtf_text.strip ().has_prefix ("{\\rtf")) {
                    GLib.FileUtils.set_contents (output_path, rtf_text);
                    return;
                }
            }

            string? temp_src = null;
            string actual_input = materialize_input (input_path, raw_buffer_fallback, out temp_src);
            string src_dir = GLib.Path.get_dirname (actual_input);
            string pandoc_from = resolve_pandoc_from (fmt);

            try {
                if (Core.PlatformUtils.is_program_available ("pandoc", src_dir)) {
                    cli_succeeded = run_tool_process ("pandoc", { actual_input, "-f", pandoc_from, "-t", "rtf", "--standalone", "-o", output_path }, src_dir);
                }

                if (!cli_succeeded || !GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                    string? soffice_bin = Core.PlatformUtils.find_program ("soffice", src_dir)
                        ?? Core.PlatformUtils.find_program ("libreoffice", src_dir);

                    if (soffice_bin != null) {
                        string tmp_odt = GLib.Path.build_filename (
                            Core.PlatformUtils.get_shared_cache_dir ("tmp"),
                            @"imladris_rtf_$(GLib.Random.next_int ()).odt"
                        );
                        export_to_odt (actual_input, tmp_odt, raw_buffer_fallback);
                        if (GLib.FileUtils.test (tmp_odt, GLib.FileTest.EXISTS)) {
                            cli_succeeded = convert_with_libreoffice (soffice_bin, tmp_odt, "rtf", out_dir, output_path);
                            GLib.FileUtils.remove (tmp_odt);
                        }
                    }
                }
            } finally {
                if (temp_src != null) {
                    if (GLib.FileUtils.test (temp_src, GLib.FileTest.EXISTS)) {
                        GLib.FileUtils.remove (temp_src);
                    }
                    if (temp_src.has_suffix (".tex")) {
                        string t_dir = GLib.Path.get_dirname (temp_src);
                        string t_base = GLib.Path.get_basename (temp_src);
                        string t_stem = t_base.substring (0, t_base.length - 4);
                        foreach (string aux_ext in new string[] { ".pdf", ".aux", ".log", ".bbl", ".blg", ".out", ".toc", ".bcf", ".run.xml" }) {
                            string aux_p = GLib.Path.build_filename (t_dir, t_stem + aux_ext);
                            if (aux_p != output_path && GLib.FileUtils.test (aux_p, GLib.FileTest.EXISTS)) {
                                GLib.FileUtils.remove (aux_p);
                            }
                        }
                    } else if (temp_src.has_suffix (".qmd") || temp_src.has_suffix (".rmd") || temp_src.has_suffix (".Rmd")) {
                        string t_dir = GLib.Path.get_dirname (temp_src);
                        string t_base = GLib.Path.get_basename (temp_src);
                        int dot = t_base.last_index_of (".");
                        if (dot > 0) {
                            string files_dir = GLib.Path.build_filename (t_dir, t_base.substring (0, dot) + "_files");
                            if (GLib.FileUtils.test (files_dir, GLib.FileTest.IS_DIR)) {
                                try {
                                    var df = GLib.File.new_for_path (files_dir);
                                    var en = df.enumerate_children ("standard::name", GLib.FileQueryInfoFlags.NONE, null);
                                    GLib.FileInfo? info;
                                    while ((info = en.next_file (null)) != null) {
                                        GLib.FileUtils.remove (GLib.Path.build_filename (files_dir, info.get_name ()));
                                    }
                                    GLib.DirUtils.remove (files_dir);
                                } catch (GLib.Error ce) {}
                            }
                        }
                    }
                }
            }

            if (!cli_succeeded || !GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS)) {
                string source_text = read_source_or_fallback (input_path, raw_buffer_fallback);
                build_native_rtf_document (source_text, output_path, fmt);
            }
        }

        private static ExportService? _instance = null;

        public static ExportService get_default () {
            if (_instance == null) {
                _instance = new ExportService ();
            }
            return _instance;
        }

        public string last_error_message { get; private set; default = ""; }

        public async bool export_document_async (string input_path, string output_path, string format_target, string? raw_buffer = null) {
            string ext_label = format_target.up ();
            string src_path = input_path;

            string? raw_text = raw_buffer != null
                ? raw_buffer
                : (GLib.FileUtils.test (input_path, GLib.FileTest.EXISTS) ? read_source_or_fallback (input_path, null) : null);
            bool ok = false;
            string err_msg = "";
            last_error_message = "";

            GLib.SourceFunc callback = export_document_async.callback;
            new GLib.Thread<void*> ("imladris-export-worker", () => {
                try {
                    string target = format_target.down ();
                    if (target == "odp") {
                        export_to_odp (src_path, output_path, raw_text);
                    } else if (target == "pptx") {
                        export_to_pptx (src_path, output_path, raw_text);
                    } else if (target == "ppt") {
                        export_to_ppt (src_path, output_path, raw_text);
                    } else if (target == "html" || target == "htm") {
                        export_to_html (src_path, output_path, raw_text);
                    } else if (target == "pdf") {
                        export_to_pdf (src_path, output_path, raw_text);
                    } else if (target == "rtf") {
                        export_to_rtf (src_path, output_path, raw_text);
                    } else if (target == "docx") {
                        export_to_docx (src_path, output_path, raw_text);
                    } else {
                        export_to_odt (src_path, output_path, raw_text);
                    }
                    ok = GLib.FileUtils.test (output_path, GLib.FileTest.EXISTS);
                    if (!ok) {
                        err_msg = @"Export completed without producing $(GLib.Path.get_basename (output_path))";
                    }
                } catch (GLib.Error e) {
                    err_msg = e.message;
                    ok = false;
                }
                GLib.Idle.add ((owned) callback);
                return null;
            });
            yield;

            if (!ok && err_msg != "") {
                last_error_message = err_msg;
                GLib.warning ("Export to %s failed: %s", ext_label, err_msg);
            }
            return ok;
        }

        private static void ensure_parent_dir (string file_path) throws GLib.Error {
            string? parent = GLib.Path.get_dirname (file_path);
            if (parent != null && parent != "") {
                var dir = GLib.File.new_for_path (parent);
                if (!dir.query_exists ()) {
                    dir.make_directory_with_parents (null);
                }
            }
        }

        private static string read_source_or_fallback (string input_path, string? fallback) {
            if (GLib.FileUtils.test (input_path, GLib.FileTest.EXISTS)) {
                try {
                    string content;
                    GLib.FileUtils.get_contents (input_path, out content);
                    var fmt = DocumentFormat.from_filename (input_path);
                    return Adapters.DocumentAdapter.load_to_editor_buffer (content, fmt);
                } catch (GLib.FileError e) {
                    // Use fallback
                }
            }
            return fallback ?? "";
        }

        private static GLib.Regex? cached_html_style_re = null;
        private static GLib.Regex? cached_html_script_re = null;
        private static GLib.Regex? cached_html_block_re = null;
        private static GLib.Regex? cached_html_tag_re = null;
        private static GLib.Mutex export_regex_mutex;

        private static string normalize_source_for_native_export (string source_text, DocumentFormat fmt) {
            string trimmed = source_text.strip ();
            if (fmt == DocumentFormat.RTF || trimmed.has_prefix ("{\\rtf")) {
                return Core.RtfCodec.rtf_to_plain_text (source_text);
            }
            if (fmt == DocumentFormat.HTML || trimmed.down ().has_prefix ("<!doctype html") || trimmed.down ().has_prefix ("<html")) {
                string cleaned = source_text;
                try {
                    export_regex_mutex.lock ();
                    try {
                        if (cached_html_style_re == null) cached_html_style_re = new GLib.Regex ("<style[^>]*>.*?</style>", GLib.RegexCompileFlags.CASELESS | GLib.RegexCompileFlags.DOTALL);
                        if (cached_html_script_re == null) cached_html_script_re = new GLib.Regex ("<script[^>]*>.*?</script>", GLib.RegexCompileFlags.CASELESS | GLib.RegexCompileFlags.DOTALL);
                        if (cached_html_block_re == null) cached_html_block_re = new GLib.Regex ("</?(p|div|br|li|h[1-6]|tr)[^>]*>", GLib.RegexCompileFlags.CASELESS);
                        if (cached_html_tag_re == null) cached_html_tag_re = new GLib.Regex ("<[^>]+>");
                    } finally {
                        export_regex_mutex.unlock ();
                    }
                    cleaned = cached_html_style_re.replace (cleaned, -1, 0, "");
                    cleaned = cached_html_script_re.replace (cleaned, -1, 0, "");
                    cleaned = cached_html_block_re.replace (cleaned, -1, 0, "\n");
                    cleaned = cached_html_tag_re.replace (cleaned, -1, 0, "");
                } catch (GLib.RegexError e) {}
                return cleaned
                    .replace ("&nbsp;", " ")
                    .replace ("&amp;", "&")
                    .replace ("&lt;", "<")
                    .replace ("&gt;", ">")
                    .replace ("&quot;", "\"")
                    .replace ("&#39;", "'")
                    .strip ();
            }
            if (fmt == DocumentFormat.TEX) {
                var sb = new GLib.StringBuilder ();
                bool in_body = !source_text.contains ("\\begin{document}");
                foreach (string raw_line in source_text.split ("\n")) {
                    string t = raw_line.strip ();
                    if (t.contains ("\\begin{document}")) {
                        in_body = true;
                        continue;
                    }
                    if (t.contains ("\\end{document}")) {
                        break;
                    }
                    if (!in_body) {
                        if (t.has_prefix ("\\title{") && t.has_suffix ("}")) {
                            sb.append_printf ("# %s\n\n", t.substring (7, t.length - 8));
                        }
                        continue;
                    }
                    if (t == "\\maketitle" || t == "\\tableofcontents") continue;
                    if (t.has_prefix ("\\section{") && t.has_suffix ("}")) {
                        sb.append_printf ("# %s\n", t.substring (9, t.length - 10));
                    } else if (t.has_prefix ("\\subsection{") && t.has_suffix ("}")) {
                        sb.append_printf ("## %s\n", t.substring (12, t.length - 13));
                    } else if (t.has_prefix ("\\subsubsection{") && t.has_suffix ("}")) {
                        sb.append_printf ("### %s\n", t.substring (15, t.length - 16));
                    } else if (t.has_prefix ("\\item ")) {
                        sb.append_printf ("- %s\n", t.substring (6));
                    } else if (t == "\\begin{itemize}" || t == "\\end{itemize}" || t == "\\begin{enumerate}" || t == "\\end{enumerate}") {
                        continue;
                    } else {
                        sb.append (raw_line).append ("\n");
                    }
                }
                return sb.str;
            }
            return source_text;
        }

        private static void build_native_pdf_document (string source_text, string output_path, DocumentFormat fmt = DocumentFormat.MD) throws GLib.Error {
            string markdown_source = normalize_source_for_native_export (source_text, fmt);
            Core.FrontmatterData? meta;
            string body;
            Core.FrontmatterParser.split_frontmatter (markdown_source, out meta, out body);

            string? title = (meta != null && meta.title != null && meta.title.strip () != "") ? meta.title.strip () : null;
            string? author = (meta != null && meta.author != null && meta.author.strip () != "") ? meta.author.strip () : null;
            string? date = (meta != null && meta.date != null && meta.date.strip () != "") ? meta.date.strip () : null;

            imladris_export_render_pdf (output_path, title, author, date, body);
        }

        /**
         * Standards-compliant OASIS OpenDocument Text (.odt) ZIP container generator.
         */
        private static void build_oasis_odt_container (string source_text, string output_path, DocumentFormat fmt = DocumentFormat.MD) throws GLib.Error {
            string markdown_source = normalize_source_for_native_export (source_text, fmt);
            Core.FrontmatterData? meta;
            string body;
            Core.FrontmatterParser.split_frontmatter (markdown_source, out meta, out body);

            var body_xml = new GLib.StringBuilder ();
            if (meta != null && meta.title != null && meta.title.strip () != "") {
                body_xml.append_printf (
                    "<text:h text:style-name=\"Heading_20_1\" text:outline-level=\"1\">%s</text:h>\n",
                    GLib.Markup.escape_text (meta.title.strip ())
                );
            }
            if (meta != null && meta.author != null && meta.author.strip () != "") {
                body_xml.append_printf (
                    "<text:p text:style-name=\"Quotations\">%s</text:p>\n",
                    GLib.Markup.escape_text (meta.author.strip ())
                );
            }

            bool in_code = false;
            foreach (string raw_line in body.split ("\n")) {
                string line = raw_line.strip ();
                if (line.has_prefix ("```")) {
                    in_code = !in_code;
                    continue;
                }
                if (in_code) {
                    body_xml.append_printf (
                        "<text:p text:style-name=\"Preformatted_20_Text\">%s</text:p>\n",
                        GLib.Markup.escape_text (raw_line)
                    );
                    continue;
                }
                if (line == "") continue;
                if (line.has_prefix ("### ")) {
                    body_xml.append_printf (
                        "<text:h text:style-name=\"Heading_20_3\" text:outline-level=\"3\">%s</text:h>\n",
                        GLib.Markup.escape_text (line.substring (4))
                    );
                } else if (line.has_prefix ("## ")) {
                    body_xml.append_printf (
                        "<text:h text:style-name=\"Heading_20_2\" text:outline-level=\"2\">%s</text:h>\n",
                        GLib.Markup.escape_text (line.substring (3))
                    );
                } else if (line.has_prefix ("# ")) {
                    body_xml.append_printf (
                        "<text:h text:style-name=\"Heading_20_1\" text:outline-level=\"1\">%s</text:h>\n",
                        GLib.Markup.escape_text (line.substring (2))
                    );
                } else if (line.has_prefix ("> ")) {
                    body_xml.append_printf (
                        "<text:p text:style-name=\"Quotations\">%s</text:p>\n",
                        GLib.Markup.escape_text (line.substring (2))
                    );
                } else if (line.has_prefix ("- ") || line.has_prefix ("* ")) {
                    body_xml.append_printf (
                        "<text:p text:style-name=\"Standard\">• %s</text:p>\n",
                        GLib.Markup.escape_text (line.substring (2))
                    );
                } else {
                    body_xml.append_printf (
                        "<text:p text:style-name=\"Standard\">%s</text:p>\n",
                        GLib.Markup.escape_text (raw_line)
                    );
                }
            }

            string content_xml = """<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
  xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
  xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
  office:version="1.2">
  <office:body>
    <office:text>
%s    </office:text>
  </office:body>
</office:document-content>
""".printf (body_xml.str);

            package_oasis_zip (
                "application/vnd.oasis.opendocument.text",
                content_xml,
                output_path
            );
        }

        /**
         * Standards-compliant OASIS OpenDocument Presentation (.odp) ZIP container generator.
         */
        private static void build_oasis_odp_container (string source_text, string output_path, DocumentFormat fmt = DocumentFormat.MD) throws GLib.Error {
            string markdown_source = normalize_source_for_native_export (source_text, fmt);
            Core.FrontmatterData? meta;
            string body;
            Core.FrontmatterParser.split_frontmatter (markdown_source, out meta, out body);

            var pages_xml = new GLib.StringBuilder ();
            int slide_num = 0;

            string[] lines = body.split ("\n");
            string current_title = (meta != null && meta.title != null && meta.title.strip () != "")
                ? meta.title.strip ()
                : "Slide 1";
            var current_bullets = new GLib.StringBuilder ();
            bool in_code = false;

            foreach (string raw_line in lines) {
                string trimmed = raw_line.strip ();
                if (trimmed.has_prefix ("```")) {
                    in_code = !in_code;
                    continue;
                }
                if (!in_code && (trimmed == "---" || trimmed.has_prefix ("# ") || trimmed.has_prefix ("## "))) {
                    if (slide_num > 0 || current_bullets.len > 0) {
                        slide_num++;
                        append_odp_slide (pages_xml, slide_num, current_title, current_bullets.str);
                        current_bullets.truncate (0);
                    }
                    if (trimmed.has_prefix ("## ")) {
                        current_title = trimmed.substring (3).strip ();
                    } else if (trimmed.has_prefix ("# ")) {
                        current_title = trimmed.substring (2).strip ();
                    } else {
                        current_title = @"Slide $(slide_num + 1)";
                    }
                    continue;
                }
                if (trimmed != "") {
                    string clean_item = (trimmed.has_prefix ("- ") || trimmed.has_prefix ("* "))
                        ? trimmed.substring (2).strip ()
                        : trimmed;
                    current_bullets.append_printf (
                        "          <text:p>%s</text:p>\n",
                        GLib.Markup.escape_text (clean_item)
                    );
                }
            }

            slide_num++;
            append_odp_slide (pages_xml, slide_num, current_title, current_bullets.str);

            string content_xml = """<?xml version="1.0" encoding="UTF-8"?>
<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
  xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0"
  xmlns:presentation="urn:oasis:names:tc:opendocument:xmlns:presentation:1.0"
  xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0"
  xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0"
  office:version="1.2">
  <office:body>
    <office:presentation>
%s    </office:presentation>
  </office:body>
</office:document-content>
""".printf (pages_xml.str);

            package_oasis_zip (
                "application/vnd.oasis.opendocument.presentation",
                content_xml,
                output_path
            );
        }

        private static void append_odp_slide (GLib.StringBuilder sb, int index, string title, string body_paragraphs) {
            sb.append_printf ("      <draw:page draw:name=\"page%d\" draw:master-page-name=\"Default\">\n", index);
            sb.append ("        <draw:frame presentation:class=\"title\" svg:x=\"2cm\" svg:y=\"1.5cm\" svg:width=\"24cm\" svg:height=\"3cm\">\n");
            sb.append ("          <draw:text-box>\n");
            sb.append_printf ("            <text:p>%s</text:p>\n", GLib.Markup.escape_text (title));
            sb.append ("          </draw:text-box>\n");
            sb.append ("        </draw:frame>\n");
            sb.append ("        <draw:frame presentation:class=\"outline\" svg:x=\"2cm\" svg:y=\"5cm\" svg:width=\"24cm\" svg:height=\"12cm\">\n");
            sb.append ("          <draw:text-box>\n");
            sb.append (body_paragraphs);
            sb.append ("          </draw:text-box>\n");
            sb.append ("        </draw:frame>\n");
            sb.append ("      </draw:page>\n");
        }

        private static bool convert_with_libreoffice (string soffice_bin, string input_file, string target_ext, string out_dir, string output_path) {
            string lo_profile = "";
            try {
                lo_profile = GLib.DirUtils.make_tmp ("imladris_lo_prof_XXXXXX");
                string user_inst = "-env:UserInstallation=" + GLib.Filename.to_uri (lo_profile);
                string[] raw_lo_argv = { soffice_bin, user_inst, "--headless", "--convert-to", target_ext, input_file, "--outdir", out_dir };
                string[] lo_argv = Core.PlatformUtils.build_host_command (raw_lo_argv, out_dir);
                var lo_proc = new GLib.Subprocess.newv (lo_argv, GLib.SubprocessFlags.STDOUT_SILENCE | GLib.SubprocessFlags.STDERR_SILENCE);
                if (lo_proc.wait_check ()) {
                    string converted_name = GLib.Path.get_basename (input_file);
                    int dot_idx = converted_name.last_index_of_char ('.');
                    if (dot_idx > 0) {
                        converted_name = converted_name.substring (0, dot_idx) + "." + target_ext;
                    } else {
                        converted_name = converted_name + "." + target_ext;
                    }
                    string converted_path = GLib.Path.build_filename (out_dir, converted_name);
                    if (GLib.FileUtils.test (converted_path, GLib.FileTest.EXISTS)) {
                        var src_f = GLib.File.new_for_path (converted_path);
                        var dst_f = GLib.File.new_for_path (output_path);
                        src_f.move (dst_f, GLib.FileCopyFlags.OVERWRITE, null, null);
                        return true;
                    }
                }
            } catch (GLib.Error e) {
                GLib.debug ("LibreOffice conversion to %s failed: %s", target_ext, e.message);
            } finally {
                if (lo_profile != "" && GLib.FileUtils.test (lo_profile, GLib.FileTest.IS_DIR)) {
                    Core.PlatformUtils.delete_directory_recursive (GLib.File.new_for_path (lo_profile));
                }
            }
            return false;
        }

        private static void package_oasis_zip (string mimetype, string content_xml, string output_path) throws GLib.Error {
            string styles_xml = """<?xml version="1.0" encoding="UTF-8"?>
<office:document-styles xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0"
  xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0"
  xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0"
  office:version="1.2">
  <office:styles>
    <style:style style:name="Standard" style:family="paragraph" style:class="text">
      <style:paragraph-properties fo:margin-top="0cm" fo:margin-bottom="0.212cm" fo:line-height="115%%"/>
      <style:text-properties fo:font-size="11pt" style:font-name="Liberation Sans"/>
    </style:style>
    <style:style style:name="Heading_20_1" style:display-name="Heading 1" style:family="paragraph" style:parent-style-name="Standard">
      <style:paragraph-properties fo:margin-top="0.423cm" fo:margin-bottom="0.212cm" fo:keep-with-next="always"/>
      <style:text-properties fo:font-size="18pt" fo:font-weight="bold"/>
    </style:style>
    <style:style style:name="Heading_20_2" style:display-name="Heading 2" style:family="paragraph" style:parent-style-name="Standard">
      <style:paragraph-properties fo:margin-top="0.353cm" fo:margin-bottom="0.176cm" fo:keep-with-next="always"/>
      <style:text-properties fo:font-size="15pt" fo:font-weight="bold"/>
    </style:style>
    <style:style style:name="Heading_20_3" style:display-name="Heading 3" style:family="paragraph" style:parent-style-name="Standard">
      <style:paragraph-properties fo:margin-top="0.282cm" fo:margin-bottom="0.141cm" fo:keep-with-next="always"/>
      <style:text-properties fo:font-size="13pt" fo:font-weight="bold"/>
    </style:style>
    <style:style style:name="Preformatted_20_Text" style:display-name="Preformatted Text" style:family="paragraph" style:parent-style-name="Standard">
      <style:paragraph-properties fo:margin-left="0.3cm" fo:margin-right="0.3cm" fo:background-color="#f8fafc" fo:padding="0.15cm"/>
      <style:text-properties fo:font-size="9.5pt" style:font-name="Liberation Mono"/>
    </style:style>
    <style:style style:name="Quotations" style:family="paragraph" style:parent-style-name="Standard">
      <style:paragraph-properties fo:margin-left="0.8cm" fo:margin-right="0.5cm"/>
      <style:text-properties fo:font-style="italic" fo:color="#475569"/>
    </style:style>
  </office:styles>
  <office:master-styles>
    <style:master-page style:name="Default"/>
  </office:master-styles>
</office:document-styles>
""";

            string manifest_xml = """<?xml version="1.0" encoding="UTF-8"?>
<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2">
  <manifest:file-entry manifest:full-path="/" manifest:media-type="%s"/>
  <manifest:file-entry manifest:full-path="content.xml" manifest:media-type="text/xml"/>
  <manifest:file-entry manifest:full-path="styles.xml" manifest:media-type="text/xml"/>
</manifest:manifest>
""".printf (mimetype);

            imladris_export_write_oasis_zip (output_path, mimetype, content_xml, styles_xml, manifest_xml);
        }

        /**
         * Standards-compliant RTF 1.0 generator fallback when Pandoc/LibreOffice are absent.
         */
        private static void build_native_rtf_document (string source_text, string output_path, DocumentFormat fmt = DocumentFormat.MD) throws GLib.Error {
            string markdown_source = normalize_source_for_native_export (source_text, fmt);
            Core.FrontmatterData? meta;
            string body;
            Core.FrontmatterParser.split_frontmatter (markdown_source, out meta, out body);

            var rtf = new GLib.StringBuilder ();
            rtf.append ("{\\rtf1\\ansi\\ansicpg1252\\deff0\\nouicompat\n");
            rtf.append ("{\\fonttbl{\\f0\\fswiss\\fcharset0 Liberation Sans;}{\\f1\\fmodern\\fcharset0 Liberation Mono;}}\n");
            rtf.append ("\\viewkind4\\uc1\\pard\\sa160\\sl276\\slmult1\\f0\\fs22\n");

            if (meta != null && meta.title != null && meta.title.strip () != "") {
                rtf.append_printf ("\\pard\\sa200\\b\\fs36 %s\\b0\\fs22\\par\n", escape_rtf_text (meta.title.strip ()));
            }
            if (meta != null && meta.author != null && meta.author.strip () != "") {
                rtf.append_printf ("\\pard\\sa160\\i %s\\i0\\par\n", escape_rtf_text (meta.author.strip ()));
            }

            bool in_code = false;
            foreach (string raw_line in body.split ("\n")) {
                string trimmed = raw_line.strip ();
                if (trimmed.has_prefix ("```")) {
                    in_code = !in_code;
                    continue;
                }
                if (in_code) {
                    rtf.append_printf ("\\pard\\sa40\\f1\\fs20 %s\\f0\\fs22\\par\n", escape_rtf_text (raw_line));
                    continue;
                }
                if (trimmed == "") {
                    continue;
                }
                if (trimmed.has_prefix ("#### ")) {
                    rtf.append_printf ("\\pard\\sa100\\b\\fs24 %s\\b0\\fs22\\par\n", escape_rtf_text (trimmed.substring (5)));
                } else if (trimmed.has_prefix ("### ")) {
                    rtf.append_printf ("\\pard\\sa120\\b\\fs26 %s\\b0\\fs22\\par\n", escape_rtf_text (trimmed.substring (4)));
                } else if (trimmed.has_prefix ("## ")) {
                    rtf.append_printf ("\\pard\\sa140\\b\\fs30 %s\\b0\\fs22\\par\n", escape_rtf_text (trimmed.substring (3)));
                } else if (trimmed.has_prefix ("# ")) {
                    rtf.append_printf ("\\pard\\sa180\\b\\fs34 %s\\b0\\fs22\\par\n", escape_rtf_text (trimmed.substring (2)));
                } else if (trimmed.has_prefix ("> ")) {
                    rtf.append_printf ("\\pard\\li360\\sa120\\i %s\\i0\\par\n", escape_rtf_text (trimmed.substring (2)));
                } else if (trimmed.has_prefix ("- ") || trimmed.has_prefix ("* ")) {
                    rtf.append_printf ("\\pard\\li360\\sa80 \\bullet  %s\\par\n", escape_rtf_text (trimmed.substring (2)));
                } else {
                    rtf.append_printf ("\\pard\\sa120 %s\\par\n", escape_rtf_text (raw_line));
                }
            }

            rtf.append ("}\n");
            GLib.FileUtils.set_contents (output_path, rtf.str);
        }

        private static string[] parse_csv_row (string line, char delim) {
            var fields = new Gee.ArrayList<string> ();
            var cur = new GLib.StringBuilder ();
            bool in_quotes = false;
            for (int i = 0; i < line.length; i++) {
                char c = line[i];
                if (c == '"') {
                    if (in_quotes && i + 1 < line.length && line[i + 1] == '"') {
                        cur.append_c ('"');
                        i++;
                    } else {
                        in_quotes = !in_quotes;
                    }
                } else if (c == delim && !in_quotes) {
                    fields.add (cur.str);
                    cur.truncate (0);
                } else {
                    cur.append_c (c);
                }
            }
            fields.add (cur.str);
            return fields.to_array ();
        }

        private static bool has_uncommented_tex_cmd (string tex_src, string cmd) {
            foreach (string raw_line in tex_src.split ("\n")) {
                string trimmed = raw_line.strip ();
                if (trimmed.has_prefix ("%")) continue;
                int pct = trimmed.index_of ("%");
                string active = (pct >= 0) ? trimmed.substring (0, pct) : trimmed;
                if (active.contains (cmd)) return true;
            }
            return false;
        }

        private static string escape_rtf_text (string text) {
            var sb = new GLib.StringBuilder ();
            int idx = 0;
            unichar c;
            while (text.get_next_char (ref idx, out c)) {
                if (c == '\\' || c == '{' || c == '}') {
                    sb.append_c ('\\');
                    sb.append_unichar (c);
                } else if (c < 128) {
                    sb.append_unichar (c);
                } else if (c <= 32767) {
                    sb.append_printf ("\\u%d?", (int) c);
                } else {
                    sb.append_printf ("\\u%d?", (int) c - 65536);
                }
            }
            return sb.str;
        }

        private class SlideEntry {
            public string title;
            public Gee.ArrayList<string> lines = new Gee.ArrayList<string> ();
            public SlideEntry (string title) {
                this.title = title;
            }
        }

        private static Gee.ArrayList<SlideEntry> parse_presentation_slides (
            string source_text,
            DocumentFormat fmt,
            out string? deck_title,
            out string? deck_author
        ) {
            string markdown_source = normalize_source_for_native_export (source_text, fmt);
            Core.FrontmatterData? meta;
            string body;
            Core.FrontmatterParser.split_frontmatter (markdown_source, out meta, out body);

            deck_title = (meta != null && meta.title != null && meta.title.strip () != "")
                ? meta.title.strip ()
                : "Imladris Presentation";
            deck_author = (meta != null && meta.author != null && meta.author.strip () != "")
                ? meta.author.strip ()
                : "Imladris";

            var slides = new Gee.ArrayList<SlideEntry> ();
            var current = new SlideEntry (deck_title);
            bool in_code = false;

            foreach (string raw_line in body.split ("\n")) {
                string trimmed = raw_line.strip ();
                if (trimmed.has_prefix ("```")) {
                    in_code = !in_code;
                    continue;
                }
                if (!in_code && (trimmed == "---" || trimmed.has_prefix ("# ") || trimmed.has_prefix ("## "))) {
                    if (slides.size > 0 || current.lines.size > 0) {
                        slides.add (current);
                    }
                    string next_title = (trimmed.has_prefix ("## "))
                        ? trimmed.substring (3).strip ()
                        : (trimmed.has_prefix ("# ")
                            ? trimmed.substring (2).strip ()
                            : @"Slide $(slides.size + 1)");
                    current = new SlideEntry (next_title);
                    continue;
                }
                if (trimmed != "") {
                    string clean_item = (trimmed.has_prefix ("- ") || trimmed.has_prefix ("* "))
                        ? trimmed.substring (2).strip ()
                        : trimmed;
                    current.lines.add (clean_item);
                }
            }
            if (slides.size == 0 || current.lines.size > 0 || current.title != deck_title) {
                slides.add (current);
            }
            return slides;
        }

        /**
         * Standards-compliant OOXML PowerPoint (.pptx) ZIP container generator.
         */
        private static void build_ooxml_pptx_container (string source_text, string output_path, DocumentFormat fmt = DocumentFormat.MD) throws GLib.Error {
            string? deck_title;
            string? deck_author;
            var slides = parse_presentation_slides (source_text, fmt, out deck_title, out deck_author);

            var names = new Gee.ArrayList<string> ();
            var contents = new Gee.ArrayList<string> ();

            var ct = new GLib.StringBuilder ();
            ct.append ("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n");
            ct.append ("<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">\n");
            ct.append ("  <Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>\n");
            ct.append ("  <Default Extension=\"xml\" ContentType=\"application/xml\"/>\n");
            ct.append ("  <Override PartName=\"/ppt/presentation.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml\"/>\n");
            ct.append ("  <Override PartName=\"/ppt/slideMasters/slideMaster1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml\"/>\n");
            ct.append ("  <Override PartName=\"/ppt/slideLayouts/slideLayout1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml\"/>\n");
            ct.append ("  <Override PartName=\"/ppt/theme/theme1.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.theme+xml\"/>\n");
            for (int i = 0; i < slides.size; i++) {
                ct.append_printf ("  <Override PartName=\"/ppt/slides/slide%d.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/>\n", i + 1);
            }
            ct.append ("</Types>\n");
            names.add ("[Content_Types].xml");
            contents.add (ct.str);

            names.add ("_rels/.rels");
            contents.add ("""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>
</Relationships>
""");

            var pres = new GLib.StringBuilder ();
            pres.append ("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n");
            pres.append ("<p:presentation xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\" xmlns:r=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships\" xmlns:p=\"http://schemas.openxmlformats.org/presentationml/2006/main\">\n");
            pres.append ("  <p:sldMasterIdLst><p:sldMasterId id=\"2147483648\" r:id=\"rId1\"/></p:sldMasterIdLst>\n");
            pres.append ("  <p:sldIdLst>\n");
            for (int i = 0; i < slides.size; i++) {
                pres.append_printf ("    <p:sldId id=\"%d\" r:id=\"rId%d\"/>\n", 256 + i, 2 + i);
            }
            pres.append ("  </p:sldIdLst>\n");
            pres.append ("  <p:sldSz cx=\"12192000\" cy=\"6858000\"/>\n");
            pres.append ("  <p:notesSz cx=\"6858000\" cy=\"9144000\"/>\n");
            pres.append ("</p:presentation>\n");
            names.add ("ppt/presentation.xml");
            contents.add (pres.str);

            var pres_rels = new GLib.StringBuilder ();
            pres_rels.append ("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n");
            pres_rels.append ("<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">\n");
            pres_rels.append ("  <Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster\" Target=\"slideMasters/slideMaster1.xml\"/>\n");
            for (int i = 0; i < slides.size; i++) {
                pres_rels.append_printf ("  <Relationship Id=\"rId%d\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide\" Target=\"slides/slide%d.xml\"/>\n", 2 + i, i + 1);
            }
            pres_rels.append_printf ("  <Relationship Id=\"rId%d\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme\" Target=\"theme/theme1.xml\"/>\n", 2 + slides.size);
            pres_rels.append ("</Relationships>\n");
            names.add ("ppt/_rels/presentation.xml.rels");
            contents.add (pres_rels.str);

            names.add ("ppt/slideMasters/slideMaster1.xml");
            contents.add ("""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
  <p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/></p:spTree></p:cSld>
  <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>
  <p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>
</p:sldMaster>
""");

            names.add ("ppt/slideMasters/_rels/slideMaster1.xml.rels");
            contents.add ("""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>
</Relationships>
""");

            names.add ("ppt/slideLayouts/slideLayout1.xml");
            contents.add ("""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="obj">
  <p:cSld name="Title and Content"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/></p:spTree></p:cSld>
</p:sldLayout>
""");

            names.add ("ppt/slideLayouts/_rels/slideLayout1.xml.rels");
            contents.add ("""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/>
</Relationships>
""");

            names.add ("ppt/theme/theme1.xml");
            contents.add ("""<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="Imladris Theme">
  <a:themeElements>
    <a:clrScheme name="Imladris">
      <a:dk1><a:srgbClr val="0F172A"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>
      <a:dk2><a:srgbClr val="334155"/></a:dk2><a:lt2><a:srgbClr val="F8FAFC"/></a:lt2>
      <a:accent1><a:srgbClr val="2563EB"/></a:accent1><a:accent2><a:srgbClr val="0EA5E9"/></a:accent2>
      <a:accent3><a:srgbClr val="10B981"/></a:accent3><a:accent4><a:srgbClr val="F59E0B"/></a:accent4>
      <a:accent5><a:srgbClr val="8B5CF6"/></a:accent5><a:accent6><a:srgbClr val="EF4444"/></a:accent6>
      <a:hlink><a:srgbClr val="2563EB"/></a:hlink><a:folHlink><a:srgbClr val="7C3AED"/></a:folHlink>
    </a:clrScheme>
    <a:fontScheme name="Imladris"><a:majorFont><a:latin typeface="Liberation Sans"/></a:majorFont><a:minorFont><a:latin typeface="Liberation Sans"/></a:minorFont></a:fontScheme>
    <a:fmtScheme name="Imladris"><a:fillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w="9525"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme>
  </a:themeElements>
</a:theme>
""");

            string slide_rels_xml = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
</Relationships>
""";

            for (int i = 0; i < slides.size; i++) {
                var slide = slides[i];
                var body_ps = new GLib.StringBuilder ();
                if (slide.lines.size == 0) {
                    body_ps.append ("          <a:p><a:r><a:rPr lang=\"en-US\" sz=\"2000\"/><a:t/></a:r></a:p>\n");
                } else {
                    foreach (string line in slide.lines) {
                        body_ps.append_printf (
                            "          <a:p><a:r><a:rPr lang=\"en-US\" sz=\"2000\"/><a:t>%s</a:t></a:r></a:p>\n",
                            GLib.Markup.escape_text (line)
                        );
                    }
                }
                string slide_xml = """<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
  <p:cSld>
    <p:spTree>
      <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
      <p:grpSpPr/>
      <p:sp>
        <p:nvSpPr><p:cNvPr id="2" name="Title 1"/><p:cNvSpPr/><p:nvPr><p:ph type="title"/></p:nvPr></p:nvSpPr>
        <p:spPr><a:xfrm><a:off x="685800" y="457200"/><a:ext cx="10820400" cy="1143000"/></a:xfrm></p:spPr>
        <p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:rPr lang="en-US" sz="3200" b="1"/><a:t>%s</a:t></a:r></a:p></p:txBody>
      </p:sp>
      <p:sp>
        <p:nvSpPr><p:cNvPr id="3" name="Content Placeholder 2"/><p:cNvSpPr/><p:nvPr><p:ph idx="1"/></p:nvPr></p:nvSpPr>
        <p:spPr><a:xfrm><a:off x="685800" y="1828800"/><a:ext cx="10820400" cy="4343400"/></a:xfrm></p:spPr>
        <p:txBody><a:bodyPr/><a:lstStyle/>
%s        </p:txBody>
      </p:sp>
    </p:spTree>
  </p:cSld>
</p:sld>
""".printf (GLib.Markup.escape_text (slide.title), body_ps.str);

                names.add (@"ppt/slides/slide$(i + 1).xml");
                contents.add (slide_xml);
                names.add (@"ppt/slides/_rels/slide$(i + 1).xml.rels");
                contents.add (slide_rels_xml);
            }

            imladris_export_write_zip_entries (output_path, names.to_array (), contents.to_array (), names.size);
        }

        private static void ole2_append_u16 (GLib.ByteArray buf, uint16 v) {
            uint8 b0 = (uint8) (v & 0xFF);
            uint8 b1 = (uint8) ((v >> 8) & 0xFF);
            buf.append ({ b0, b1 });
        }

        private static void ole2_append_u32 (GLib.ByteArray buf, uint32 v) {
            uint8 b0 = (uint8) (v & 0xFF);
            uint8 b1 = (uint8) ((v >> 8) & 0xFF);
            uint8 b2 = (uint8) ((v >> 16) & 0xFF);
            uint8 b3 = (uint8) ((v >> 24) & 0xFF);
            buf.append ({ b0, b1, b2, b3 });
        }

        private static void ole2_append_zeros (GLib.ByteArray buf, uint count) {
            for (uint i = 0; i < count; i++) {
                buf.append ({ 0 });
            }
        }

        private static void ole2_append_utf16le (GLib.ByteArray buf, string text) {
            int idx = 0;
            unichar c;
            while (text.get_next_char (ref idx, out c)) {
                ole2_append_u16 (buf, (uint16) (c <= 0xFFFF ? c : 0xFFFD));
            }
        }

        private static void ole2_append_ppt_record_header (GLib.ByteArray buf, uint8 ver, uint16 instance, uint16 rec_type, uint32 rec_len) {
            uint16 ver_inst = (uint16) ((ver & 0x0F) | ((instance & 0x0FFF) << 4));
            ole2_append_u16 (buf, ver_inst);
            ole2_append_u16 (buf, rec_type);
            ole2_append_u32 (buf, rec_len);
        }

        private static void ole2_append_dir_entry (
            GLib.ByteArray buf,
            string name,
            uint8 obj_type,
            uint8 color_flag,
            uint32 left_sib,
            uint32 right_sib,
            uint32 child_id,
            uint32 start_sector,
            uint32 stream_size
        ) {
            uint start_len = buf.len;
            ole2_append_utf16le (buf, name);
            ole2_append_u16 (buf, 0);
            uint16 name_bytes = (uint16) (buf.len - start_len);
            if (64 > name_bytes) {
                ole2_append_zeros (buf, 64 - name_bytes);
            }
            ole2_append_u16 (buf, name_bytes);
            buf.append ({ obj_type, color_flag });
            ole2_append_u32 (buf, left_sib);
            ole2_append_u32 (buf, right_sib);
            ole2_append_u32 (buf, child_id);
            ole2_append_zeros (buf, 36); // CLSID + StateBits + Creation/Modified timestamps
            ole2_append_u32 (buf, start_sector);
            ole2_append_u32 (buf, stream_size);
            ole2_append_u32 (buf, 0); // High 32 bits of 64-bit size
        }

        private static GLib.ByteArray build_ole2_current_user_stream () {
            var s = new GLib.ByteArray ();
            string user = "Imladris";
            uint32 rec_len = 24 + (uint32) user.length;
            ole2_append_ppt_record_header (s, 0x0, 0x000, 0x0FF6, rec_len);
            ole2_append_u32 (s, 20);
            ole2_append_u32 (s, 0xE391C05FU);
            ole2_append_u32 (s, 0);
            ole2_append_u16 (s, (uint16) user.length);
            ole2_append_u16 (s, 0x03F4);
            ole2_append_u8_pair (s, 3, 0);
            ole2_append_u16 (s, 0);
            foreach (uint8 b in user.data) s.append ({ b });
            ole2_append_utf16le (s, user);
            return s;
        }

        private static void ole2_append_u8_pair (GLib.ByteArray buf, uint8 a, uint8 b) {
            buf.append ({ a, b });
        }

        private static GLib.ByteArray build_ole2_ppt_doc_stream (Gee.ArrayList<SlideEntry> slides) {
            var doc_children = new GLib.ByteArray ();
            for (int i = 0; i < slides.size; i++) {
                var slide = slides[i];
                // Title TextHeaderAtom (type=0 title) + TextCharsAtom
                ole2_append_ppt_record_header (doc_children, 0x0, 0, 0x0F9F, 4);
                ole2_append_u32 (doc_children, 0);
                var title_bytes = new GLib.ByteArray ();
                ole2_append_utf16le (title_bytes, slide.title);
                ole2_append_ppt_record_header (doc_children, 0x0, 0, 0x0FA0, title_bytes.len);
                doc_children.append (title_bytes.data);

                // Body TextHeaderAtom (type=1 body) + TextCharsAtom
                string body_text = string.joinv ("\r", slide.lines.to_array ());
                ole2_append_ppt_record_header (doc_children, 0x0, 0, 0x0F9F, 4);
                ole2_append_u32 (doc_children, 1);
                var body_bytes = new GLib.ByteArray ();
                ole2_append_utf16le (body_bytes, body_text);
                ole2_append_ppt_record_header (doc_children, 0x0, 0, 0x0FA0, body_bytes.len);
                doc_children.append (body_bytes.data);
            }

            var s = new GLib.ByteArray ();
            ole2_append_ppt_record_header (s, 0xF, 0, 0x03E8, doc_children.len);
            s.append (doc_children.data);
            return s;
        }

        private static GLib.ByteArray build_ole2_summary_info_stream (string title, string author) {
            var s = new GLib.ByteArray ();
            // PropertySetStream header (28 bytes) + 1 FormatID/Offset (20 bytes) = 48 bytes
            ole2_append_u16 (s, 0xFFFE);
            ole2_append_u16 (s, 0);
            ole2_append_u32 (s, 0x00020005U);
            ole2_append_zeros (s, 16); // CLSID
            ole2_append_u32 (s, 1); // NumPropertySets
            // FMTID_SummaryInformation: F29F85E0-4FF9-1068-AB91-08002B27B3D9
            uint8[] fmtid = { 0xE0, 0x85, 0x9F, 0xF2, 0xF9, 0x4F, 0x68, 0x10, 0xAB, 0x91, 0x08, 0x00, 0x2B, 0x27, 0xB3, 0xD9 };
            s.append (fmtid);
            ole2_append_u32 (s, 48); // Offset to section 0

            // Minimal PropertySet section: Size + NumProperties (2: Title=2, Author=4)
            var props = new GLib.ByteArray ();
            string t_str = title + "\0";
            string a_str = author + "\0";
            uint32 p0_off = 8 + 16; // header(8) + 2*(id+off)(16)
            uint32 t_padded = ((uint32) t_str.length + 3U) & ~3U;
            uint32 p1_off = p0_off + 8 + t_padded;
            uint32 a_padded = ((uint32) a_str.length + 3U) & ~3U;
            uint32 sec_size = p1_off + 8 + a_padded;

            ole2_append_u32 (props, sec_size);
            ole2_append_u32 (props, 2);
            ole2_append_u32 (props, 2); // PIDSI_TITLE
            ole2_append_u32 (props, p0_off);
            ole2_append_u32 (props, 4); // PIDSI_AUTHOR
            ole2_append_u32 (props, p1_off);

            ole2_append_u32 (props, 30); // VT_LPSTR
            ole2_append_u32 (props, (uint32) t_str.length);
            foreach (uint8 b in t_str.data) props.append ({ b });
            ole2_append_zeros (props, t_padded - (uint32) t_str.length);

            ole2_append_u32 (props, 30); // VT_LPSTR
            ole2_append_u32 (props, (uint32) a_str.length);
            foreach (uint8 b in a_str.data) props.append ({ b });
            ole2_append_zeros (props, a_padded - (uint32) a_str.length);

            s.append (props.data);
            return s;
        }

        /**
         * Pure-Vala OLE2 Compound Binary File (.ppt) writer (CFB v3, 512-byte sectors).
         */
        private static void build_ole2_ppt_container (string source_text, string output_path, DocumentFormat fmt = DocumentFormat.MD) throws GLib.Error {
            string? deck_title;
            string? deck_author;
            var slides = parse_presentation_slides (source_text, fmt, out deck_title, out deck_author);

            var cu_stream = build_ole2_current_user_stream ();
            var ppt_stream = build_ole2_ppt_doc_stream (slides);
            var sum_stream = build_ole2_summary_info_stream (deck_title ?? "Imladris Presentation", deck_author ?? "Imladris");

            const uint32 SEC_SIZE = 512;
            const uint32 MIN_REGULAR_BYTES = 4096; // >= miniStreamCutoffSize so no MiniFAT is needed
            const uint32 ENDOFCHAIN = 0xFFFFFFFEU;
            const uint32 FREESECT = 0xFFFFFFFFU;
            const uint32 FATSECT = 0xFFFFFFFDU;
            const uint32 NOSTREAM = 0xFFFFFFFFU;

            uint32 cu_secs = uint32.max (MIN_REGULAR_BYTES / SEC_SIZE, (cu_stream.len + SEC_SIZE - 1) / SEC_SIZE);
            uint32 ppt_secs = uint32.max (MIN_REGULAR_BYTES / SEC_SIZE, (ppt_stream.len + SEC_SIZE - 1) / SEC_SIZE);
            uint32 sum_secs = uint32.max (MIN_REGULAR_BYTES / SEC_SIZE, (sum_stream.len + SEC_SIZE - 1) / SEC_SIZE);
            uint32 dir_secs = 1; // 4 entries * 128 bytes = 512 bytes

            uint32 data_and_dir_secs = dir_secs + cu_secs + ppt_secs + sum_secs;
            uint32 fat_secs = (data_and_dir_secs + 127) / 128;
            // Ensure fat_secs also covers itself
            while ((data_and_dir_secs + fat_secs) > fat_secs * 128) {
                fat_secs++;
            }

            // Sector layout: [0..fat_secs-1] = FAT, [fat_secs] = Directory, then streams
            uint32 dir_start = fat_secs;
            uint32 cu_start = dir_start + dir_secs;
            uint32 ppt_start = cu_start + cu_secs;
            uint32 sum_start = ppt_start + ppt_secs;

            var out_buf = new GLib.ByteArray ();

            // 1. OLE2 Header (512 bytes)
            uint8[] magic = { 0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1 };
            out_buf.append (magic);
            ole2_append_zeros (out_buf, 16); // CLSID
            ole2_append_u16 (out_buf, 0x003E); // Minor version
            ole2_append_u16 (out_buf, 0x0003); // Major version 3
            ole2_append_u16 (out_buf, 0xFFFE); // Little-endian
            ole2_append_u16 (out_buf, 0x0009); // 512-byte sectors
            ole2_append_u16 (out_buf, 0x0006); // 64-byte mini sectors
            ole2_append_zeros (out_buf, 6);
            ole2_append_u32 (out_buf, 0); // Num directory sectors (0 for v3)
            ole2_append_u32 (out_buf, fat_secs);
            ole2_append_u32 (out_buf, dir_start);
            ole2_append_u32 (out_buf, 0); // Transaction signature
            ole2_append_u32 (out_buf, MIN_REGULAR_BYTES);
            ole2_append_u32 (out_buf, ENDOFCHAIN); // First mini FAT sector
            ole2_append_u32 (out_buf, 0); // Num mini FAT sectors
            ole2_append_u32 (out_buf, ENDOFCHAIN); // First DIFAT sector
            ole2_append_u32 (out_buf, 0); // Num DIFAT sectors
            for (uint32 i = 0; i < 109; i++) {
                ole2_append_u32 (out_buf, i < fat_secs ? i : FREESECT);
            }

            // 2. FAT Sectors
            uint32 total_fat_slots = fat_secs * 128;
            for (uint32 s = 0; s < total_fat_slots; s++) {
                if (s < fat_secs) {
                    ole2_append_u32 (out_buf, FATSECT);
                } else if (s == dir_start) {
                    ole2_append_u32 (out_buf, ENDOFCHAIN);
                } else if (s >= cu_start && s < cu_start + cu_secs) {
                    ole2_append_u32 (out_buf, (s + 1 < cu_start + cu_secs) ? s + 1 : ENDOFCHAIN);
                } else if (s >= ppt_start && s < ppt_start + ppt_secs) {
                    ole2_append_u32 (out_buf, (s + 1 < ppt_start + ppt_secs) ? s + 1 : ENDOFCHAIN);
                } else if (s >= sum_start && s < sum_start + sum_secs) {
                    ole2_append_u32 (out_buf, (s + 1 < sum_start + sum_secs) ? s + 1 : ENDOFCHAIN);
                } else {
                    ole2_append_u32 (out_buf, FREESECT);
                }
            }

            // 3. Directory Sector (4 * 128 bytes = 512 bytes)
            ole2_append_dir_entry (out_buf, "Root Entry", 5, 1, NOSTREAM, NOSTREAM, 1, ENDOFCHAIN, 0);
            ole2_append_dir_entry (out_buf, "Current User", 2, 1, NOSTREAM, 2, NOSTREAM, cu_start, cu_stream.len);
            ole2_append_dir_entry (out_buf, "PowerPoint Document", 2, 0, NOSTREAM, 3, NOSTREAM, ppt_start, ppt_stream.len);
            ole2_append_dir_entry (out_buf, "\x05SummaryInformation", 2, 1, NOSTREAM, NOSTREAM, NOSTREAM, sum_start, sum_stream.len);

            // 4. Stream Sectors (each padded to allocated sector count)
            out_buf.append (cu_stream.data);
            ole2_append_zeros (out_buf, cu_secs * SEC_SIZE - cu_stream.len);

            out_buf.append (ppt_stream.data);
            ole2_append_zeros (out_buf, ppt_secs * SEC_SIZE - ppt_stream.len);

            out_buf.append (sum_stream.data);
            ole2_append_zeros (out_buf, sum_secs * SEC_SIZE - sum_stream.len);

            GLib.FileUtils.set_data (output_path, out_buf.data);
        }
    }
}
