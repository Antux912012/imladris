// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gee;
using Json;

namespace Imladris.Services {

    public class SshProfile : GLib.Object {
        public string id { get; set; default = ""; }
        public string name { get; set; default = ""; }
        public string host { get; set; default = ""; }
        public int port { get; set; default = 22; }
        public string username { get; set; default = ""; }
        public string remote_path { get; set; default = ""; }
        public string identity_file { get; set; default = ""; }
        public string mount_point { get; set; default = ""; }
        public bool is_mounted {
            get {
                return mount_point.length > 0 && GLib.FileUtils.test (mount_point, GLib.FileTest.IS_DIR);
            }
        }

        public SshProfile (
            string id = "",
            string name = "",
            string host = "",
            int port = 22,
            string username = "",
            string remote_path = "",
            string identity_file = "",
            string mount_point = ""
        ) {
            this.id = id != "" ? id : GLib.Uuid.string_random ();
            this.name = name;
            this.host = host;
            this.port = (port > 0 && port <= 65535) ? port : 22;
            this.username = username;
            this.remote_path = remote_path;
            this.identity_file = identity_file;
            this.mount_point = mount_point;
        }
    }

    public class SlurmJob : GLib.Object {
        public string job_id { get; set; default = ""; }
        public string name { get; set; default = ""; }
        public string state { get; set; default = ""; }
        public string time_used { get; set; default = ""; }
        public string elapsed_time {
            get { return time_used; }
        }
        public string nodes { get; set; default = ""; }
        public string partition { get; set; default = ""; }

        public SlurmJob (
            string job_id = "",
            string name = "",
            string state = "",
            string time_used = "",
            string nodes = "",
            string partition = ""
        ) {
            this.job_id = job_id;
            this.name = name;
            this.state = state;
            this.time_used = time_used;
            this.nodes = nodes;
            this.partition = partition;
        }
    }

    public class RemoteSshService : GLib.Object {
        private const uint DEFAULT_TIMEOUT_SECONDS = 20;

        private static RemoteSshService? _instance = null;

        public Gee.ArrayList<SshProfile> profiles { get; owned set; }
        private Gee.HashSet<string> _active_mounts;

        construct {
            profiles = new Gee.ArrayList<SshProfile> ();
            _active_mounts = new Gee.HashSet<string> ();
        }

        public static RemoteSshService get_default () {
            if (_instance == null) {
                _instance = new RemoteSshService ();
                _instance.load_profiles ();
            }
            return _instance;
        }

        public static string get_profiles_path () {
            return GLib.Path.build_filename (
                GLib.Environment.get_user_config_dir (),
                "imladris",
                "ssh-profiles.json"
            );
        }

        private static string sanitize_id (string id) {
            var sb = new GLib.StringBuilder ();
            for (int i = 0; i < id.length; i++) {
                char c = id[i];
                if ((c >= 'a' && c <= 'z') ||
                    (c >= 'A' && c <= 'Z') ||
                    (c >= '0' && c <= '9') ||
                    c == '-' || c == '_') {
                    sb.append_c (c);
                } else {
                    sb.append_c ('_');
                }
            }
            return sb.len > 0 ? sb.str : "default";
        }

        private static bool is_safe_token (string s) {
            string trimmed = s.strip ();
            if (trimmed == "" || trimmed.has_prefix ("-")) {
                return false;
            }
            for (int i = 0; i < trimmed.length; i++) {
                char c = trimmed[i];
                if (c == '\n' || c == '\r' || c == '\0') {
                    return false;
                }
            }
            return true;
        }

        private static string format_target (SshProfile p) {
            string host = p.host.strip ();
            string user = p.username.strip ();
            if (user != "" && is_safe_token (user)) {
                return "%s@%s".printf (user, host);
            }
            return host;
        }

        public static string[] build_ssh_args (SshProfile p, string[]? remote_cmd = null) {
            var args = new Gee.ArrayList<string> ();
            args.add ("ssh");

            int safe_port = (p.port > 0 && p.port <= 65535) ? p.port : 22;
            args.add ("-p");
            args.add (safe_port.to_string ());

            args.add ("-o");
            args.add ("ControlMaster=auto");
            args.add ("-o");
            args.add ("ControlPersist=600");
            args.add ("-o");
            args.add ("BatchMode=yes");
            args.add ("-o");
            args.add ("ConnectTimeout=8");
            args.add ("-o");
            args.add ("StrictHostKeyChecking=accept-new");

            string id_file = p.identity_file.strip ();
            if (id_file != "" && is_safe_token (id_file)) {
                args.add ("-i");
                args.add (id_file);
            }

            string host = p.host.strip ();
            if (!is_safe_token (host)) {
                return {};
            }

            args.add ("--");
            args.add (format_target (p));

            if (remote_cmd != null) {
                foreach (string part in remote_cmd) {
                    args.add (part);
                }
            }

            return args.to_array ();
        }

