// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Json;
using Imladris.Core;

namespace Imladris.Services {

    public class PalantirExecutionResult : GLib.Object {
        public string chunk_id { get; set; default = ""; }
        public string status { get; set; default = "ok"; }
        public string stdout_text { get; set; default = ""; }
        public string stderr_text { get; set; default = ""; }
        public string? plot_path { get; set; default = null; }
        public string? plot_b64 { get; set; default = null; }
        public int64 duration_ms { get; set; default = 0; }
        public bool cached { get; set; default = false; }
    }

    /**
     * Vala client for the standalone C++20 imladris-palantir-agent compute daemon.
     * Communicates using Content-Length framed JSON-RPC 2.0 over stdio.
     */
    public class PalantirComputeClient : GLib.Object {
        private GLib.Subprocess? proc = null;
        private GLib.OutputStream? to_agent = null;
        private GLib.DataInputStream? from_agent = null;
        private int64 next_id = 1;
        private bool running = false;
        private GLib.Mutex write_mu = GLib.Mutex ();

        public static string? resolve_agent_binary () {
            string? env_bin = GLib.Environment.get_variable ("IMLADRIS_PALANTIR_BIN");
            if (env_bin != null && env_bin.length > 0 && GLib.FileUtils.test (env_bin, GLib.FileTest.IS_EXECUTABLE)) {
                return env_bin;
            }
            try {
                string? self_exe = GLib.FileUtils.read_link ("/proc/self/exe");
                if (self_exe != null) {
                    string sibling = GLib.Path.build_filename (GLib.Path.get_dirname (self_exe), "imladris-palantir-agent");
                    if (GLib.FileUtils.test (sibling, GLib.FileTest.IS_EXECUTABLE)) {
                        return sibling;
                    }
                }
            } catch (GLib.Error e) {}

            string flatpak_bin = "/app/libexec/imladris-palantir-agent";
            if (GLib.FileUtils.test (flatpak_bin, GLib.FileTest.IS_EXECUTABLE)) {
                return flatpak_bin;
            }

            string libexec_bin = GLib.Path.build_filename (Imladris.LIBEXECDIR, "imladris-palantir-agent");
            if (GLib.FileUtils.test (libexec_bin, GLib.FileTest.IS_EXECUTABLE)) {
                return libexec_bin;
            }
            return null;
        }

        public bool is_running () {
            return running && proc != null;
        }

        public void start () throws GLib.Error {
            if (is_running ()) return;
            string? bin = resolve_agent_binary ();
            if (bin == null) {
                throw new GLib.IOError.NOT_FOUND ("imladris-palantir-agent binary not found.");
            }
            var launcher = new GLib.SubprocessLauncher (
                GLib.SubprocessFlags.STDIN_PIPE | GLib.SubprocessFlags.STDOUT_PIPE
            );
            proc = launcher.spawnv ({ bin });
            to_agent = proc.get_stdin_pipe ();
            from_agent = new GLib.DataInputStream (proc.get_stdout_pipe ());
            from_agent.newline_type = GLib.DataStreamNewlineType.ANY;
            running = true;
        }

        public void stop () {
            running = false;
            if (proc != null) {
                proc.force_exit ();
                proc = null;
            }
            to_agent = null;
            from_agent = null;
        }

        private void write_framed (string json_payload) throws GLib.Error {
            write_mu.lock ();
            try {
                if (!is_running () || to_agent == null) {
                    throw new GLib.IOError.CLOSED ("Palantir agent is not running.");
                }
                uint8[] body = json_payload.data;
                string header = "Content-Length: %u\r\n\r\n".printf (body.length);
                to_agent.write_all (header.data, null, null);
                to_agent.write_all (body, null, null);
                to_agent.flush (null);
            } finally {
                write_mu.unlock ();
            }
        }

        private string read_framed () throws GLib.Error {
            if (from_agent == null) {
                throw new GLib.IOError.CLOSED ("Palantir agent stdout is closed.");
            }
            int64 content_len = -1;
            while (true) {
                string? line = from_agent.read_line (null, null);
                if (line == null) {
                    throw new GLib.IOError.CLOSED ("EOF reading from Palantir agent.");
                }
                if (line.length == 0) {
                    break;
                }
                if (line.down ().has_prefix ("content-length:")) {
                    content_len = int64.parse (line.substring (15).strip ());
                }
            }
            if (content_len <= 0 || content_len > 64 * 1024 * 1024) {
                throw new GLib.IOError.INVALID_DATA ("Invalid Content-Length from Palantir agent.");
            }
            uint8[] buf = new uint8[content_len + 1];
            size_t bytes_read = 0;
            from_agent.read_all (buf[0:content_len], out bytes_read, null);
            if ((int64) bytes_read != content_len) {
                throw new GLib.IOError.PARTIAL_INPUT ("Truncated frame from Palantir agent.");
            }
            buf[bytes_read] = 0;
            return (string) buf;
        }

