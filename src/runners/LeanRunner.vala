/*
 * SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
 * SPDX-License-Identifier: Apache-2.0
 */

namespace Imladris.Runners {

    public class LeanDiagnostic : GLib.Object {
        public string file { get; set; default = ""; }
        public int line { get; set; default = 0; }
        public int column { get; set; default = 0; }
        public string severity { get; set; default = "error"; } // error | warning | information
        public string message { get; set; default = ""; }
    }

    public class LeanRunResult : GLib.Object {
        public bool success { get; set; default = false; }
        public bool proof_complete { get; set; default = false; }
        public bool lean_available { get; set; default = true; }
        public bool timed_out { get; set; default = false; }
        public bool has_sorry { get; set; default = false; }
        public int sorry_count { get; set; default = 0; }
        public bool has_unsolved_goals { get; set; default = false; }
        public int unsolved_goals_count { get; set; default = 0; }
        public int error_count { get; set; default = 0; }
        public int warning_count { get; set; default = 0; }
        public int exit_code { get; set; default = -1; }
        public int64 duration_ms { get; set; default = 0; }
        public string runtime_used { get; set; default = ""; }
        public string? lake_root { get; set; default = null; }
        public string stdout_text { get; set; default = ""; }
        public string stderr_text { get; set; default = ""; }
        public Gee.ArrayList<LeanDiagnostic> diagnostics { get; owned set; }

        public LeanRunResult () {
            diagnostics = new Gee.ArrayList<LeanDiagnostic> ();
        }
    }

    /**
     * Asynchronous Lean 4 runner supporting bare `lean` and Lake projects
     * (`lake env lean`), multi-line diagnostic parsing, `sorry` / unsolved goal
     * integrity checks, hard timeouts, and bounded output capture.
     */
    public class LeanRunner : GLib.Object {
        private const int DEFAULT_TIMEOUT_SECONDS = 30;
        private const int LAKE_TIMEOUT_SECONDS = 90;
        private const size_t MAX_OUTPUT_BYTES = 262144; // 256 KiB per stream

        public static string? find_lake_root (string? start_dir) {
            if (start_dir == null || start_dir.strip ().length == 0) return null;
            string? cur = start_dir;
            for (int depth = 0; depth < 12 && cur != null && cur.length > 0; depth++) {
                if (GLib.FileUtils.test (GLib.Path.build_filename (cur, "lakefile.lean"), GLib.FileTest.EXISTS) ||
                    GLib.FileUtils.test (GLib.Path.build_filename (cur, "lakefile.toml"), GLib.FileTest.EXISTS)) {
                    return cur;
                }
                string parent = GLib.Path.get_dirname (cur);
                if (parent == cur) break;
                cur = parent;
            }
            return null;
        }

        private static string? find_lean_or_lake (string tool, string? project_dir) {
            string? found = Core.PlatformUtils.find_program (tool, project_dir);
            if (found != null) return found;
            // Common elan installation path when GUI sessions omit ~/.elan/bin from PATH
            string elan_bin = GLib.Path.build_filename (GLib.Environment.get_home_dir (), ".elan", "bin", tool);
            if (GLib.FileUtils.test (elan_bin, GLib.FileTest.IS_EXECUTABLE)) {
                return elan_bin;
            }
            return null;
        }

        public static async LeanRunResult check_code_async (
            string lean_code,
            string? project_dir = null,
            GLib.Cancellable? external_cancellable = null
        ) {
            string cache_dir = Core.PlatformUtils.get_shared_cache_dir ("lean-runs");
            try {
                GLib.DirUtils.create_with_parents (cache_dir, 0755);
            } catch (GLib.Error e) {
                // Ignore if already exists
            }
            string tmp_file = GLib.Path.build_filename (cache_dir, @"snippet_$(GLib.Uuid.string_random ().replace ("-", "")).lean");
            try {
                GLib.FileUtils.set_contents (tmp_file, lean_code);
            } catch (GLib.Error e) {
                var err = new LeanRunResult ();
                err.stderr_text = @"Failed to write temporary Lean file: $(e.message)";
                err.error_count = 1;
                return err;
            }
            try {
                return yield check_file_async (tmp_file, project_dir, lean_code, external_cancellable);
            } finally {
                GLib.FileUtils.unlink (tmp_file);
            }
        }

