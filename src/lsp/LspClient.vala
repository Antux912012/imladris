// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gee;
using Json;

namespace Imladris.Lsp {

    public class LspLocation : GLib.Object {
        public string uri { get; set; default = ""; }
        public int line { get; set; default = 0; }
        public int character { get; set; default = 0; }

        public LspLocation (string uri = "", int line = 0, int character = 0) {
            this.uri = uri;
            this.line = line;
            this.character = character;
        }
    }

    public class LspDiagnostic : GLib.Object {
        public int line { get; set; default = 0; }
        public int col_start { get; set; default = 0; }
        public int col_end { get; set; default = 0; }
        public int severity { get; set; default = 1; }
        public string message { get; set; default = ""; }

        public LspDiagnostic (
            int line = 0,
            int col_start = 0,
            int col_end = 0,
            int severity = 1,
            string message = ""
        ) {
            this.line = line;
            this.col_start = col_start;
            this.col_end = col_end;
            this.severity = severity;
            this.message = message;
        }
    }

    public class LspCompletionItem : GLib.Object {
        public string label { get; set; default = ""; }
        public string insert_text { get; set; default = ""; }
        public string detail { get; set; default = ""; }
        public int kind { get; set; default = 1; }

        public LspCompletionItem (
            string label = "",
            string insert_text = "",
            string detail = "",
            int kind = 1
        ) {
            this.label = label;
            this.insert_text = insert_text != "" ? insert_text : label;
            this.detail = detail;
            this.kind = kind;
        }
    }

    [CCode (cname = "getpid", cheader_filename = "unistd.h")]
    internal extern int imladris_lsp_getpid ();

    internal class LspPendingRequest {
        public SourceFunc? callback;
        public Json.Node? result = null;
        public bool completed = false;
        public uint timeout_id = 0;
    }

    /**
     * Communicates with language servers over JSON-RPC 2.0 stdin/stdout pipes.
     */
    public class LspClient : GLib.Object {
        private const uint REQUEST_TIMEOUT_SECONDS = 10;

        private static Gee.HashMap<string, LspClient>? _clients = null;

        public signal void diagnostics_received (string uri, Gee.ArrayList<LspDiagnostic> diags);

        public string language_id { get; private set; }
        public bool is_running { get; private set; default = false; }
        public bool is_initialized { get; private set; default = false; }
        private Gee.ArrayQueue<string> _write_queue = new Gee.ArrayQueue<string> ();
        private bool _is_writing = false;

        private GLib.Subprocess? _proc = null;
        private GLib.DataInputStream? _stdout_stream = null;
        private GLib.OutputStream? _stdin_stream = null;
        private GLib.Cancellable? _io_cancellable = null;
        private int _next_id = 1;
        private Gee.HashMap<int, LspPendingRequest> _pending_requests;
        private Gee.HashMap<string, int> _doc_versions;

        private LspClient (string lang_id) {
            this.language_id = lang_id;
            this._pending_requests = new Gee.HashMap<int, LspPendingRequest> ();
            this._doc_versions = new Gee.HashMap<string, int> ();
        }

        public static string normalize_language_id (string lang_id) {
            string low = lang_id.strip ().down ();
            switch (low) {
                case "python3":
                case "py":
                case "quarto-python":
                    return "python";
                case "rmd":
                case "quarto-r":
                case "rscript":
                    return "r";
                default:
                    return low;
            }
        }

        public static LspClient get_for_language (string lang_id) {
            if (_clients == null) {
                _clients = new Gee.HashMap<string, LspClient> ();
            }
            string norm = normalize_language_id (lang_id);
            if (_clients.has_key (norm)) {
                return _clients[norm];
            }
            var client = new LspClient (norm);
            _clients[norm] = client;
            return client;
        }

