// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;

namespace Imladris.Execution {

    public enum LanguageRuntime {
        R,
        PYTHON,
        JULIA
    }

    /**
     * Pillar 4: Persistent asynchronous REPL subprocess bridge for R, Python, and Julia.
     * Maintains shared session state and bidirectional stdin/stdout/stderr pipes.
     */
    public class ReplBridge : Object {
        private Subprocess? process;
        private DataOutputStream? stdin_stream;
        private DataInputStream? stdout_stream;
        private DataInputStream? stderr_stream;
        private LanguageRuntime runtime;
        private string project_root;
        private GLib.Queue<string> command_queue = new GLib.Queue<string> ();
        private bool is_sending = false;

        public signal void output_received (string text);
        public signal void error_received (string text);
        public signal void process_exited (int exit_status);

        private bool _is_running = false;

        public bool is_running {
            get { return process != null && _is_running; }
        }

        public ReplBridge (LanguageRuntime runtime, string project_root) {
            this.runtime = runtime;
            this.project_root = project_root;
        }

        ~ReplBridge () {
            stop ();
        }

        public async void start () throws Error {
            if (process != null) {
                stop ();
            }
            var launcher = new SubprocessLauncher (
                SubprocessFlags.STDIN_PIPE |
                SubprocessFlags.STDOUT_PIPE |
                SubprocessFlags.STDERR_PIPE
            );
            launcher.set_cwd (project_root); // Pillar 5: Enforce pwd project root

            string prog_name;
            switch (runtime) {
                case LanguageRuntime.R:
                    prog_name = "R";
                    break;
                case LanguageRuntime.JULIA:
                    prog_name = "julia";
                    break;
                default:
                    prog_name = "python3";
                    break;
            }
            string? resolved_path = null;
            string? env_prefix = null;
            var source = Core.PlatformUtils.resolve_runtime (prog_name, project_root, out resolved_path, out env_prefix);

            if (source == Core.RuntimeSource.MISSING && runtime == LanguageRuntime.PYTHON) {
                source = Core.PlatformUtils.resolve_runtime ("python", project_root, out resolved_path, out env_prefix);
            }

            string[] raw_args;
            if (runtime == LanguageRuntime.R) {
                raw_args = { "--no-save", "--no-restore", "--interactive" };
            } else if (runtime == LanguageRuntime.JULIA) {
                raw_args = { "--quiet" };
            } else {
                raw_args = { "-u", "-i" };
            }

            string[] argv;
            if (source == Core.RuntimeSource.MANAGED_GLOBAL || source == Core.RuntimeSource.PROJECT_SANDBOX) {
                Core.PlatformUtils.configure_managed_env (launcher, env_prefix);
                argv = new string[1 + raw_args.length];
                argv[0] = (resolved_path != null) ? resolved_path : prog_name;
                for (int i = 0; i < raw_args.length; i++) argv[i + 1] = raw_args[i];
            } else if (source == Core.RuntimeSource.HOST_FLATPAK_SPAWN) {
                string[] host_raw = new string[1 + raw_args.length];
                host_raw[0] = prog_name;
                for (int i = 0; i < raw_args.length; i++) host_raw[i + 1] = raw_args[i];
                argv = Core.PlatformUtils.build_host_command (host_raw, project_root);
            } else {
                argv = new string[1 + raw_args.length];
                argv[0] = (resolved_path != null) ? resolved_path : prog_name;
                for (int i = 0; i < raw_args.length; i++) argv[i + 1] = raw_args[i];
            }

            process = launcher.spawnv (argv);
            _is_running = true;
            var proc_ref = process;
            proc_ref.wait_check_async.begin (null, (obj, res) => {
                _is_running = false;
                int exit_status = -1;
                try {
                    proc_ref.wait_check_async.end (res);
                    exit_status = proc_ref.get_if_exited () ? proc_ref.get_exit_status () : 0;
                } catch (GLib.Error e) {
                    if (proc_ref.get_if_exited ()) {
                        exit_status = proc_ref.get_exit_status ();
                    } else if (proc_ref.get_if_signaled ()) {
                        exit_status = 128 + proc_ref.get_term_sig ();
                    }
                }
                process_exited (exit_status);
            });
            stdin_stream = new DataOutputStream (process.get_stdin_pipe ());
            stdout_stream = new DataInputStream (process.get_stdout_pipe ());
            stderr_stream = new DataInputStream (process.get_stderr_pipe ());

            // Start asynchronous background readers
            read_stdout_loop.begin ();
            read_stderr_loop.begin ();
        }

        private async void read_stdout_loop () {
            try {
                while (stdout_stream != null) {
                    size_t length;
                    string? line = yield stdout_stream.read_line_async (Priority.DEFAULT, null, out length);
                    if (line != null) {
                        output_received (line + "\n");
                    } else {
                        break;
                    }
                }
            } catch (Error e) {
                // Stream closed or terminated
            }
        }

        private async void read_stderr_loop () {
            try {
                while (stderr_stream != null) {
                    size_t length;
                    string? line = yield stderr_stream.read_line_async (Priority.DEFAULT, null, out length);
                    if (line != null) {
                        error_received (line + "\n");
                    } else {
                        break;
                    }
                }
            } catch (Error e) {
                // Stream closed or terminated
            }
        }

        public async void send_command (string code) throws Error {
            if (!is_running || stdin_stream == null) {
                throw new IOError.NOT_CONNECTED ("REPL session is not active.");
            }

            string payload = code.has_suffix ("\n") ? code : code + "\n";
            command_queue.push_tail (payload);
            if (is_sending) {
                return;
            }

            is_sending = true;
            try {
                while (is_running && stdin_stream != null && !command_queue.is_empty ()) {
                    string next_payload = command_queue.pop_head ();
                    yield stdin_stream.write_all_async (next_payload.data, Priority.DEFAULT, null, null);
                    yield stdin_stream.flush_async (Priority.DEFAULT, null);
                }
            } finally {
                is_sending = false;
            }
        }

        public void stop () {
            _is_running = false;
            command_queue.clear ();
            try { if (stdin_stream != null) stdin_stream.close (null); } catch (GLib.Error e) {}
            try { if (stdout_stream != null) stdout_stream.close (null); } catch (GLib.Error e) {}
            try { if (stderr_stream != null) stderr_stream.close (null); } catch (GLib.Error e) {}
            stdin_stream = null;
            stdout_stream = null;
            stderr_stream = null;
            if (process != null) {
                process.force_exit ();
                process = null;
            }
        }
    }
}
