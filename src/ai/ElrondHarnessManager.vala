// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gee;
using Imladris.Core;
using Imladris.Services;

namespace Imladris.AI {

    public enum HarnessKind {
        ANTIGRAVITY,
        CLAUDE_CODE,
        CODEX,
        GEMINI_CLI,
        OPENCODE,
        HERMES,
        PI_AGENT;

        public string to_binary_name () {
            switch (this) {
                case ANTIGRAVITY: return "agy";
                case CLAUDE_CODE: return "claude";
                case CODEX: return "codex";
                case GEMINI_CLI: return "gemini";
                case OPENCODE: return "opencode";
                case HERMES: return "hermes";
                case PI_AGENT: return "pi";
                default: return "agy";
            }
        }

        public string to_installer_id () {
            switch (this) {
                case PI_AGENT: return "pi_agent";
                default: return to_binary_name ();
            }
        }

        public string get_display_name () {
            switch (this) {
                case ANTIGRAVITY: return "Antigravity CLI (agy)";
                case CLAUDE_CODE: return "Claude Code";
                case CODEX: return "OpenAI Codex CLI";
                case GEMINI_CLI: return "Gemini CLI";
                case OPENCODE: return "OpenCode";
                case HERMES: return "Hermes Agent";
                case PI_AGENT: return "Pi Agent";
                default: return "Agent Harness";
            }
        }

        public static HarnessKind[] all_kinds () {
            return {
                ANTIGRAVITY,
                CLAUDE_CODE,
                CODEX,
                GEMINI_CLI,
                OPENCODE,
                HERMES,
                PI_AGENT
            };
        }

        public static HarnessKind? from_binary_name (string name) {
            switch (name.strip ().down ()) {
                case "agy": return ANTIGRAVITY;
                case "claude": return CLAUDE_CODE;
                case "codex": return CODEX;
                case "gemini": return GEMINI_CLI;
                case "opencode": return OPENCODE;
                case "hermes": return HERMES;
                case "pi": return PI_AGENT;
                default: return null;
            }
        }
    }

    public enum HarnessLocation {
        LOCAL,
        REMOTE_VPS;

        public string to_label () {
            switch (this) {
                case REMOTE_VPS: return "VPS";
                default: return "Local";
            }
        }
    }

    public enum HarnessStatus {
        READY,
        BUSY,
        UNAVAILABLE,
        ERROR
    }

    public enum HarnessRunStatus {
        QUEUED,
        RUNNING,
        COMPLETED,
        FAILED,
        CANCELLED
    }

    public class ElrondHarnessInfo : GLib.Object {
        public string id { owned get; set; }
        public HarnessKind kind { get; set; }
        public HarnessLocation location { get; set; }
        public string display_name { owned get; set; }
        public string binary_name { owned get; set; }
        public string binary_path { owned get; set; }
        public string version { owned get; set; default = ""; }
        public string vps_profile_id { owned get; set; default = ""; }
        public string vps_label { owned get; set; default = ""; }
        public HarnessStatus status { get; set; default = HarnessStatus.READY; }
        public int64 last_probed_us { get; set; default = 0; }
        public int64 last_latency_ms { get; set; default = 0; }

        public ElrondHarnessInfo (
            HarnessKind kind,
            HarnessLocation location,
            string binary_path,
            string vps_profile_id = "",
            string vps_label = ""
        ) {
            this.kind = kind;
            this.location = location;
            this.binary_name = kind.to_binary_name ();
            this.binary_path = binary_path;
            this.vps_profile_id = vps_profile_id;
            this.vps_label = vps_label;
            this.id = (location == HarnessLocation.LOCAL)
                ? "local:" + this.binary_name
                : @"vps:$vps_profile_id:$(this.binary_name)";
            this.display_name = (location == HarnessLocation.LOCAL)
                ? kind.get_display_name ()
                : @"$(kind.get_display_name ()) @ $vps_label";
            this.last_probed_us = GLib.get_monotonic_time ();
        }
    }

    public class HarnessTaskRecord : GLib.Object {
        public string task_id { owned get; set; }
        public string harness_id { owned get; set; }
        public string prompt_summary { owned get; set; }
        public string working_dir { owned get; set; default = ""; }
        public HarnessRunStatus status { get; set; default = HarnessRunStatus.QUEUED; }
        public int64 started_us { get; set; default = 0; }
        public int64 elapsed_ms { get; set; default = 0; }
        public int exit_code { get; set; default = 0; }
        public string error_message { owned get; set; default = ""; }
        internal Cancellable? cancellable { get; set; default = null; }