        public static string[]? detect_server_command (string lang_id) {
            string norm = normalize_language_id (lang_id);
            if (norm == "python") {
                string? pyright = GLib.Environment.find_program_in_path ("pyright-langserver");
                if (pyright != null) {
                    return { pyright, "--stdio" };
                }
                string? pylsp = GLib.Environment.find_program_in_path ("pylsp");
                if (pylsp != null) {
                    return { pylsp };
                }
                string? ruff = GLib.Environment.find_program_in_path ("ruff");
                if (ruff != null) {
                    return { ruff, "server" };
                }
                return null;
            }

            if (norm == "r") {
                string? r_bin = GLib.Environment.find_program_in_path ("R");
                if (r_bin != null) {
                    return { r_bin, "--slave", "-e", "languageserver::run()" };
                }
                return null;
            }

            if (norm == "lean" || norm == "lean4") {
                string? lake_bin = GLib.Environment.find_program_in_path ("lake");
                if (lake_bin != null) {
                    return { lake_bin, "serve" };
                }
                string? lean_bin = GLib.Environment.find_program_in_path ("lean");
                if (lean_bin != null) {
                    return { lean_bin, "--server" };
                }
                string elan_lean = GLib.Path.build_filename (GLib.Environment.get_home_dir (), ".elan", "bin", "lean");
                if (GLib.FileUtils.test (elan_lean, GLib.FileTest.IS_EXECUTABLE)) {
                    return { elan_lean, "--server" };
                }
                return null;
            }

            if (norm == "latex" || norm == "tex") {
                string? texlab = GLib.Environment.find_program_in_path ("texlab");
                if (texlab != null) {
                    return { texlab };
                }
                return null;
            }

            if (norm == "typescript" || norm == "ts" || norm == "javascript" || norm == "js") {
                string? tsserver = GLib.Environment.find_program_in_path ("typescript-language-server");
                if (tsserver != null) {
                    return { tsserver, "--stdio" };
                }
                return null;
            }

            return null;
        }

        public static string encode_jsonrpc_message (string json_body) {
            int byte_len = json_body.data.length;
            return "Content-Length: %d\r\n\r\n%s".printf (byte_len, json_body);
        }

        public static Gee.ArrayList<LspDiagnostic> try_parse_lsp_diagnostics (string params_json) {
            string unused_uri;
            return try_parse_lsp_diagnostics_with_uri (params_json, out unused_uri);
        }

        public static Gee.ArrayList<LspDiagnostic> try_parse_lsp_diagnostics_with_uri (
            string params_json,
            out string uri
        ) {
            uri = "";
            var list = new Gee.ArrayList<LspDiagnostic> ();
            if (params_json.strip () == "") {
                return list;
            }

            try {
                var parser = new Json.Parser ();
                parser.load_from_data (params_json, -1);
                var root = parser.get_root ();
                if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                    return list;
                }
                var obj = root.get_object ();
                if (obj.has_member ("uri") && !obj.get_null_member ("uri")) {
                    uri = obj.get_string_member ("uri");
                }
                if (!obj.has_member ("diagnostics") || obj.get_null_member ("diagnostics")) {
                    return list;
                }
                var arr = obj.get_array_member ("diagnostics");
                if (arr == null) {
                    return list;
                }
                uint len = arr.get_length ();
                for (uint i = 0; i < len; i++) {
                    var item_node = arr.get_element (i);
                    if (item_node == null || item_node.get_node_type () != Json.NodeType.OBJECT) {
                        continue;
                    }
                    var d = item_node.get_object ();
                    int line = 0;
                    int col_start = 0;
                    int col_end = 0;
                    if (d.has_member ("range") && !d.get_null_member ("range")) {
                        var range = d.get_object_member ("range");
                        if (range.has_member ("start") && !range.get_null_member ("start")) {
                            var st = range.get_object_member ("start");
                            if (st.has_member ("line")) {
                                line = (int) st.get_int_member ("line");
                            }
                            if (st.has_member ("character")) {
                                col_start = (int) st.get_int_member ("character");
                            }
                        }
                        if (range.has_member ("end") && !range.get_null_member ("end")) {
                            var en = range.get_object_member ("end");
                            if (en.has_member ("character")) {
                                col_end = (int) en.get_int_member ("character");
                            }
                        }
                    }
                    int severity = 1;
                    if (d.has_member ("severity") && !d.get_null_member ("severity")) {
                        severity = (int) d.get_int_member ("severity");
                    }
                    string message = "";
                    if (d.has_member ("message") && !d.get_null_member ("message")) {
                        message = d.get_string_member ("message");
                    }
                    list.add (new LspDiagnostic (line, col_start, col_end, severity, message));
                }
            } catch (GLib.Error e) {
                GLib.debug ("LspClient: failed to parse diagnostics JSON: %s", e.message);
            }

