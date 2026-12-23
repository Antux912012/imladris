// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Json;
using Gee;

namespace Imladris.AI {

    public delegate void AgentStatusCallback (string status);

    public interface ElrondAgentBackend : GLib.Object {
        public abstract async Imladris.AiTurnResult send_turn_async (
            string system_prompt,
            Gee.ArrayList<Imladris.AiChatMessage> messages,
            Json.Array tools,
            StreamTokenCallback? on_token,
            Cancellable? cancellable
        ) throws GLib.Error;

        public abstract async string execute_tool_async (string tool_name, string args_json) throws GLib.Error;

        public abstract async bool request_permission_async (string tool_name, string args_json);
    }

    /**
     * ElrondAgentLoop
     *
     * Multi-step agentic tool-use loop modeled after OpenCode:
     * - Dispatches native tool-calling turns (OpenAI/Anthropic schemas)
     * - Enforces read-only vs mutating permission gates before edits or execution
     * - Detects repeated identical tool-call doom loops
     * - Truncates oversized tool outputs to protect model context budgets
     * - Caps maximum autonomous iterations via MAX_AGENT_STEPS
     */
    public class ElrondAgentLoop : GLib.Object {
        public const int MAX_AGENT_STEPS = 8;
        public const int MAX_TOOL_OUTPUT_CHARS = 8000;
        public const int DOOM_LOOP_THRESHOLD = 3;

        public static bool is_mutating_tool (string tool_name) {
            switch (tool_name) {
                case "insert_text":
                case "insert_code_chunk":
                case "apply_chunk_edit":
                case "execute_code":
                case "render_document":
                case "compile_latex":
                    return true;
                default:
                    return false;
            }
        }

        public static string truncate_tool_output (string output, int max_chars = MAX_TOOL_OUTPUT_CHARS) {
            if (output.length <= max_chars) {
                return output;
            }
            int cut = max_chars;
            while (cut > 0 && (output[cut] & 0xC0) == 0x80) {
                cut--;
            }
            int omitted = output.length - cut;
            return output.substring (0, cut) + @"\n\n... [truncated $omitted bytes of tool output]";
        }

        public static Json.Array build_default_tool_schemas () {
            var arr = new Json.Array ();
            add_schema (arr, "get_active_document",
                "Read the active document text, language, and line count.");
            add_schema (arr, "get_open_tabs",
                "List currently open editor tabs and their file paths.");
            add_schema (arr, "get_environment_summary",
                "List active R/Python environment variables and dataframe schemas.");
            add_schema (arr, "read_workspace_file",
                "Read a file inside the active project workspace.",
                "file_path", "Relative or workspace-scoped path to read");
            add_schema (arr, "insert_code_chunk",
                "Insert a fenced code chunk at the cursor in the active document (requires user approval).",
                "engine", "Chunk engine: r, python, or bash",
                "code", "Code body to place inside the chunk");
            add_schema (arr, "execute_code",
                "Execute a short Rscript or python3 verification command in the workspace (requires user approval).",
                "command", "Command to run, e.g. 'Rscript -e ...' or 'python3 -c ...'");
            return arr;
        }

        private static void add_schema (
            Json.Array arr,
            string name,
            string description,
            string? p1 = null,
            string? d1 = null,
            string? p2 = null,
            string? d2 = null
        ) {
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("name");
            b.add_string_value (name);
            b.set_member_name ("description");
            b.add_string_value (description);
            b.set_member_name ("inputSchema");
            b.begin_object ();
            b.set_member_name ("type");
            b.add_string_value ("object");
            b.set_member_name ("properties");
            b.begin_object ();
            if (p1 != null) {
                b.set_member_name (p1);
                b.begin_object ();
                b.set_member_name ("type");
                b.add_string_value ("string");
                if (d1 != null) {
                    b.set_member_name ("description");
                    b.add_string_value (d1);
                }
                b.end_object ();
            }
            if (p2 != null) {
                b.set_member_name (p2);
                b.begin_object ();
                b.set_member_name ("type");
                b.add_string_value ("string");
                if (d2 != null) {
                    b.set_member_name ("description");
                    b.add_string_value (d2);
                }
                b.end_object ();
            }
            b.end_object ();
            b.end_object ();
            b.end_object ();
            arr.add_element (b.get_root ());
        }