        public HarnessTaskRecord (string task_id, string harness_id, string prompt, string working_dir = "") {
            this.task_id = task_id;
            this.harness_id = harness_id;
            string cleaned = prompt.strip ().replace ("\n", " ");
            this.prompt_summary = (cleaned.length > 80) ? cleaned.substring (0, 80) + "..." : cleaned;
            this.working_dir = working_dir;
            this.started_us = GLib.get_monotonic_time ();
        }
    }

    /**
     * ElrondHarnessManager
     *
     * Orca-style manager for discovering, health-checking, and dispatching tasks
     * to AI coding agent harnesses on both the local system and remote VPS hosts
     * configured via RemoteSshService.
     */
    public class ElrondHarnessManager : GLib.Object {
        private static ElrondHarnessManager? _instance = null;
        private const int64 DISCOVERY_CACHE_TTL_US = 30000000; // 30 seconds
        private const int MAX_TASK_HISTORY = 50;

        private Gee.ArrayList<ElrondHarnessInfo> _harnesses = new Gee.ArrayList<ElrondHarnessInfo> ();
        private Gee.ArrayList<HarnessTaskRecord> _tasks = new Gee.ArrayList<HarnessTaskRecord> ();
        private int64 _last_local_discovery_us = 0;
        private int _next_task_seq = 1;

        public signal void harnesses_updated ();
        public signal void task_updated (HarnessTaskRecord record);

        public static ElrondHarnessManager get_default () {
            if (_instance == null) {
                _instance = new ElrondHarnessManager ();
            }
            return _instance;
        }

        public Gee.ArrayList<ElrondHarnessInfo> get_harnesses () {
            var copy = new Gee.ArrayList<ElrondHarnessInfo> ();
            foreach (var h in _harnesses) {
                copy.add (h);
            }
            return copy;
        }

        public Gee.ArrayList<HarnessTaskRecord> get_tasks () {
            var copy = new Gee.ArrayList<HarnessTaskRecord> ();
            foreach (var t in _tasks) {
                copy.add (t);
            }
            return copy;
        }

        public ElrondHarnessInfo? find_harness_by_id (string id) {
            foreach (var h in _harnesses) {
                if (h.id == id) {
                    return h;
                }
            }
            return null;
        }

        /**
         * Builds the non-interactive CLI argument vector for a given harness kind.
         */
        public static string[] build_prompt_argv (HarnessKind kind, string binary_path, string prompt) {
            switch (kind) {
                case HarnessKind.ANTIGRAVITY:
                    return { binary_path, "-p", prompt, "--disable-slash-commands" };
                case HarnessKind.CLAUDE_CODE:
                    return { binary_path, "-p", prompt, "--output-format", "text" };
                case HarnessKind.CODEX:
                    return { binary_path, "exec", prompt };
                case HarnessKind.OPENCODE:
                    return { binary_path, "run", prompt };
                case HarnessKind.GEMINI_CLI:
                case HarnessKind.HERMES:
                case HarnessKind.PI_AGENT:
                default:
                    return { binary_path, "-p", prompt };
            }
        }

        /**
         * Builds a batched POSIX shell snippet to probe all supported harnesses
         * on a remote VPS in a single SSH round-trip.
         */
        public static string build_vps_probe_script () {
            var names = new Gee.ArrayList<string> ();
            foreach (var k in HarnessKind.all_kinds ()) {
                names.add (k.to_binary_name ());
            }
            string list_str = string.joinv (" ", names.to_array ());
            return "PATH=\"$HOME/.local/bin:$HOME/.npm-global/bin:/usr/local/bin:$PATH\"; " +
                   "for b in " + list_str + "; do p=$(command -v \"$b\" 2>/dev/null); " +
                   "[ -n \"$p\" ] && printf '%s|%s\\n' \"$b\" \"$p\"; done";
        }

        /**
         * Parses the output of `build_vps_probe_script()` into ElrondHarnessInfo records.
         */
        public static Gee.ArrayList<ElrondHarnessInfo> parse_vps_probe_output (
            string stdout_text,
            SshProfile profile
        ) {
            var found = new Gee.ArrayList<ElrondHarnessInfo> ();
            string label = (profile.name.strip ().length > 0) ? profile.name.strip () : profile.host;
            foreach (string raw_line in stdout_text.split ("\n")) {
                string line = raw_line.strip ();
                if (line == "" || !line.contains ("|")) {
                    continue;
                }
                string[] parts = line.split ("|", 2);
                if (parts.length < 2) {
                    continue;
                }
                string bin_name = parts[0].strip ();
                string bin_path = parts[1].strip ();
                if (bin_path == "") {
                    continue;
                }
                HarnessKind? kind = HarnessKind.from_binary_name (bin_name);
                if (kind != null) {
                    found.add (new ElrondHarnessInfo (
                        kind,
                        HarnessLocation.REMOTE_VPS,
                        bin_path,
                        profile.id,
                        label
                    ));
                }
            }
            return found;
        }