            return list;
        }

        private async void write_message_async (string json_body) {
            if (_stdin_stream == null || !is_running) {
                return;
            }
            _write_queue.offer (json_body);
            if (_is_writing) {
                return;
            }
            _is_writing = true;
            while (!_write_queue.is_empty && _stdin_stream != null && is_running) {
                string next_body = _write_queue.poll ();
                string framed = encode_jsonrpc_message (next_body);
                try {
                    size_t bytes_written = 0;
                    yield _stdin_stream.write_all_async (
                        framed.data,
                        GLib.Priority.DEFAULT,
                        _io_cancellable,
                        out bytes_written
                    );
                } catch (GLib.Error e) {
                    GLib.debug ("LspClient: write error: %s", e.message);
                    break;
                }
            }
            _is_writing = false;
        }

        private async Json.Node? send_request_async (
            string method,
            Json.Node params_node,
            GLib.Cancellable? cancellable = null
        ) {
            if (!is_running || _stdin_stream == null) {
                return null;
            }
            if (cancellable != null && cancellable.is_cancelled ()) {
                return null;
            }

            int req_id = _next_id++;
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("jsonrpc");
            b.add_string_value ("2.0");
            b.set_member_name ("id");
            b.add_int_value (req_id);
            b.set_member_name ("method");
            b.add_string_value (method);
            b.set_member_name ("params");
            b.add_value (params_node);
            b.end_object ();

            var gen = new Json.Generator ();
            gen.set_root (b.get_root ());
            string body = gen.to_data (null);

            var pending = new LspPendingRequest ();
            pending.callback = send_request_async.callback;
            _pending_requests[req_id] = pending;

            ulong cancel_id = 0;
            if (cancellable != null) {
                cancel_id = cancellable.connect (() => {
                    if (!pending.completed) {
                        pending.completed = true;
                        _pending_requests.unset (req_id);
                        if (pending.timeout_id != 0) {
                            GLib.Source.remove (pending.timeout_id);
                            pending.timeout_id = 0;
                        }
                        if (pending.callback != null) {
                            SourceFunc cb = (owned) pending.callback;
                            pending.callback = null;
                            GLib.Idle.add ((owned) cb);
                        }
                    }
                });
            }

            pending.timeout_id = GLib.Timeout.add_seconds (REQUEST_TIMEOUT_SECONDS, () => {
                pending.timeout_id = 0;
                if (!pending.completed) {
                    pending.completed = true;
                    _pending_requests.unset (req_id);
                    if (pending.callback != null) {
                        SourceFunc cb = (owned) pending.callback;
                        pending.callback = null;
                        cb ();
                    }
                }
                return GLib.Source.REMOVE;
            });

            write_message_async.begin (body);

            if (!pending.completed) {
                yield;
            }

            if (cancellable != null && cancel_id != 0) {
                cancellable.disconnect (cancel_id);
            }
            if (pending.timeout_id != 0) {
                GLib.Source.remove (pending.timeout_id);
                pending.timeout_id = 0;
            }

            return pending.result;
        }

        private void send_notification (string method, Json.Node params_node) {
            if (!is_running || _stdin_stream == null) {
                return;
            }
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("jsonrpc");
            b.add_string_value ("2.0");
            b.set_member_name ("method");
            b.add_string_value (method);
            b.set_member_name ("params");
            b.add_value (params_node);
            b.end_object ();

            var gen = new Json.Generator ();
            gen.set_root (b.get_root ());
            write_message_async.begin (gen.to_data (null));
        }