        public string start_session (
            string language,
            string workspace_dir,
            string? env_path = null,
            bool airgapped = false
        ) throws GLib.Error {
            start ();
            int64 id = next_id++;
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("jsonrpc"); b.add_string_value ("2.0");
            b.set_member_name ("id"); b.add_int_value (id);
            b.set_member_name ("method"); b.add_string_value ("session.start");
            b.set_member_name ("params");
            b.begin_object ();
            b.set_member_name ("language"); b.add_string_value (language);
            b.set_member_name ("workspace_dir"); b.add_string_value (workspace_dir);
            b.set_member_name ("env_path");
            if (env_path != null) b.add_string_value (env_path); else b.add_null_value ();
            bool eff_airgapped = airgapped || SettingsManager.get_default ().is_airgapped ();
            b.set_member_name ("airgapped"); b.add_boolean_value (eff_airgapped);
            b.end_object ();
            b.end_object ();

            var gen = new Json.Generator ();
            gen.set_root (b.get_root ());
            write_framed (gen.to_data (null));

            string resp_json = read_framed ();
            var parser = new Json.Parser ();
            parser.load_from_data (resp_json, -1);
            var obj = parser.get_root ().get_object ();
            if (obj.has_member ("error")) {
                var err_obj = obj.get_object_member ("error");
                throw new GLib.IOError.FAILED ("Palantir error (%lld): %s",
                    err_obj.get_int_member ("code"),
                    err_obj.get_string_member ("message"));
            }
            return obj.get_object_member ("result").get_string_member ("session_id");
        }

        public void send_interrupt_async_safe (string session_id) throws GLib.Error {
            int64 id = GLib.AtomicInt.add (ref next_int_id, 1);
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("jsonrpc"); b.add_string_value ("2.0");
            b.set_member_name ("id"); b.add_int_value (id);
            b.set_member_name ("method"); b.add_string_value ("chunk.interrupt");
            b.set_member_name ("params");
            b.begin_object ();
            b.set_member_name ("session_id"); b.add_string_value (session_id);
            b.end_object ();
            b.end_object ();
            var gen = new Json.Generator ();
            gen.set_root (b.get_root ());
            write_framed (gen.to_data (null));
        }

        private int next_int_id = 100000;

        public bool interrupt_session (string session_id) throws GLib.Error {
            int64 id = next_id++;
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("jsonrpc"); b.add_string_value ("2.0");
            b.set_member_name ("id"); b.add_int_value (id);
            b.set_member_name ("method"); b.add_string_value ("chunk.interrupt");
            b.set_member_name ("params");
            b.begin_object ();
            b.set_member_name ("session_id"); b.add_string_value (session_id);
            b.end_object ();
            b.end_object ();
            var gen = new Json.Generator ();
            gen.set_root (b.get_root ());
            write_framed (gen.to_data (null));
            string resp = read_framed ();
            return resp.contains ("\"interrupted\":true");
        }

        public PalantirExecutionResult execute_chunk (
            string session_id,
            string chunk_id,
            string code,
            string? cache_key = null,
            bool scratchpad = false
        ) throws GLib.Error {
            int64 id = next_id++;
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("jsonrpc"); b.add_string_value ("2.0");
            b.set_member_name ("id"); b.add_int_value (id);
            b.set_member_name ("method"); b.add_string_value ("chunk.execute");
            b.set_member_name ("params");
            b.begin_object ();
            b.set_member_name ("session_id"); b.add_string_value (session_id);
            b.set_member_name ("chunk_id"); b.add_string_value (chunk_id);
            b.set_member_name ("code"); b.add_string_value (code);
            b.set_member_name ("cache_key");
            if (cache_key != null) b.add_string_value (cache_key); else b.add_null_value ();
            b.set_member_name ("scratchpad"); b.add_boolean_value (scratchpad);
            b.end_object ();
            b.end_object ();

            var gen = new Json.Generator ();
            gen.set_root (b.get_root ());
            write_framed (gen.to_data (null));

            var res = new PalantirExecutionResult ();
            res.chunk_id = chunk_id;

            while (true) {
                string msg = read_framed ();
                var parser = new Json.Parser ();
                parser.load_from_data (msg, -1);
                var obj = parser.get_root ().get_object ();
                if (obj.has_member ("method")) {
                    string method = obj.get_string_member ("method");
                    var params = obj.get_object_member ("params");
                    if (method == "stream.stdout") {
                        res.stdout_text += params.get_string_member ("text");
                    } else if (method == "stream.stderr") {
                        res.stderr_text += params.get_string_member ("text");
                    } else if (method == "display.artifact") {
                        if (params.has_member ("path") && !params.get_null_member ("path")) {
                            res.plot_path = params.get_string_member ("path");
                        }
                        if (params.has_member ("data_b64") && !params.get_null_member ("data_b64")) {
                            res.plot_b64 = params.get_string_member ("data_b64");
                        }
                    } else if (method == "chunk.done") {
                        res.status = params.get_string_member ("status");
                        res.duration_ms = params.get_int_member ("duration_ms");
                        res.cached = params.get_boolean_member ("cached");
                    }
                } else if (obj.has_member ("id")) {
                    int64 resp_id = obj.get_int_member ("id");
                    if (resp_id != id) {
                        // Ignore out-of-band interrupt response while waiting for execute_chunk id.
                        continue;
                    }
                    if (obj.has_member ("error")) {
                        var err_obj = obj.get_object_member ("error");
                        throw new GLib.IOError.FAILED ("Palantir execute error: %s", err_obj.get_string_member ("message"));
                    }
                    break;
                }
            }
            return res;
        }

        public string inspect_env_json (string session_id) throws GLib.Error {
            int64 id = next_id++;
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("jsonrpc"); b.add_string_value ("2.0");
            b.set_member_name ("id"); b.add_int_value (id);
            b.set_member_name ("method"); b.add_string_value ("env.inspect");
            b.set_member_name ("params");
            b.begin_object ();
            b.set_member_name ("session_id"); b.add_string_value (session_id);
            b.end_object ();
            b.end_object ();
            var gen = new Json.Generator ();
            gen.set_root (b.get_root ());
            write_framed (gen.to_data (null));
            return read_framed ();
        }
    }
}