        /**
         * Builds an SSH remote command string with optional working directory.
         */
        public static string build_remote_exec_command (string[] argv, string? working_dir = null) {
            var quoted = new Gee.ArrayList<string> ();
            foreach (string arg in argv) {
                quoted.add (GLib.Shell.quote (arg));
            }
            string cmd = string.joinv (" ", quoted.to_array ());
            if (working_dir != null && working_dir.strip ().length > 0) {
                return "cd %s && %s".printf (GLib.Shell.quote (working_dir.strip ()), cmd);
            }
            return cmd;
        }

        /**
         * Builds an SSH local port-forwarding argv to tunnel a remote VPS inference
         * server (e.g. llama-server or vLLM) to 127.0.0.1:<local_port>.
         */
        public static string[] build_vps_tunnel_argv (
            SshProfile profile,
            int local_port,
            int remote_port
        ) {
            return RemoteSshService.build_ssh_args (
                profile,
                {
                    "-N",
                    "-L", @"127.0.0.1:$local_port:127.0.0.1:$remote_port",
                    "-o", "ExitOnForwardFailure=yes"
                }
            );
        }

        public static string? find_local_harness_binary (HarnessKind kind) {
            string bin_name = kind.to_binary_name ();
            string? installed = LocalEngineInstaller.find_installed_binary (kind.to_installer_id ());
            if (installed != null) {
                return installed;
            }
            string? in_path = GLib.Environment.find_program_in_path (bin_name);
            if (in_path != null) {
                return in_path;
            }
            string home = GLib.Environment.get_home_dir ();
            string[] extra_dirs = {
                GLib.Path.build_filename (home, ".local", "bin"),
                GLib.Path.build_filename (home, ".npm-global", "bin"),
                GLib.Path.build_filename (home, ".cargo", "bin"),
                "/usr/local/bin",
                "/usr/bin"
            };
            foreach (string dir in extra_dirs) {
                string candidate = GLib.Path.build_filename (dir, bin_name);
                if (GLib.FileUtils.test (candidate, GLib.FileTest.IS_EXECUTABLE)) {
                    return candidate;
                }
            }
            return null;
        }

        /**
         * Discovers all local harnesses in parallel (with 30s TTL cache unless force=true).
         */
        public async Gee.ArrayList<ElrondHarnessInfo> discover_local_harnesses_async (bool force = false) {
            int64 now = GLib.get_monotonic_time ();
            if (!force && _last_local_discovery_us > 0 && (now - _last_local_discovery_us) < DISCOVERY_CACHE_TTL_US) {
                var cached = new Gee.ArrayList<ElrondHarnessInfo> ();
                foreach (var h in _harnesses) {
                    if (h.location == HarnessLocation.LOCAL) {
                        cached.add (h);
                    }
                }
                return cached;
            }

            var results = new Gee.ArrayList<ElrondHarnessInfo> ();
            var kinds = HarnessKind.all_kinds ();
            int pending = kinds.length;

            if (pending == 0) {
                return results;
            }

            SourceFunc resume = discover_local_harnesses_async.callback;
            foreach (var kind in kinds) {
                HarnessKind k = kind;
                probe_single_local_harness_async.begin (k, (obj, res) => {
                    ElrondHarnessInfo? info = probe_single_local_harness_async.end (res);
                    if (info != null) {
                        results.add (info);
                    }
                    pending--;
                    if (pending == 0) {
                        Idle.add ((owned) resume);
                    }
                });
            }
            yield;

            replace_harnesses_for_scope (HarnessLocation.LOCAL, "", results);
            _last_local_discovery_us = GLib.get_monotonic_time ();
            harnesses_updated ();
            return results;
        }