        private async void read_loop_async () {
            while (is_running && _stdout_stream != null) {
                try {
                    int content_length = -1;
                    while (true) {
                        size_t line_len = 0;
                        string? line = yield _stdout_stream.read_line_utf8_async (
                            GLib.Priority.DEFAULT,
                            _io_cancellable,
                            out line_len
                        );
                        if (line == null) {
                            shutdown ();
                            return;
                        }
                        string trimmed = line.strip ();
                        if (trimmed == "") {
                            break;
                        }
                        if (trimmed.down ().has_prefix ("content-length:")) {
                            string num_str = trimmed.substring ("content-length:".length).strip ();
                            content_length = int.parse (num_str);
                        }
                    }

                    if (content_length <= 0 || content_length > 16 * 1024 * 1024) {
                        continue;
                    }

                    uint8[] buf = new uint8[content_length + 1];
                    size_t bytes_read = 0;
                    bool read_ok = yield _stdout_stream.read_all_async (
                        buf[0:content_length],
                        GLib.Priority.DEFAULT,
                        _io_cancellable,
                        out bytes_read
                    );
                    if (!read_ok || (int) bytes_read < content_length) {
                        shutdown ();
                        return;
                    }
                    buf[content_length] = 0;

                    string payload = (string) buf;
                    if (!payload.validate ()) {
                        GLib.debug ("LspClient: invalid UTF-8 payload, skipping");
                        continue;
                    }
                    dispatch_incoming_json (payload);
                } catch (GLib.Error e) {
                    if (!(_io_cancellable != null && _io_cancellable.is_cancelled ())) {
                        GLib.debug ("LspClient: read loop ended: %s", e.message);
                    }
                    shutdown ();
                    return;
                }
            }
        }