        public static string[] build_sshfs_args (SshProfile p, string local_mount) {
            string host = p.host.strip ();
            if (!is_safe_token (host) || local_mount.strip () == "") {
                return {};
            }

            int safe_port = (p.port > 0 && p.port <= 65535) ? p.port : 22;
            string remote_dir = p.remote_path.strip ();
            if (remote_dir == "") {
                remote_dir = "/";
            }
            string remote_spec = "%s:%s".printf (format_target (p), remote_dir);

            var args = new Gee.ArrayList<string> ();
            args.add ("sshfs");
            args.add (remote_spec);
            args.add (local_mount);
            args.add ("-p");
            args.add (safe_port.to_string ());
            args.add ("-o");
            args.add ("ControlMaster=auto");
            args.add ("-o");
            args.add ("ControlPersist=600");
            args.add ("-o");
            args.add ("BatchMode=yes");
            args.add ("-o");
            args.add ("ConnectTimeout=8");
            args.add ("-o");
            args.add ("StrictHostKeyChecking=accept-new");
            args.add ("-o");
            args.add ("reconnect");
            args.add ("-o");
            args.add ("ServerAliveInterval=15");

            string id_file = p.identity_file.strip ();
            if (id_file != "" && is_safe_token (id_file)) {
                args.add ("-o");
                args.add ("IdentityFile=%s".printf (id_file));
            }

            return args.to_array ();
        }

        public static string serialize_profiles_json (Gee.ArrayList<SshProfile> list) {
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("profiles");
            b.begin_array ();
            foreach (var p in list) {
                b.begin_object ();
                b.set_member_name ("id");
                b.add_string_value (p.id);
                b.set_member_name ("name");
                b.add_string_value (p.name);
                b.set_member_name ("host");
                b.add_string_value (p.host);
                b.set_member_name ("port");
                b.add_int_value (p.port);
                b.set_member_name ("username");
                b.add_string_value (p.username);
                b.set_member_name ("remote_path");
                b.add_string_value (p.remote_path);
                b.set_member_name ("identity_file");
                b.add_string_value (p.identity_file);
                b.end_object ();
            }
            b.end_array ();
            b.end_object ();

            var gen = new Json.Generator ();
            gen.set_root (b.get_root ());
            gen.pretty = true;
            return gen.to_data (null);
        }

        public static Gee.ArrayList<SshProfile> deserialize_profiles_json (string json) {
            var list = new Gee.ArrayList<SshProfile> ();
            if (json.strip () == "") {
                return list;
            }

            try {
                var parser = new Json.Parser ();
                parser.load_from_data (json, -1);
                var root = parser.get_root ();
                if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                    return list;
                }
                var obj = root.get_object ();
                if (!obj.has_member ("profiles") || obj.get_null_member ("profiles")) {
                    return list;
                }
                var arr = obj.get_array_member ("profiles");
                if (arr == null) {
                    return list;
                }
                uint len = arr.get_length ();
                for (uint i = 0; i < len; i++) {
                    var node = arr.get_element (i);
                    if (node == null || node.get_node_type () != Json.NodeType.OBJECT) {
                        continue;
                    }
                    var po = node.get_object ();
                    string id = po.has_member ("id") && !po.get_null_member ("id") ? po.get_string_member ("id") : "";
                    string name = po.has_member ("name") && !po.get_null_member ("name") ? po.get_string_member ("name") : "";
                    string host = po.has_member ("host") && !po.get_null_member ("host") ? po.get_string_member ("host") : "";
                    int port = po.has_member ("port") && !po.get_null_member ("port") ? (int) po.get_int_member ("port") : 22;
                    string username = po.has_member ("username") && !po.get_null_member ("username") ? po.get_string_member ("username") : "";
                    string remote_path = po.has_member ("remote_path") && !po.get_null_member ("remote_path") ? po.get_string_member ("remote_path") : "";
                    string identity_file = po.has_member ("identity_file") && !po.get_null_member ("identity_file") ? po.get_string_member ("identity_file") : "";

                    list.add (new SshProfile (id, name, host, port, username, remote_path, identity_file, ""));
                }
            } catch (GLib.Error e) {
                GLib.debug ("RemoteSshService: failed to parse profiles JSON: %s", e.message);
            }

            return list;
        }

        public void load_profiles () {
            string path = get_profiles_path ();
            if (!GLib.FileUtils.test (path, GLib.FileTest.EXISTS)) {
                return;
            }
            try {
                string raw;
                GLib.FileUtils.get_contents (path, out raw);
                profiles = deserialize_profiles_json (raw);
            } catch (GLib.Error e) {
                GLib.debug ("RemoteSshService: failed to load profiles: %s", e.message);
            }
        }

