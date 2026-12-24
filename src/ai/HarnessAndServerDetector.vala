// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Soup;
using Json;

namespace Imladris.Ai {

    public class DetectedHarness : GLib.Object {
        public string id { get; construct; }
        public string display_name { get; construct; }
        public string binary_name { get; construct; }
        public string binary_path { get; construct; }

        public DetectedHarness (string id, string display_name, string binary_name, string binary_path) {
            GLib.Object (
                id: id,
                display_name: display_name,
                binary_name: binary_name,
                binary_path: binary_path
            );
        }
    }

    public class DetectedLocalServer : GLib.Object {
        public string id { get; construct; }
        public string display_name { get; construct; }
        public string base_url { get; construct; }
        public bool online { get; set; default = false; }
        public string first_model { get; set; default = ""; }

        public DetectedLocalServer (string id, string display_name, string base_url) {
            GLib.Object (id: id, display_name: display_name, base_url: base_url);
        }
    }

    /**
     * Automatically detects installed worldwide AI coding/research CLI harnesses
     * and probes local OpenAI-compatible inference servers (LM Studio, llama.cpp,
     * Ollama, Unsloth / vLLM / Strata, Jan).
     */
    public class HarnessAndServerDetector : GLib.Object {

        private struct HarnessSpec {
            string id;
            string display_name;
            string binary;
        }

        private const HarnessSpec[] KNOWN_HARNESSES = {
            { "claude-code", "Claude Code", "claude" },
            { "codex-cli", "OpenAI Codex CLI", "codex" },
            { "gemini-cli", "Gemini CLI", "gemini" },
            { "opencode", "OpenCode", "opencode" },
            { "aider", "Aider", "aider" },
            { "goose", "Goose", "goose" },
            { "qwen-code", "Qwen Code", "qwen" },
            { "continue-cli", "Continue CLI", "cn" },
            { "ollama-cli", "Ollama CLI", "ollama" }
        };

        private static string? find_binary (string name) {
            string? path = GLib.Environment.find_program_in_path (name);
            if (path != null && GLib.FileUtils.test (path, GLib.FileTest.IS_EXECUTABLE)) {
                return path;
            }
            string home = GLib.Environment.get_home_dir ();
            string[] extra_dirs = {
                GLib.Path.build_filename (home, ".local", "bin"),
                GLib.Path.build_filename (home, ".npm-global", "bin"),
                GLib.Path.build_filename (home, ".bun", "bin"),
                GLib.Path.build_filename (home, ".cargo", "bin"),
                "/app/toolchain/bin"
            };
            foreach (string dir in extra_dirs) {
                string candidate = GLib.Path.build_filename (dir, name);
                if (GLib.FileUtils.test (candidate, GLib.FileTest.IS_EXECUTABLE)) {
                    return candidate;
                }
            }
            return null;
        }

        public static Gee.ArrayList<DetectedHarness> detect_installed_harnesses () {
            var found = new Gee.ArrayList<DetectedHarness> ();
            foreach (var spec in KNOWN_HARNESSES) {
                string? bin_path = find_binary (spec.binary);
                if (bin_path != null) {
                    found.add (new DetectedHarness (spec.id, spec.display_name, spec.binary, bin_path));
                }
            }
            return found;
        }

        public static Gee.ArrayList<DetectedLocalServer> known_local_servers () {
            var list = new Gee.ArrayList<DetectedLocalServer> ();
            list.add (new DetectedLocalServer ("lmstudio", "LM Studio", "http://127.0.0.1:1234/v1"));
            list.add (new DetectedLocalServer ("llamacpp", "llama.cpp Server", "http://127.0.0.1:8080/v1"));
            list.add (new DetectedLocalServer ("ollama", "Ollama", "http://127.0.0.1:11434/v1"));
            list.add (new DetectedLocalServer ("unsloth-vllm", "Unsloth / vLLM / Strata", "http://127.0.0.1:8000/v1"));
            list.add (new DetectedLocalServer ("jan", "Jan Local Server", "http://127.0.0.1:1337/v1"));
            return list;
        }

        private const size_t MAX_MODELS_RESPONSE_BYTES = 1024 * 1024; // 1 MiB safety cap

        private static async void probe_one_server_async (Soup.Session session, DetectedLocalServer srv) {
            var msg = new Soup.Message ("GET", srv.base_url + "/models");
            msg.request_headers.append ("Accept", "application/json");
            try {
                var bytes = yield session.send_and_read_async (msg, GLib.Priority.DEFAULT, null);
                if (msg.status_code >= 200 && msg.status_code < 300 && bytes != null && bytes.get_size () <= MAX_MODELS_RESPONSE_BYTES) {
                    srv.online = true;
                    unowned uint8[] raw = bytes.get_data ();
                    var sb = new GLib.StringBuilder.sized (raw.length + 1);
                    sb.append_len ((string) raw, (ssize_t) raw.length);
                    try {
                        var parser = new Json.Parser ();
                        parser.load_from_data (sb.str, -1);
                        var root = parser.get_root ();
                        if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
                            var obj = root.get_object ();
                            if (obj.has_member ("data") && !obj.get_null_member ("data") && obj.get_member ("data").get_node_type () == Json.NodeType.ARRAY) {
                                var arr = obj.get_array_member ("data");
                                if (arr.get_length () > 0 && arr.get_element (0).get_node_type () == Json.NodeType.OBJECT) {
                                    var first = arr.get_object_element (0);
                                    if (first.has_member ("id") && !first.get_null_member ("id") && first.get_member ("id").get_value_type () == typeof (string)) {
                                        srv.first_model = first.get_string_member ("id");
                                    }
                                }
                            }
                        }
                    } catch (GLib.Error pe) {}
                }
            } catch (GLib.Error e) {
                srv.online = false;
            }
        }

        public static async Gee.ArrayList<DetectedLocalServer> probe_local_servers_async () {
            var servers = known_local_servers ();
            var session = new Soup.Session () {
                timeout = 2,
                user_agent = "Imladris-Server-Probe/1.0"
            };
            int remaining = servers.size;
            if (remaining == 0) return servers;

            GLib.SourceFunc callback = probe_local_servers_async.callback;
            foreach (var srv in servers) {
                probe_one_server_async.begin (session, srv, (obj, res) => {
                    probe_one_server_async.end (res);
                    remaining--;
                    if (remaining == 0) {
                        callback ();
                    }
                });
            }
            yield;
            return servers;
        }
    }
}