        private void dispatch_incoming_json (string payload) {
            try {
                var parser = new Json.Parser ();
                parser.load_from_data (payload, -1);
                var root = parser.get_root ();
                if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                    return;
                }
                var obj = root.get_object ();

                if (obj.has_member ("id") && !obj.get_null_member ("id") &&
                    (obj.has_member ("result") || obj.has_member ("error"))) {
                    var id_node = obj.get_member ("id");
                    if (id_node == null || id_node.get_node_type () != Json.NodeType.VALUE ||
                        !id_node.get_value ().holds (typeof (int64))) {
                        return;
                    }
                    int req_id = (int) id_node.get_int ();
                    if (_pending_requests.has_key (req_id)) {
                        var pending = _pending_requests[req_id];
                        _pending_requests.unset (req_id);
                        if (obj.has_member ("result")) {
                            pending.result = obj.get_member ("result").copy ();
                        }
                        pending.completed = true;
                        if (pending.timeout_id != 0) {
                            GLib.Source.remove (pending.timeout_id);
                            pending.timeout_id = 0;
                        }
                        if (pending.callback != null) {
                            SourceFunc cb = (owned) pending.callback;
                            pending.callback = null;
                            cb ();
                        }
                    }
                    return;
                }

                if (obj.has_member ("method") && !obj.get_null_member ("method")) {
                    string method = obj.get_string_member ("method");
                    if (obj.has_member ("id") && !obj.get_null_member ("id")) {
                        // Reply minimally to server-initiated requests to avoid deadlocking the server
                        var rb = new Json.Builder ();
                        rb.begin_object ();
                        rb.set_member_name ("jsonrpc");
                        rb.add_string_value ("2.0");
                        rb.set_member_name ("id");
                        rb.add_value (obj.get_member ("id").copy ());
                        rb.set_member_name ("result");
                        rb.add_null_value ();
                        rb.end_object ();
                        var rgen = new Json.Generator ();
                        rgen.set_root (rb.get_root ());
                        write_message_async.begin (rgen.to_data (null));
                        return;
                    }
                    if (method == "textDocument/publishDiagnostics" &&
                        obj.has_member ("params") && !obj.get_null_member ("params")) {
                        var gen = new Json.Generator ();
                        gen.set_root (obj.get_member ("params"));
                        string params_json = gen.to_data (null);
                        string uri;
                        var diags = try_parse_lsp_diagnostics_with_uri (params_json, out uri);
                        if (uri != "") {
                            diagnostics_received (uri, diags);
                        }
                    }
                }
            } catch (GLib.Error e) {
                GLib.debug ("LspClient: invalid JSON-RPC payload: %s", e.message);
            }
        }

        public async bool initialize_async (string root_uri, GLib.Cancellable? cancellable = null) {
            if (is_initialized && is_running) {
                return true;
            }

            string[]? cmd = detect_server_command (language_id);
            if (cmd == null || cmd.length == 0) {
                return false;
            }

            try {
                var launcher = new GLib.SubprocessLauncher (
                    GLib.SubprocessFlags.STDIN_PIPE |
                    GLib.SubprocessFlags.STDOUT_PIPE |
                    GLib.SubprocessFlags.STDERR_SILENCE
                );
                _proc = launcher.spawnv (cmd);
                _stdin_stream = _proc.get_stdin_pipe ();
                _stdout_stream = new GLib.DataInputStream (_proc.get_stdout_pipe ());
                _io_cancellable = new GLib.Cancellable ();
                is_running = true;
            } catch (GLib.Error e) {
                GLib.debug ("LspClient: failed to spawn LSP server for %s: %s", language_id, e.message);
                is_running = false;
                return false;
            }

            read_loop_async.begin ();
            var watched_proc = _proc;
            watched_proc.wait_async.begin (_io_cancellable, (obj, res) => {
                try {
                    watched_proc.wait_async.end (res);
                } catch (GLib.Error e) {
                    // ignore cancellation
                }
                if (is_running && _proc == watched_proc) {
                    shutdown ();
                }
            });

            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("processId");
            b.add_int_value (imladris_lsp_getpid ());
            b.set_member_name ("rootUri");
            b.add_string_value (root_uri);
            b.set_member_name ("capabilities");
            b.begin_object ();
            b.set_member_name ("textDocument");
            b.begin_object ();
            b.set_member_name ("completion");
            b.begin_object ();
            b.set_member_name ("completionItem");
            b.begin_object ();
            b.set_member_name ("snippetSupport");
            b.add_boolean_value (false);
            b.end_object ();
            b.end_object ();
            b.end_object ();
            b.end_object ();
            b.end_object ();

            var res = yield send_request_async ("initialize", b.get_root (), cancellable);
            if (res == null) {
                shutdown ();
                return false;
            }

            var init_notif = new Json.Builder ();
            init_notif.begin_object ();
            init_notif.end_object ();
            send_notification ("initialized", init_notif.get_root ());
            is_initialized = true;
            return true;
        }

        public void did_open (string uri, string lang_id, string text) {
            if (!is_running || !is_initialized) {
                return;
            }
            _doc_versions[uri] = 1;

            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("textDocument");
            b.begin_object ();
            b.set_member_name ("uri");
            b.add_string_value (uri);
            b.set_member_name ("languageId");
            b.add_string_value (normalize_language_id (lang_id));
            b.set_member_name ("version");
            b.add_int_value (1);
            b.set_member_name ("text");
            b.add_string_value (text);
            b.end_object ();
            b.end_object ();

            send_notification ("textDocument/didOpen", b.get_root ());
        }

        public void did_change (string uri, int version, string text) {
            if (!is_running || !is_initialized) {
                return;
            }
            _doc_versions[uri] = version;

            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("textDocument");
            b.begin_object ();
            b.set_member_name ("uri");
            b.add_string_value (uri);
            b.set_member_name ("version");
            b.add_int_value (version);
            b.end_object ();
            b.set_member_name ("contentChanges");
            b.begin_array ();
            b.begin_object ();
            b.set_member_name ("text");
            b.add_string_value (text);
            b.end_object ();
            b.end_array ();
            b.end_object ();

            send_notification ("textDocument/didChange", b.get_root ());
        }

        private Json.Node build_text_document_position_params (string uri, int line, int character) {
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("textDocument");
            b.begin_object ();
            b.set_member_name ("uri");
            b.add_string_value (uri);
            b.end_object ();
            b.set_member_name ("position");
            b.begin_object ();
            b.set_member_name ("line");
            b.add_int_value (line);
            b.set_member_name ("character");
            b.add_int_value (character);
            b.end_object ();
            b.end_object ();
            return b.get_root ();
        }

        private static LspLocation? parse_location_object (Json.Object loc_obj) {
            string target_uri = "";
            Json.Object? range_obj = null;

            if (loc_obj.has_member ("uri") && !loc_obj.get_null_member ("uri")) {
                target_uri = loc_obj.get_string_member ("uri");
                if (loc_obj.has_member ("range") && !loc_obj.get_null_member ("range")) {
                    range_obj = loc_obj.get_object_member ("range");
                }
            } else if (loc_obj.has_member ("targetUri") && !loc_obj.get_null_member ("targetUri")) {
                target_uri = loc_obj.get_string_member ("targetUri");
                if (loc_obj.has_member ("targetSelectionRange") && !loc_obj.get_null_member ("targetSelectionRange")) {
                    range_obj = loc_obj.get_object_member ("targetSelectionRange");
                } else if (loc_obj.has_member ("targetRange") && !loc_obj.get_null_member ("targetRange")) {
                    range_obj = loc_obj.get_object_member ("targetRange");
                }
            }

            if (target_uri == "") {
                return null;
            }

            int target_line = 0;
            int target_char = 0;
            if (range_obj != null && range_obj.has_member ("start") && !range_obj.get_null_member ("start")) {
                var st = range_obj.get_object_member ("start");
                if (st.has_member ("line") && !st.get_null_member ("line")) {
                    target_line = (int) st.get_int_member ("line");
                }
                if (st.has_member ("character") && !st.get_null_member ("character")) {
                    target_char = (int) st.get_int_member ("character");
                }
            }
            return new LspLocation (target_uri, target_line, target_char);
        }

        public async LspLocation? request_definition_async (
            string uri,
            int line,
            int character,
            GLib.Cancellable? cancellable = null
        ) {
            if (!is_running || !is_initialized) {
                return null;
            }

            var params_node = build_text_document_position_params (uri, line, character);
            var result = yield send_request_async ("textDocument/definition", params_node, cancellable);
            if (result == null || result.is_null ()) {
                return null;
            }

            if (result.get_node_type () == Json.NodeType.OBJECT) {
                return parse_location_object (result.get_object ());
            }

            if (result.get_node_type () == Json.NodeType.ARRAY) {
                var arr = result.get_array ();
                if (arr != null && arr.get_length () > 0) {
                    var first = arr.get_element (0);
                    if (first != null && first.get_node_type () == Json.NodeType.OBJECT) {
                        return parse_location_object (first.get_object ());
                    }
                }
            }

            return null;
        }

        private static string extract_hover_marked_string (Json.Node node) {
            if (node.get_node_type () == Json.NodeType.VALUE) {
                return node.get_string () ?? "";
            }
            if (node.get_node_type () == Json.NodeType.OBJECT) {
                var obj = node.get_object ();
                if (obj.has_member ("value") && !obj.get_null_member ("value")) {
                    return obj.get_string_member ("value");
                }
            }
            return "";
        }

        public async string? request_hover_async (
            string uri,
            int line,
            int character,
            GLib.Cancellable? cancellable = null
        ) {
            if (!is_running || !is_initialized) {
                return null;
            }

            var params_node = build_text_document_position_params (uri, line, character);
            var result = yield send_request_async ("textDocument/hover", params_node, cancellable);
            if (result == null || result.is_null () || result.get_node_type () != Json.NodeType.OBJECT) {
                return null;
            }

            var obj = result.get_object ();
            if (!obj.has_member ("contents") || obj.get_null_member ("contents")) {
                return null;
            }

            var contents = obj.get_member ("contents");
            if (contents.get_node_type () == Json.NodeType.ARRAY) {
                var arr = contents.get_array ();
                if (arr == null) {
                    return null;
                }
                var sb = new GLib.StringBuilder ();
                for (uint i = 0; i < arr.get_length (); i++) {
                    var elem = arr.get_element (i);
                    if (elem == null) continue;
                    string part = extract_hover_marked_string (elem);
                    if (part.strip () != "") {
                        if (sb.len > 0) sb.append ("\n");
                        sb.append (part);
                    }
                }
                return sb.len > 0 ? sb.str : null;
            }

            string text = extract_hover_marked_string (contents);
            return text.strip () != "" ? text : null;
        }

        public async Gee.ArrayList<LspCompletionItem> request_completion_async (
            string uri,
            int line,
            int character,
            GLib.Cancellable? cancellable = null
        ) {
            var items = new Gee.ArrayList<LspCompletionItem> ();
            if (!is_running || !is_initialized) {
                return items;
            }

            var params_node = build_text_document_position_params (uri, line, character);
            var result = yield send_request_async ("textDocument/completion", params_node, cancellable);
            if (result == null) {
                return items;
            }

            Json.Array? arr = null;
            if (result.get_node_type () == Json.NodeType.ARRAY) {
                arr = result.get_array ();
            } else if (result.get_node_type () == Json.NodeType.OBJECT) {
                var obj = result.get_object ();
                if (obj.has_member ("items") && !obj.get_null_member ("items")) {
                    arr = obj.get_array_member ("items");
                }
            }
            if (arr == null) {
                return items;
            }

            uint len = arr.get_length ();
            for (uint i = 0; i < len; i++) {
                var el = arr.get_element (i);
                if (el == null || el.get_node_type () != Json.NodeType.OBJECT) {
                    continue;
                }
                var item_obj = el.get_object ();
                string label = item_obj.has_member ("label") && !item_obj.get_null_member ("label")
                    ? item_obj.get_string_member ("label")
                    : "";
                if (label == "") {
                    continue;
                }
                string insert_text = item_obj.has_member ("insertText") && !item_obj.get_null_member ("insertText")
                    ? item_obj.get_string_member ("insertText")
                    : label;
                string detail = item_obj.has_member ("detail") && !item_obj.get_null_member ("detail")
                    ? item_obj.get_string_member ("detail")
                    : "";
                int kind = item_obj.has_member ("kind") && !item_obj.get_null_member ("kind")
                    ? (int) item_obj.get_int_member ("kind")
                    : 1;

                items.add (new LspCompletionItem (label, insert_text, detail, kind));
            }

            return items;
        }

        public void shutdown () {
            if (!is_running && _proc == null) {
                return;
            }

            is_running = false;
            is_initialized = false;

            if (_io_cancellable != null) {
                _io_cancellable.cancel ();
                _io_cancellable = null;
            }

            foreach (var entry in _pending_requests.entries) {
                var pending = entry.value;
                pending.completed = true;
                if (pending.timeout_id != 0) {
                    GLib.Source.remove (pending.timeout_id);
                    pending.timeout_id = 0;
                }
                if (pending.callback != null) {
                    SourceFunc cb = (owned) pending.callback;
                    pending.callback = null;
                    GLib.Idle.add ((owned) cb);
                }
            }
            _pending_requests.clear ();

            try {
                if (_stdin_stream != null) {
                    _stdin_stream.close (null);
                    _stdin_stream = null;
                }
                if (_stdout_stream != null) {
                    _stdout_stream.close (null);
                    _stdout_stream = null;
                }
            } catch (GLib.Error e) {
                // Ignore close errors on shutdown
            }

            if (_proc != null) {
                _proc.force_exit ();
                _proc = null;
            }
        }
    }
}