        public bool save_profiles () {
            string path = get_profiles_path ();
            string dir = GLib.Path.get_dirname (path);
            if (GLib.DirUtils.create_with_parents (dir, 0700) != 0) {
                return false;
            }
            try {
                string json = serialize_profiles_json (profiles);
                GLib.FileUtils.set_contents (path, json);
                GLib.FileUtils.chmod (path, 0600);
                return true;
            } catch (GLib.Error e) {
                GLib.debug ("RemoteSshService: failed to save profiles: %s", e.message);
                return false;
            }
        }

        private async bool run_argv_async (
            string[] argv,
            GLib.Cancellable? cancellable,
            out string stdout_str,
            out string stderr_str
        ) {
            stdout_str = "";
            stderr_str = "";

            if (argv.length == 0 || (cancellable != null && cancellable.is_cancelled ())) {
                return false;
            }

            var launcher = new GLib.SubprocessLauncher (
                GLib.SubprocessFlags.STDOUT_PIPE | GLib.SubprocessFlags.STDERR_PIPE
            );
            launcher.setenv ("LC_ALL", "C", true);

            GLib.Subprocess proc;
            try {
                proc = launcher.spawnv (argv);
            } catch (GLib.Error e) {
                stderr_str = e.message;
                return false;
            }

            var op_cancellable = new GLib.Cancellable ();
            ulong cancel_id = 0;
            if (cancellable != null) {
                cancel_id = cancellable.connect (() => {
                    op_cancellable.cancel ();
                    proc.force_exit ();
                });
            }

            bool timed_out = false;
            uint timeout_id = GLib.Timeout.add_seconds (DEFAULT_TIMEOUT_SECONDS, () => {
                timed_out = true;
                op_cancellable.cancel ();
                proc.force_exit ();
                return GLib.Source.REMOVE;
            });

            try {
                string? out_buf = null;
                string? err_buf = null;
                yield proc.communicate_utf8_async (null, op_cancellable, out out_buf, out err_buf);
                stdout_str = out_buf ?? "";
                stderr_str = err_buf ?? "";
                return !timed_out && proc.get_successful ();
            } catch (GLib.Error e) {
                stderr_str = timed_out ? "remote command timed out" : e.message;
                return false;
            } finally {
                if (timeout_id != 0) {
                    GLib.Source.remove (timeout_id);
                }
                if (cancellable != null && cancel_id != 0) {
                    cancellable.disconnect (cancel_id);
                }
            }
        }

        public Gee.ArrayList<SshProfile> list_profiles () {
            var copy = new Gee.ArrayList<SshProfile> ();
            foreach (var p in profiles) {
                copy.add (p);
            }
            return copy;
        }

        public void save_profile (SshProfile prof) {
            if (prof.id.strip () == "") {
                prof.id = "ssh-" + GLib.Uuid.string_random ().substring (0, 8);
            }
            for (int i = 0; i < profiles.size; i++) {
                if (profiles[i].id == prof.id) {
                    profiles[i] = prof;
                    save_profiles ();
                    return;
                }
            }
            profiles.add (prof);
            save_profiles ();
        }

        public void delete_profile (string id) {
            for (int i = profiles.size - 1; i >= 0; i--) {
                if (profiles[i].id == id) {
                    profiles.remove_at (i);
                }
            }
            save_profiles ();
        }

        public async string mount_profile_async (
            SshProfile p,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            string local_path = yield mount_sshfs_async (p, cancellable);
            if (local_path.length == 0) {
                throw new GLib.IOError.FAILED ("Failed to mount remote SSHFS directory");
            }
            return local_path;
        }

        public async bool unmount_profile_async (
            SshProfile p,
            GLib.Cancellable? cancellable = null
        ) {
            return yield unmount_async (p, cancellable);
        }

        public async Gee.ArrayList<SlurmJob> query_squeue_async (
            SshProfile p,
            GLib.Cancellable? cancellable = null
        ) {
            return yield fetch_slurm_queue_async (p, cancellable);
        }

        public async bool test_connection_async (
            SshProfile p,
            GLib.Cancellable? cancellable = null
        ) {
            string[] argv = build_ssh_args (p, { "echo", "imladris-ok" });
            if (argv.length == 0) {
                return false;
            }
            string out_str;
            string err_str;
            bool ok = yield run_argv_async (argv, cancellable, out out_str, out err_str);
            return ok && out_str.contains ("imladris-ok");
        }