        public static async LeanRunResult check_file_async (
            string lean_file,
            string? project_dir = null,
            string? source_override = null,
            GLib.Cancellable? external_cancellable = null
        ) {
            var res = new LeanRunResult ();
            int64 t0 = GLib.get_monotonic_time ();

            string start_dir = (project_dir != null && project_dir.strip ().length > 0)
                ? project_dir
                : GLib.Path.get_dirname (lean_file);
            string? lake_root = find_lake_root (GLib.Path.get_dirname (lean_file));
            if (lake_root == null && project_dir != null) {
                lake_root = find_lake_root (project_dir);
            }
            res.lake_root = lake_root;

            string? lake_bin = (lake_root != null) ? find_lean_or_lake ("lake", start_dir) : null;
            string? lean_bin = find_lean_or_lake ("lean", start_dir);

            string[] argv;
            string cwd;
            int timeout_s;
            if (lake_bin != null && lake_root != null) {
                argv = { lake_bin, "env", "lean", lean_file };
                cwd = lake_root;
                timeout_s = LAKE_TIMEOUT_SECONDS;
                res.runtime_used = "lake env lean";
            } else if (lean_bin != null) {
                argv = { lean_bin, lean_file };
                cwd = (lake_root != null) ? lake_root : GLib.Path.get_dirname (lean_file);
                timeout_s = DEFAULT_TIMEOUT_SECONDS;
                res.runtime_used = "lean";
            } else {
                res.lean_available = false;
                res.success = false;
                res.proof_complete = false;
                res.stderr_text = "Lean 4 (`lean` / `lake`) not found on PATH or ~/.elan/bin. Install Lean 4 via elan: https://lean-lang.org/install/";
                return res;
            }

            string code_text = source_override ?? "";
            if (code_text.length == 0) {
                try {
                    GLib.FileUtils.get_contents (lean_file, out code_text);
                } catch (GLib.Error e) {
                    code_text = "";
                }
            }

            if (external_cancellable != null && external_cancellable.is_cancelled ()) {
                res.exit_code = -1;
                res.stderr_text = "Lean verification cancelled.";
                res.duration_ms = (GLib.get_monotonic_time () - t0) / 1000;
                return res;
            }

            var cancellable = new GLib.Cancellable ();
            ulong ext_hid = 0;

            GLib.Subprocess? proc = null;
            uint timeout_id = 0;
            uint kill_id = 0;
            bool timed_out = false;
            try {
                var launcher = new GLib.SubprocessLauncher (
                    GLib.SubprocessFlags.STDOUT_PIPE | GLib.SubprocessFlags.STDERR_PIPE
                );
                launcher.set_cwd (cwd);
                Core.PlatformUtils.configure_managed_env (launcher, null);
                proc = launcher.spawnv (argv);

                var running = proc;
                if (external_cancellable != null) {
                    ext_hid = external_cancellable.connect (() => {
                        cancellable.cancel ();
                        running.send_signal (15);
                        if (kill_id == 0) {
                            kill_id = GLib.Timeout.add (500, () => {
                                kill_id = 0;
                                running.force_exit ();
                                return GLib.Source.REMOVE;
                            });
                        }
                    });
                }

                timeout_id = GLib.Timeout.add_seconds ((uint) timeout_s, () => {
                    timeout_id = 0;
                    timed_out = true;
                    cancellable.cancel ();
                    running.send_signal (15);
                    if (kill_id == 0) {
                        kill_id = GLib.Timeout.add (500, () => {
                            kill_id = 0;
                            running.force_exit ();
                            return GLib.Source.REMOVE;
                        });
                    }
                    return GLib.Source.REMOVE;
                });

                string? out_str = null;
                string? err_str = null;
                yield proc.communicate_utf8_async (null, cancellable, out out_str, out err_str);

                res.exit_code = proc.get_exit_status ();
                res.stdout_text = cap_output (strip_ansi (out_str ?? ""));
                res.stderr_text = cap_output (strip_ansi (err_str ?? ""));
            } catch (GLib.Error e) {
                res.exit_code = -1;
                res.timed_out = timed_out;
                if (timed_out) {
                    res.stderr_text = @"Lean verification timed out after $(timeout_s)s.";
                } else {
                    res.stderr_text = @"Lean execution error: $(e.message)";
                }
            } finally {
                if (timeout_id != 0) {
                    GLib.Source.remove (timeout_id);
                    timeout_id = 0;
                }
                if (kill_id != 0) {
                    GLib.Source.remove (kill_id);
                    kill_id = 0;
                }
                if (external_cancellable != null && ext_hid != 0) {
                    external_cancellable.disconnect (ext_hid);
                }
            }

            res.duration_ms = (GLib.get_monotonic_time () - t0) / 1000;
            res.diagnostics = parse_diagnostics (res.stdout_text + "\n" + res.stderr_text);

            int errs = 0;
            int warns = 0;
            bool diag_sorry = false;
            bool diag_goals = false;
            int goals_count = 0;

            foreach (var d in res.diagnostics) {
                if (d.severity == "error") {
                    errs++;
                    if (d.message.contains ("unsolved goals")) {
                        diag_goals = true;
                        goals_count += count_occurrences (d.message, "⊢");
                    }
                } else if (d.severity == "warning") {
                    warns++;
                    if (d.message.contains ("uses 'sorry'") || d.message.contains ("uses 'admit'")) {
                        diag_sorry = true;
                    }
                }
            }

            int code_sorry_count = count_sorry_tokens (strip_lean_comments (code_text));
            res.has_sorry = diag_sorry || (code_sorry_count > 0);
            res.sorry_count = code_sorry_count > 0 ? code_sorry_count : (diag_sorry ? 1 : 0);
            res.has_unsolved_goals = diag_goals;
            res.unsolved_goals_count = (diag_goals && goals_count == 0) ? 1 : goals_count;
            res.error_count = errs;
            res.warning_count = warns;
            res.success = (res.exit_code == 0 && !res.timed_out);
            res.proof_complete = (res.success && !res.has_sorry && !res.has_unsolved_goals && errs == 0);
            return res;
        }