        private async ElrondHarnessInfo? probe_single_local_harness_async (HarnessKind kind) {
            int64 t0 = GLib.get_monotonic_time ();
            string? bin = find_local_harness_binary (kind);
            if (bin == null) {
                return null;
            }

            var info = new ElrondHarnessInfo (kind, HarnessLocation.LOCAL, bin);
            // Probe --version asynchronously with a short 1.5s timeout
            try {
                var cancellable = new Cancellable ();
                uint tid = Timeout.add (1500, () => {
                    cancellable.cancel ();
                    return Source.REMOVE;
                });
                string[] argv = HostBridge.wrap_command ({ bin, "--version" });
                var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
                var proc = launcher.spawnv (argv);
                string out_s, err_s;
                yield proc.communicate_utf8_async (null, cancellable, out out_s, out err_s);
                if (tid != 0) {
                    Source.remove (tid);
                }
                if (proc.get_if_exited () && proc.get_exit_status () == 0) {
                    info.version = out_s.strip ().split ("\n")[0].strip ();
                }
            } catch (GLib.Error e) {
                // Binary exists even if --version is unsupported or timed out
            }
            info.last_latency_ms = (GLib.get_monotonic_time () - t0) / 1000;
            return info;
        }

        /**
         * Discovers all harnesses on a remote VPS via a single batched SSH call.
         */
        public async Gee.ArrayList<ElrondHarnessInfo> discover_vps_harnesses_async (
            SshProfile profile,
            Cancellable? cancellable = null
        ) {
            int64 t0 = GLib.get_monotonic_time ();
            string script = build_vps_probe_script ();
            string[] argv = RemoteSshService.build_ssh_args (profile, { script });

            var found = new Gee.ArrayList<ElrondHarnessInfo> ();
            try {
                var probe_cancel = new Cancellable ();
                ulong link_id = 0;
                if (cancellable != null) {
                    link_id = cancellable.cancelled.connect (() => { probe_cancel.cancel (); });
                }
                uint tid = Timeout.add (5000, () => {
                    probe_cancel.cancel ();
                    return Source.REMOVE;
                });

                var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
                var proc = launcher.spawnv (argv);
                string out_s, err_s;
                yield proc.communicate_utf8_async (null, probe_cancel, out out_s, out err_s);

                if (tid != 0) {
                    Source.remove (tid);
                }
                if (cancellable != null && link_id != 0) {
                    cancellable.disconnect (link_id);
                }

                if (proc.get_if_exited () && proc.get_exit_status () == 0) {
                    found = parse_vps_probe_output (out_s, profile);
                    int64 lat = (GLib.get_monotonic_time () - t0) / 1000;
                    foreach (var h in found) {
                        h.last_latency_ms = lat;
                    }
                }
            } catch (GLib.Error e) {
                GLib.debug ("VPS harness probe failed for %s: %s", profile.host, e.message);
            }

            replace_harnesses_for_scope (HarnessLocation.REMOTE_VPS, profile.id, found);
            harnesses_updated ();
            return found;
        }

        /**
         * Fans out discovery across local system and all provided VPS profiles in parallel.
         */
        public async Gee.ArrayList<ElrondHarnessInfo> discover_all_async (
            Gee.List<SshProfile>? vps_profiles = null,
            bool force = false
        ) {
            int pending = 1 + (vps_profiles != null ? vps_profiles.size : 0);
            SourceFunc resume = discover_all_async.callback;

            discover_local_harnesses_async.begin (force, (obj, res) => {
                discover_local_harnesses_async.end (res);
                pending--;
                if (pending == 0) {
                    Idle.add ((owned) resume);
                }
            });

            if (vps_profiles != null) {
                foreach (var prof in vps_profiles) {
                    SshProfile p = prof;
                    discover_vps_harnesses_async.begin (p, null, (obj, res) => {
                        discover_vps_harnesses_async.end (res);
                        pending--;
                        if (pending == 0) {
                            Idle.add ((owned) resume);
                        }
                    });
                }
            }

            yield;
            return get_harnesses ();
        }