        public async string mount_sshfs_async (
            SshProfile p,
            GLib.Cancellable? cancellable = null
        ) {
            string mount_dir = GLib.Path.build_filename (
                GLib.Environment.get_user_cache_dir (),
                "imladris",
                "mounts",
                sanitize_id (p.id)
            );
            if (GLib.DirUtils.create_with_parents (mount_dir, 0700) != 0) {
                return "";
            }

            string[] argv = build_sshfs_args (p, mount_dir);
            if (argv.length == 0) {
                return "";
            }

            string out_str;
            string err_str;
            bool ok = yield run_argv_async (argv, cancellable, out out_str, out err_str);
            if (!ok) {
                return "";
            }

            p.mount_point = mount_dir;
            _active_mounts.add (mount_dir);
            return mount_dir;
        }

        public async bool unmount_async (
            SshProfile p,
            GLib.Cancellable? cancellable = null
        ) {
            string target = p.mount_point.strip ();
            if (target == "") {
                return true;
            }

            string out_str;
            string err_str;
            bool ok = yield run_argv_async (
                { "fusermount3", "-u", target },
                cancellable,
                out out_str,
                out err_str
            );
            if (!ok) {
                ok = yield run_argv_async (
                    { "fusermount", "-u", target },
                    cancellable,
                    out out_str,
                    out err_str
                );
            }
            if (!ok) {
                ok = yield run_argv_async (
                    { "umount", target },
                    cancellable,
                    out out_str,
                    out err_str
                );
            }

            _active_mounts.remove (target);
            if (ok) {
                p.mount_point = "";
            }
            return ok;
        }

        public const uint SHUTDOWN_UNMOUNT_TIMEOUT_MS = 1500;

        public static bool run_unmount_with_timeout (string[] argv, uint timeout_ms = SHUTDOWN_UNMOUNT_TIMEOUT_MS) {
            try {
                var proc = new GLib.Subprocess.newv (
                    argv,
                    GLib.SubprocessFlags.STDOUT_SILENCE | GLib.SubprocessFlags.STDERR_SILENCE
                );
                var ctx = new GLib.MainContext ();
                var loop = new GLib.MainLoop (ctx, false);
                bool finished = false;
                bool ok = false;

                ctx.push_thread_default ();
                try {
                    proc.wait_check_async.begin (null, (obj, res) => {
                        try {
                            ok = proc.wait_check_async.end (res);
                        } catch (GLib.Error e) {
                            ok = false;
                        }
                        finished = true;
                        loop.quit ();
                    });

                    var timeout_src = new GLib.TimeoutSource (timeout_ms);
                    timeout_src.set_callback (() => {
                        if (!finished) {
                            proc.force_exit ();
                            finished = true;
                            loop.quit ();
                        }
                        return GLib.Source.REMOVE;
                    });
                    timeout_src.attach (ctx);

                    loop.run ();
                } finally {
                    ctx.pop_thread_default ();
                }
                return ok;
            } catch (GLib.Error e) {
                return false;
            }
        }

        public void unmount_all_sync () {
            var to_unmount = new Gee.ArrayList<string> ();
            foreach (string m in _active_mounts) {
                if (m != "") {
                    to_unmount.add (m);
                }
            }
            foreach (var p in profiles) {
                if (p.mount_point != "" && !to_unmount.contains (p.mount_point)) {
                    to_unmount.add (p.mount_point);
                }
                p.mount_point = "";
            }

            foreach (string mount_dir in to_unmount) {
                if (run_unmount_with_timeout ({ "fusermount3", "-uz", mount_dir })) {
                    continue;
                }
                if (run_unmount_with_timeout ({ "fusermount", "-uz", mount_dir })) {
                    continue;
                }
                run_unmount_with_timeout ({ "umount", "-l", mount_dir });
            }
            _active_mounts.clear ();
        }

        public static Gee.ArrayList<SlurmJob> parse_slurm_output (string output) {
            var jobs = new Gee.ArrayList<SlurmJob> ();
            foreach (string raw_line in output.split ("\n")) {
                string line = raw_line.strip ();
                if (line == "") {
                    continue;
                }
                string[] cols = line.split ("|", 6);
                if (cols.length >= 6) {
                    jobs.add (new SlurmJob (
                        cols[0].strip (),
                        cols[1].strip (),
                        cols[2].strip (),
                        cols[3].strip (),
                        cols[4].strip (),
                        cols[5].strip ()
                    ));
                }
            }
            return jobs;
        }

        public async Gee.ArrayList<SlurmJob> fetch_slurm_queue_async (
            SshProfile p,
            GLib.Cancellable? cancellable = null
        ) {
            string[] argv = build_ssh_args (
                p,
                { "squeue", "-u", "$USER", "-h", "-o", "\"%i|%j|%T|%M|%D|%P\"" }
            );
            if (argv.length == 0) {
                return new Gee.ArrayList<SlurmJob> ();
            }

            string out_str;
            string err_str;
            bool ok = yield run_argv_async (argv, cancellable, out out_str, out err_str);
            if (!ok) {
                return new Gee.ArrayList<SlurmJob> ();
            }

            return parse_slurm_output (out_str);
        }
    }
}