        private static string cap_output (string text) {
            if ((size_t) text.length <= MAX_OUTPUT_BYTES) return text;
            size_t cut = MAX_OUTPUT_BYTES;
            while (cut > 0 && (text[(long) cut] & 0xC0) == 0x80) {
                cut--;
            }
            return text.substring (0, (long) cut) + "\n[Output truncated at 256 KiB]";
        }

        public static Gee.ArrayList<LeanDiagnostic> parse_diagnostics (string combined_output) {
            var list = new Gee.ArrayList<LeanDiagnostic> ();
            GLib.Regex? header_re = null;
            try {
                header_re = new GLib.Regex ("^(.+?):(\\d+):(\\d+):\\s+(error|warning|information|info):\\s*(.*)$");
            } catch (GLib.RegexError e) {
                return list;
            }

            LeanDiagnostic? current = null;
            var body = new GLib.StringBuilder ();

            foreach (string raw_line in combined_output.split ("\n")) {
                GLib.MatchInfo info;
                if (header_re.match (raw_line, 0, out info)) {
                    if (current != null) {
                        current.message = body.str.strip ();
                        list.add (current);
                        body.truncate (0);
                    }
                    current = new LeanDiagnostic ();
                    current.file = info.fetch (1) ?? "";
                    current.line = int.parse (info.fetch (2) ?? "0");
                    current.column = int.parse (info.fetch (3) ?? "0");
                    string sev = (info.fetch (4) ?? "error").down ();
                    current.severity = (sev == "info") ? "information" : sev;
                    string first_msg = info.fetch (5) ?? "";
                    body.append (first_msg);
                } else if (current != null && raw_line.strip ().length > 0) {
                    body.append_c ('\n');
                    body.append (raw_line);
                }
            }
            if (current != null) {
                current.message = body.str.strip ();
                list.add (current);
            }
            return list;
        }

        /** Strip `--` line comments and nested `/- ... -/` block comments. */
        public static string strip_lean_comments (string src) {
            var out_sb = new GLib.StringBuilder ();
            int len = src.length;
            int i = 0;
            int block_depth = 0;
            bool in_string = false;

            while (i < len) {
                char c = src[i];
                char next = (i + 1 < len) ? src[i + 1] : '\0';

                if (block_depth > 0) {
                    if (c == '/' && next == '-') {
                        block_depth++;
                        i += 2;
                    } else if (c == '-' && next == '/') {
                        block_depth--;
                        i += 2;
                    } else {
                        if (c == '\n') out_sb.append_c ('\n');
                        i++;
                    }
                    continue;
                }

                if (in_string) {
                    if (c == '\\' && i + 1 < len) {
                        out_sb.append_c (' ');
                        out_sb.append_c (next == '\n' ? '\n' : ' ');
                        i += 2;
                    } else if (c == '"') {
                        in_string = false;
                        out_sb.append_c (c);
                        i++;
                    } else {
                        out_sb.append_c (c == '\n' ? '\n' : ' ');
                        i++;
                    }
                    continue;
                }

                if (c == '"') {
                    in_string = true;
                    out_sb.append_c (c);
                    i++;
                } else if (c == '-' && next == '-') {
                    while (i < len && src[i] != '\n') i++;
                } else if (c == '/' && next == '-') {
                    block_depth = 1;
                    i += 2;
                } else {
                    out_sb.append_c (c);
                    i++;
                }
            }
            return out_sb.str;
        }

        private static int count_sorry_tokens (string code_no_comments) {
            try {
                var re = new GLib.Regex ("\\b(sorry|admit)\\b");
                GLib.MatchInfo info;
                int count = 0;
                if (re.match (code_no_comments, 0, out info)) {
                    while (info.matches ()) {
                        count++;
                        try { info.next (); } catch (GLib.RegexError e) { break; }
                    }
                }
                return count;
            } catch (GLib.RegexError e) {
                return 0;
            }
        }

        private static int count_occurrences (string text, string needle) {
            int count = 0;
            int pos = 0;
            while (true) {
                int idx = text.index_of (needle, pos);
                if (idx < 0) break;
                count++;
                pos = idx + needle.length;
            }
            return count;
        }

        private static string strip_ansi (string input) {
            try {
                var re = new GLib.Regex ("\x1b\\[[0-9;]*[A-Za-z]");
                return re.replace_literal (input, -1, 0, "");
            } catch (GLib.RegexError e) {
                return input;
            }
        }
    }
}