        /**
         * Dispatches a prompt to either a local or remote VPS harness with Orca-style
         * task lifecycle tracking and cancellation support.
         */
        public async string run_harness_prompt_async (
            ElrondHarnessInfo harness,
            string prompt,
            string? working_dir = null,
            Cancellable? cancellable = null
        ) throws GLib.Error {
            string task_id = "elrond-task-%d".printf (_next_task_seq++);
            var record = new HarnessTaskRecord (task_id, harness.id, prompt, working_dir ?? "");
            var run_cancellable = new Cancellable ();
            ulong link_id = 0;
            if (cancellable != null) {
                link_id = cancellable.cancelled.connect (() => { run_cancellable.cancel (); });
            }
            record.cancellable = run_cancellable;
            record.status = HarnessRunStatus.RUNNING;
            record_task (record);

            harness.status = HarnessStatus.BUSY;
            harnesses_updated ();

            string[] raw_argv = build_prompt_argv (harness.kind, harness.binary_path, prompt);
            string[] launch_argv;

            if (harness.location == HarnessLocation.REMOTE_VPS) {
                SshProfile? prof = find_ssh_profile (harness.vps_profile_id);
                if (prof == null) {
                    record.status = HarnessRunStatus.FAILED;
                    record.error_message = "SSH profile not found: " + harness.vps_profile_id;
                    task_updated (record);
                    harness.status = HarnessStatus.ERROR;
                    harnesses_updated ();
                    throw new GLib.IOError.NOT_FOUND (record.error_message);
                }
                string remote_cmd = build_remote_exec_command (raw_argv, working_dir);
                launch_argv = RemoteSshService.build_ssh_args (prof, { remote_cmd });
            } else {
                launch_argv = HostBridge.wrap_command (raw_argv);
            }

            try {
                var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
                if (harness.location == HarnessLocation.LOCAL &&
                    working_dir != null && working_dir.strip ().length > 0 &&
                    GLib.FileUtils.test (working_dir, GLib.FileTest.IS_DIR)) {
                    launcher.set_cwd (working_dir);
                }
                var proc = launcher.spawnv (launch_argv);
                string stdout_buf;
                string stderr_buf;
                yield proc.communicate_utf8_async (null, run_cancellable, out stdout_buf, out stderr_buf);

                record.elapsed_ms = (GLib.get_monotonic_time () - record.started_us) / 1000;
                if (run_cancellable.is_cancelled ()) {
                    record.status = HarnessRunStatus.CANCELLED;
                    record.error_message = "Cancelled";
                    task_updated (record);
                    harness.status = HarnessStatus.READY;
                    harnesses_updated ();
                    throw new GLib.IOError.CANCELLED ("Harness task cancelled.");
                }

                if (!proc.get_if_exited () || proc.get_exit_status () != 0) {
                    record.exit_code = proc.get_if_exited () ? proc.get_exit_status () : -1;
                    string err_msg = stderr_buf.strip ().length > 0
                        ? stderr_buf.strip ()
                        : "Process exited with code %d".printf (record.exit_code);
                    record.status = HarnessRunStatus.FAILED;
                    record.error_message = err_msg;
                    task_updated (record);
                    harness.status = HarnessStatus.READY;
                    harnesses_updated ();
                    throw new GLib.IOError.FAILED ("%s error: %s", harness.display_name, err_msg);
                }

                record.status = HarnessRunStatus.COMPLETED;
                record.exit_code = 0;
                task_updated (record);
                harness.status = HarnessStatus.READY;
                harnesses_updated ();
                return stdout_buf.strip ();
            } catch (GLib.Error e) {
                if (record.status == HarnessRunStatus.RUNNING) {
                    record.elapsed_ms = (GLib.get_monotonic_time () - record.started_us) / 1000;
                    record.status = (e is GLib.IOError.CANCELLED)
                        ? HarnessRunStatus.CANCELLED
                        : HarnessRunStatus.FAILED;
                    record.error_message = e.message;
                    task_updated (record);
                }
                harness.status = HarnessStatus.READY;
                harnesses_updated ();
                throw e;
            } finally {
                if (cancellable != null && link_id != 0) {
                    cancellable.disconnect (link_id);
                }
                record.cancellable = null;
            }
        }

        public bool cancel_task (string task_id) {
            foreach (var t in _tasks) {
                if (t.task_id == task_id && t.cancellable != null) {
                    t.cancellable.cancel ();
                    return true;
                }
            }
            return false;
        }

        public void cancel_all_tasks () {
            foreach (var t in _tasks) {
                if (t.cancellable != null) {
                    t.cancellable.cancel ();
                }
            }
        }

        private SshProfile? find_ssh_profile (string profile_id) {
            foreach (var p in RemoteSshService.get_default ().profiles) {
                if (p.id == profile_id) {
                    return p;
                }
            }
            return null;
        }

        private void replace_harnesses_for_scope (
            HarnessLocation loc,
            string vps_profile_id,
            Gee.ArrayList<ElrondHarnessInfo> replacements
        ) {
            for (int i = _harnesses.size - 1; i >= 0; i--) {
                var h = _harnesses[i];
                if (h.location == loc && (loc == HarnessLocation.LOCAL || h.vps_profile_id == vps_profile_id)) {
                    _harnesses.remove_at (i);
                }
            }
            foreach (var r in replacements) {
                _harnesses.add (r);
            }
        }

        private void record_task (HarnessTaskRecord record) {
            _tasks.insert (0, record);
            while (_tasks.size > MAX_TASK_HISTORY) {
                _tasks.remove_at (_tasks.size - 1);
            }
            task_updated (record);
        }
    }
}