        public static string get_json_string_arg (string args_json, string key, string fallback = "") {
            try {
                var parser = new Json.Parser ();
                parser.load_from_data (args_json, -1);
                var root = parser.get_root ();
                if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
                    var obj = root.get_object ();
                    if (obj.has_member (key) && !obj.get_null_member (key)) {
                        var node = obj.get_member (key);
                        if (node.get_node_type () == Json.NodeType.VALUE) {
                            return node.get_string () ?? fallback;
                        }
                    }
                }
            } catch (GLib.Error e) {}
            return fallback;
        }

        public static async string run_async (
            string system_prompt,
            string user_prompt,
            Gee.ArrayList<ElrondChatTurn>? history,
            ElrondAgentBackend backend,
            AgentStatusCallback? status_cb = null,
            StreamTokenCallback? on_token = null,
            Cancellable? cancellable = null,
            int max_steps = MAX_AGENT_STEPS
        ) throws GLib.Error {
            var msgs = new Gee.ArrayList<Imladris.AiChatMessage> ();
            if (history != null) {
                foreach (var t in history) {
                    msgs.add (new Imladris.AiChatMessage (t.role == "assistant" ? "assistant" : "user", t.content));
                }
            }
            msgs.add (new Imladris.AiChatMessage ("user", user_prompt));

            var tools = build_default_tool_schemas ();
            var trace_sb = new StringBuilder ();
            string last_sig = "";
            int repeat_count = 0;

            for (int step = 0; step < max_steps; step++) {
                if (cancellable != null && cancellable.is_cancelled ()) {
                    throw new GLib.IOError.CANCELLED ("Agent execution cancelled.");
                }

                if (status_cb != null) {
                    status_cb (step == 0 ? "Planning…" : @"Step $(step + 1)…");
                }

                var turn = yield backend.send_turn_async (system_prompt, msgs, tools, on_token, cancellable);
                if (turn.tool_calls.size == 0) {
                    string final_txt = turn.format_display_text ();
                    if (trace_sb.len > 0 && final_txt.length > 0) {
                        return trace_sb.str + "\n" + final_txt;
                    }
                    return final_txt.length > 0 ? final_txt : trace_sb.str;
                }

                var assistant_msg = new Imladris.AiChatMessage ("assistant", turn.content);
                foreach (var tc in turn.tool_calls) {
                    assistant_msg.tool_calls.add (tc);
                }
                msgs.add (assistant_msg);

                foreach (var tc in turn.tool_calls) {
                    if (cancellable != null && cancellable.is_cancelled ()) {
                        throw new GLib.IOError.CANCELLED ("Agent execution cancelled.");
                    }

                    string sig = @"$(tc.name)|$(tc.arguments_json.strip ())";
                    if (sig == last_sig) {
                        repeat_count++;
                    } else {
                        last_sig = sig;
                        repeat_count = 1;
                    }

                    if (repeat_count >= DOOM_LOOP_THRESHOLD) {
                        string doom_msg = @"Tool loop detected: '$(tc.name)' was called $(repeat_count) times with identical arguments. Stop repeating this call and summarize findings or ask the user.";
                        msgs.add (new Imladris.AiChatMessage ("tool", doom_msg, tc.id));
                        trace_sb.append_printf ("> **Agent stopped repeated tool call:** `%s`\n", tc.name);
                        continue;
                    }

                    if (status_cb != null) {
                        status_cb (@"Running tool: $(tc.name)…");
                    }

                    bool allowed = true;
                    if (is_mutating_tool (tc.name)) {
                        allowed = yield backend.request_permission_async (tc.name, tc.arguments_json);
                    }

                    string tool_out;
                    if (!allowed) {
                        tool_out = @"Permission denied by user for mutating tool '$(tc.name)'. Do not retry without changing approach.";
                        trace_sb.append_printf ("> **Denied:** `%s`\n", tc.name);
                    } else {
                        try {
                            tool_out = yield backend.execute_tool_async (tc.name, tc.arguments_json);
                            tool_out = truncate_tool_output (tool_out);
                            trace_sb.append_printf ("> **Tool:** `%s`\n", tc.name);
                        } catch (GLib.Error e) {
                            tool_out = @"Error executing '$(tc.name)': $(e.message)";
                            trace_sb.append_printf ("> **Tool error (`%s`):** %s\n", tc.name, e.message);
                        }
                    }

                    msgs.add (new Imladris.AiChatMessage ("tool", tool_out, tc.id));
                }
            }

            return trace_sb.str + "\n⚠️ *Agent reached maximum step limit (" + max_steps.to_string () + ").*";
        }
    }
}
