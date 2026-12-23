// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Soup;
using Json;
using Gee;
using Imladris.Core;

namespace Imladris {

    public enum ProviderLocality {
        LOCAL_LOOPBACK,
        LAN_SELF_HOSTED,
        CLOUD_EXTERNAL
    }

    public class AiToolCall : GLib.Object {
        public string id { owned get; set; default = ""; }
        public string name { owned get; set; default = ""; }
        public string arguments_json { owned get; set; default = "{}"; }

        public AiToolCall (string id, string name, string arguments_json = "{}") {
            this.id = id;
            this.name = name;
            this.arguments_json = arguments_json;
        }
    }

    public class AiChatMessage : GLib.Object {
        public string role { owned get; set; default = "user"; }
        public string content { owned get; set; default = ""; }
        public string tool_call_id { owned get; set; default = ""; }
        public Gee.ArrayList<AiToolCall> tool_calls { get; private set; default = new Gee.ArrayList<AiToolCall> (); }

        public AiChatMessage (string role, string content = "", string tool_call_id = "") {
            this.role = role;
            this.content = content;
            this.tool_call_id = tool_call_id;
        }
    }

    public class AiTurnResult : GLib.Object {
        public string content { owned get; set; default = ""; }
        public string reasoning { owned get; set; default = ""; }
        public string finish_reason { owned get; set; default = ""; }
        public Gee.ArrayList<AiToolCall> tool_calls { get; private set; default = new Gee.ArrayList<AiToolCall> (); }

        public string format_display_text () {
            if (reasoning.strip ().length > 0) {
                return @"💭 *Reasoning Process:*\n$(reasoning.strip ())\n\n$(content)";
            }
            if (content.contains ("<think>") && content.contains ("</think>")) {
                int start_idx = content.index_of ("<think>");
                int end_idx = content.index_of ("</think>");
                if (start_idx >= 0 && end_idx >= start_idx + 7) {
                    string thought = content.substring (start_idx + 7, end_idx - (start_idx + 7)).strip ();
                    string ans = content.substring (end_idx + 8).strip ();
                    if (thought.length > 0) {
                        return @"💭 *Reasoning Process:*\n$thought\n\n$ans";
                    }
                }
            }
            return content;
        }
    }

    /**
     * Routes AI completion requests to local llama.cpp, Ollama, or opt-in cloud providers.
     */
    public class AiClient : GLib.Object {

        private Soup.Session session;
        private AiConfigManager config_mgr;
        private Gee.HashSet<Cancellable> active_cancellables = new Gee.HashSet<Cancellable> ();

        public signal void provider_failover_triggered (AiProvider from_provider, AiProvider to_provider);

        public static ProviderLocality get_provider_locality (AiProvider provider, string endpoint) {
            if (provider == AiProvider.GITHUB || provider.is_agent_harness ()) {
                return ProviderLocality.CLOUD_EXTERNAL;
            }
            if (provider == AiProvider.SULIMO || SettingsManager.is_local_url (endpoint)) {
                return ProviderLocality.LOCAL_LOOPBACK;
            }
            if (provider.is_local ()) {
                return ProviderLocality.LAN_SELF_HOSTED;
            }
            return ProviderLocality.CLOUD_EXTERNAL;
        }

        public bool is_online {
            get {
                return get_provider_locality (config_mgr.active_provider, endpoint_url) != ProviderLocality.LOCAL_LOOPBACK;
            }
            set {
                if (!value) {
                    config_mgr.active_provider = AiProvider.SULIMO;
                }
            }
        }

        public string endpoint_url {
            owned get { return config_mgr.get_endpoint_for (config_mgr.active_provider); }
            set {
                var s = config_mgr.get_settings_for (config_mgr.active_provider);
                s.endpoint = value;
                config_mgr.save ();
            }
        }

        public string api_key {
            owned get { return config_mgr.get_api_key_for (config_mgr.active_provider); }
            set {
                var s = config_mgr.get_settings_for (config_mgr.active_provider);
                s.api_key = value;
                config_mgr.save ();
            }
        }

        public string model_name {
            owned get { return config_mgr.get_model_for (config_mgr.active_provider); }
            set {
                var s = config_mgr.get_settings_for (config_mgr.active_provider);
                s.model = value;
                config_mgr.save ();
            }
        }

        public double temperature {
            get { return config_mgr.temperature; }
            set { config_mgr.temperature = value; }
        }

        public AiClient () {
            config_mgr = AiConfigManager.get_default ();
            session = new Soup.Session () {
                timeout = 180
            };
        }

        ~AiClient () {
            cancel_current_request ();
            if (session != null) {
                session.abort ();
            }
        }

        public static void validate_provider_egress (AiProvider provider, string endpoint) throws GLib.Error {
            var settings = SettingsManager.get_default ();
            if (settings.is_airgapped ()) {
                if (provider == AiProvider.GITHUB || provider.is_agent_harness ()) {
                    throw new GLib.IOError.PERMISSION_DENIED (
                        @"Air-Gapped Mode blocks $(provider.get_display_name ()). Only localhost AI servers are permitted."
                    );
                }
                if (provider != AiProvider.SULIMO && !SettingsManager.is_local_url (endpoint)) {
                    throw new GLib.IOError.PERMISSION_DENIED (
                        @"Air-Gapped Mode blocks outbound AI requests to '$endpoint'. Only localhost/127.0.0.1/::1 endpoints are permitted."
                    );
                }
            }
            if (settings.phi_data_lock) {
                if (provider == AiProvider.GITHUB || provider.is_agent_harness () ||
                    (provider != AiProvider.SULIMO && !SettingsManager.is_local_url (endpoint))) {
                    throw new GLib.IOError.PERMISSION_DENIED (
                        @"PHI Data Lock blocks sending clinical/patient data to non-local AI provider '$(provider.get_display_name ())'."
                    );
                }
            }
            if (provider != AiProvider.SULIMO && !SettingsManager.is_local_url (endpoint) && !endpoint.down ().has_prefix ("https://")) {
                throw new GLib.IOError.PERMISSION_DENIED (
                    @"Refusing to send API credentials over unencrypted HTTP to non-local endpoint '$endpoint'. Use https://."
                );
            }
        }

        private static GLib.Regex? cached_ssn_rx = null;
        private static GLib.Regex? cached_email_rx = null;
        private static GLib.Regex? cached_mrn_rx = null;
        private static GLib.Regex? cached_iban_rx = null;
        private static GLib.Regex? cached_eu_id_rx = null;
        private static GLib.Regex? cached_doi_rx = null;
        private static GLib.Regex? cached_phone_rx = null;
        private static GLib.Regex? cached_ipv4_rx = null;
        private static GLib.Regex? cached_date_rx = null;

        public static string redact_phi_pii (string text) {
            if (text.length == 0) return text;
            try {
                if (cached_ssn_rx == null) cached_ssn_rx = new GLib.Regex ("\\b\\d{3}-\\d{2}-\\d{4}\\b");
                if (cached_email_rx == null) cached_email_rx = new GLib.Regex ("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}");
                if (cached_mrn_rx == null) cached_mrn_rx = new GLib.Regex ("(?i)\\b(MRN|PATIENT[_ ]?ID|U?SUBJID|HH[_ ]?ID|PERS[_ ]?ID|ENT[_ ]?ID|VAT|TIN)\\s*[:=]\\s*[A-Za-z0-9_-]{3,}");
                if (cached_iban_rx == null) cached_iban_rx = new GLib.Regex ("\\b[A-Z]{2}\\d{2}[A-Z0-9]{11,30}\\b");
                if (cached_eu_id_rx == null) cached_eu_id_rx = new GLib.Regex ("(?i)\\b(NUTS|LAU)[ _:-]?[A-Z]{2}[A-Z0-9]{2,6}\\b");
                if (cached_doi_rx == null) cached_doi_rx = new GLib.Regex ("\\b10\\.\\d{4,9}/[-._;()/:A-Za-z0-9]+");
                if (cached_phone_rx == null) cached_phone_rx = new GLib.Regex ("(?:(?:\\+?1[-.\\s]?)?(?:\\(\\d{3}\\)[-.\\s]?|\\b\\d{3}[-.\\s])\\d{3}[-.\\s]\\d{4})\\b");
                if (cached_ipv4_rx == null) cached_ipv4_rx = new GLib.Regex ("\\b(?:(?:25[0-5]|2[0-4]\\d|1\\d\\d|[1-9]?\\d)\\.){3}(?:25[0-5]|2[0-4]\\d|1\\d\\d|[1-9]?\\d)\\b");
                if (cached_date_rx == null) cached_date_rx = new GLib.Regex ("(?i)\\b(DOB|(?:BIRTH|VISIT|ADMIT|DISCHARGE)(?:[_ ]?DATE)?)\\s*[:=]\\s*(?:\\d{4}[-/]\\d{1,2}[-/]\\d{1,2}|\\d{1,2}[-/]\\d{1,2}[-/]\\d{2,4})\\b");

                // Preserve DOIs before phone/IPv4 redaction
                var saved_dois = new Gee.ArrayList<string> ();
                string out_text = cached_doi_rx.replace_eval (text, -1, 0, 0, (mi, res) => {
                    int idx = saved_dois.size;
                    saved_dois.add (mi.fetch (0));
                    res.append (@"__IMLADRIS_DOI_$(idx)__");
                    return false;
                });

                out_text = cached_ssn_rx.replace (out_text, -1, 0, "[REDACTED-SSN]");
                out_text = cached_email_rx.replace (out_text, -1, 0, "[REDACTED-EMAIL]");
                out_text = cached_mrn_rx.replace (out_text, -1, 0, "\\1: [REDACTED-ID]");
                out_text = cached_iban_rx.replace (out_text, -1, 0, "[REDACTED-IBAN]");
                out_text = cached_eu_id_rx.replace (out_text, -1, 0, "[REDACTED-REGION]");
                out_text = cached_date_rx.replace (out_text, -1, 0, "\\1: [REDACTED-DATE]");
                out_text = cached_phone_rx.replace (out_text, -1, 0, "[REDACTED-PHONE]");
                out_text = cached_ipv4_rx.replace (out_text, -1, 0, "[REDACTED-IP]");

                for (int i = 0; i < saved_dois.size; i++) {
                    out_text = out_text.replace (@"__IMLADRIS_DOI_$(i)__", saved_dois[i]);
                }
                return out_text;
            } catch (GLib.RegexError e) {
                return "[PHI-REDACTION-ERROR: CONTENT WITHHELD]";
            }
        }

        public async string[] list_models_async (AiProvider provider, Cancellable? cancellable = null) throws GLib.Error {
            if (provider == AiProvider.SULIMO) {
                return provider.get_recommended_models ();
            }
            string endpoint = config_mgr.get_endpoint_for (provider);
            validate_provider_egress (provider, endpoint);
            string models_url = AiConfigManager.normalize_endpoint (endpoint, "/models");

            var msg = new Soup.Message ("GET", models_url);
            string key = config_mgr.get_api_key_for (provider);
            if (key.length > 0) {
                msg.request_headers.append ("Authorization", @"Bearer $key");
            }

            var bytes = yield session.send_and_read_async (msg, GLib.Priority.DEFAULT, cancellable);
            string response = AiConfigManager.bytes_to_string (bytes);
            if (msg.status_code < 200 || msg.status_code >= 300) {
                throw new GLib.IOError.FAILED (
                    "Could not retrieve models from %s (HTTP %u: %s). %s".printf (
                        provider.get_short_name (), msg.status_code, msg.reason_phrase,
                        parse_error_response (response, msg.status_code, msg.reason_phrase, provider)
                    )
                );
            }
            return parse_model_ids (response, provider);
        }

        public static string[] parse_model_ids (string response, AiProvider provider) throws GLib.Error {
            var parser = new Json.Parser ();
            parser.load_from_data (response, -1);
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                throw new GLib.IOError.INVALID_DATA ("Model list response is not a JSON object.");
            }

            var result = new Gee.ArrayList<string> ();
            var root_obj = root.get_object ();
            if (root_obj.has_member ("models") && !root_obj.has_member ("data")) {
                var models_node = root_obj.get_member ("models");
                if (models_node == null || models_node.is_null () || models_node.get_node_type () != Json.NodeType.ARRAY) {
                    throw new GLib.IOError.INVALID_DATA ("Gemini model list does not contain a models array.");
                }
                var models = models_node.get_array ();
                for (uint i = 0; i < models.get_length (); i++) {
                    var el = models.get_element (i);
                    if (el == null || el.is_null () || el.get_node_type () != Json.NodeType.OBJECT) {
                        continue;
                    }
                    var model = el.get_object ();
                    if (!model.has_member ("name") || model.get_member ("name").is_null () || model.get_member ("name").get_node_type () != Json.NodeType.VALUE) {
                        continue;
                    }
                    bool can_generate = true;
                    if (model.has_member ("supportedGenerationMethods") && !model.get_member ("supportedGenerationMethods").is_null () && model.get_member ("supportedGenerationMethods").get_node_type () == Json.NodeType.ARRAY) {
                        can_generate = false;
                        var methods = model.get_array_member ("supportedGenerationMethods");
                        for (uint j = 0; j < methods.get_length (); j++) {
                            var m_el = methods.get_element (j);
                            if (m_el != null && !m_el.is_null () && m_el.get_node_type () == Json.NodeType.VALUE && (m_el.get_string () ?? "") == "generateContent") {
                                can_generate = true;
                                break;
                            }
                        }
                    }
                    string id = model.get_string_member ("name") ?? "";
                    if (id.has_prefix ("models/")) {
                        id = id.substring ("models/".length);
                    }
                    if (can_generate && id.length > 0 && !result.contains (id)) {
                        result.add (id);
                    }
                }
            } else if (root_obj.has_member ("data")) {
                var data_node = root_obj.get_member ("data");
                if (data_node == null || data_node.is_null () || data_node.get_node_type () != Json.NodeType.ARRAY) {
                    throw new GLib.IOError.INVALID_DATA ("Model list response does not contain a data array.");
                }
                var models = data_node.get_array ();
                for (uint i = 0; i < models.get_length (); i++) {
                    var el = models.get_element (i);
                    if (el == null || el.is_null () || el.get_node_type () != Json.NodeType.OBJECT) {
                        continue;
                    }
                    var model = el.get_object ();
                    if (model.has_member ("id") && !model.get_member ("id").is_null () && model.get_member ("id").get_node_type () == Json.NodeType.VALUE) {
                        string id = (model.get_string_member ("id") ?? "").strip ();
                        if (id.length > 0 && !result.contains (id)) {
                            result.add (id);
                        }
                    }
                }
            } else {
                throw new GLib.IOError.INVALID_DATA ("Model list response does not contain a data array.");
            }
            string[] model_ids = new string[result.size];
            for (int i = 0; i < result.size; i++) {
                model_ids[i] = result[i];
            }
            return model_ids;
        }

        public void cancel_current_request () {
            var to_cancel = new Gee.ArrayList<Cancellable> ();
            foreach (var c in active_cancellables) {
                to_cancel.add (c);
            }
            active_cancellables.clear ();
            foreach (var c in to_cancel) {
                if (!c.is_cancelled ()) {
                    c.cancel ();
                }
            }
        }

        public async string send_chat_completion_async (string system_prompt, string user_prompt, Cancellable? cancellable = null) throws GLib.Error {
            return yield send_chat_stream_async (system_prompt, user_prompt, null, null, cancellable, 4096);
        }

        public async string send_chat_stream_async (
            string system_prompt,
            string user_prompt,
            Gee.ArrayList<Imladris.AI.ElrondChatTurn>? history = null,
            Imladris.AI.StreamTokenCallback? on_token = null,
            Cancellable? cancellable = null,
            int max_tokens = 4096
        ) throws GLib.Error {
            var msgs = new Gee.ArrayList<AiChatMessage> ();
            if (history != null) {
                foreach (var t in history) {
                    string r = (t.role == "assistant") ? "assistant" : "user";
                    msgs.add (new AiChatMessage (r, t.content));
                }
            }
            msgs.add (new AiChatMessage ("user", user_prompt));
            var res = yield send_agent_turn_async (system_prompt, msgs, null, on_token, cancellable, max_tokens);
            return res.format_display_text ();
        }

        public async AiTurnResult send_agent_turn_async (
            string system_prompt,
            Gee.ArrayList<AiChatMessage> messages,
            Json.Array? tools = null,
            Imladris.AI.StreamTokenCallback? on_token = null,
            Cancellable? cancellable = null,
            int max_tokens = 4096
        ) throws GLib.Error {
            var provider = config_mgr.active_provider;
            var req_cancellable = cancellable ?? new Cancellable ();
            var attempted = new Gee.HashSet<AiProvider> ();
            attempted.add (provider);

            string detail_prompt = system_prompt;
            if (detail_prompt.length > 0) {
                detail_prompt += "\n\n";
            }
            detail_prompt += config_mgr.response_detail.get_instruction ();

            try {
                return yield dispatch_agent_request_with_retry_async (
                    provider, detail_prompt, messages, tools, on_token, req_cancellable, max_tokens
                );
            } catch (GLib.Error primary_err) {
                var sec_settings = SettingsManager.get_default ();
                if (sec_settings.is_airgapped () || sec_settings.phi_data_lock ||
                    !config_mgr.auto_failover_enabled || req_cancellable.is_cancelled () || !is_failover_eligible_error (primary_err)) {
                    throw primary_err;
                }

                var candidates = config_mgr.get_free_fallback_candidates (provider);
                foreach (var fallback_prov in candidates) {
                    if (req_cancellable.is_cancelled ()) {
                        throw primary_err;
                    }
                    if (attempted.contains (fallback_prov)) {
                        continue;
                    }
                    if (fallback_prov.is_free_tier () && !config_mgr.free_api_consent_accepted) {
                        continue;
                    }
                    attempted.add (fallback_prov);
                    try {
                        provider_failover_triggered (provider, fallback_prov);
                        return yield dispatch_agent_request_with_retry_async (
                            fallback_prov, detail_prompt, messages, tools, on_token, req_cancellable, max_tokens
                        );
                    } catch (GLib.Error fb_err) {
                        GLib.debug ("Failover provider %s failed: %s", fallback_prov.to_string_id (), fb_err.message);
                    }
                }
                throw primary_err;
            }
        }

        public static bool is_failover_eligible_error (GLib.Error err) {
            string msg = err.message.down ();
            return msg.contains ("http 429") || msg.contains ("rate limit") || msg.contains ("quota") || msg.contains ("too many requests");
        }

        private static bool is_transient_retry_status (uint status_code) {
            return status_code == 429 || status_code == 503 || status_code == 529;
        }

        private async void sleep_cancellable_async (uint delay_ms, Cancellable? cancellable) throws GLib.Error {
            if (cancellable != null && cancellable.is_cancelled ()) {
                throw new GLib.IOError.CANCELLED ("Request cancelled.");
            }
            uint tid = 0;
            ulong cancel_hid = 0;
            bool resumed = false;
            SourceFunc cb = sleep_cancellable_async.callback;
            tid = GLib.Timeout.add (delay_ms, () => {
                tid = 0;
                if (!resumed) {
                    resumed = true;
                    cb ();
                }
                return GLib.Source.REMOVE;
            });
            if (cancellable != null) {
                cancel_hid = cancellable.cancelled.connect (() => {
                    if (tid != 0) {
                        GLib.Source.remove (tid);
                        tid = 0;
                    }
                    if (!resumed) {
                        resumed = true;
                        GLib.Idle.add (() => {
                            cb ();
                            return GLib.Source.REMOVE;
                        });
                    }
                });
            }
            yield;
            if (cancel_hid != 0 && cancellable != null) {
                cancellable.disconnect (cancel_hid);
            }
            if (cancellable != null && cancellable.is_cancelled ()) {
                throw new GLib.IOError.CANCELLED ("Request cancelled.");
            }
        }

        private async AiTurnResult dispatch_agent_request_with_retry_async (
            AiProvider provider,
            string system_prompt,
            Gee.ArrayList<AiChatMessage> messages,
            Json.Array? tools,
            Imladris.AI.StreamTokenCallback? on_token,
            Cancellable req_cancellable,
            int max_tokens,
            string[]? stop_sequences = null,
            double? override_temp = null
        ) throws GLib.Error {
            int max_retries = 2;
            uint delay_ms = 600;
            for (int attempt = 0; attempt <= max_retries; attempt++) {
                try {
                    return yield dispatch_provider_request_async (
                        provider, system_prompt, messages, tools, on_token, req_cancellable,
                        max_tokens, stop_sequences, override_temp, false
                    );
                } catch (GLib.Error e) {
                    if (req_cancellable.is_cancelled () || e is GLib.IOError.CANCELLED) {
                        throw e;
                    }
                    string m = e.message.down ();
                    bool transient = (m.contains ("http 429") || m.contains ("http 503") || m.contains ("http 529"));
                    if (!transient || attempt == max_retries) {
                        throw e;
                    }
                    yield sleep_cancellable_async (delay_ms, req_cancellable);
                    delay_ms *= 2;
                }
            }
            throw new GLib.IOError.FAILED ("Request failed after retries.");
        }

        private async AiTurnResult dispatch_provider_request_async (
            AiProvider provider,
            string system_prompt,
            Gee.ArrayList<AiChatMessage> messages,
            Json.Array? tools,
            Imladris.AI.StreamTokenCallback? on_token,
            Cancellable req_cancellable,
            int max_tokens,
            string[]? stop_sequences,
            double? override_temp,
            bool force_copilot_refresh
        ) throws GLib.Error {
            string key = config_mgr.get_api_key_for (provider);
            string model = config_mgr.get_model_for (provider);
            if (model.strip ().length == 0) {
                model = provider.get_default_model ();
            }
            string base_endpoint = config_mgr.get_endpoint_for (provider);
            validate_provider_egress (provider, base_endpoint);

            bool redact = SettingsManager.get_default ().phi_data_lock;
            string safe_system_prompt = redact ? redact_phi_pii (system_prompt) : system_prompt;
            var safe_messages = new Gee.ArrayList<AiChatMessage> ();
            foreach (var msg_item in messages) {
                var m_copy = new AiChatMessage (
                    msg_item.role,
                    redact ? redact_phi_pii (msg_item.content) : msg_item.content,
                    msg_item.tool_call_id
                );
                foreach (var tc in msg_item.tool_calls) {
                    m_copy.tool_calls.add (new AiToolCall (
                        tc.id,
                        tc.name,
                        redact ? redact_phi_pii (tc.arguments_json) : tc.arguments_json
                    ));
                }
                safe_messages.add (m_copy);
            }

            // 1. Validation & GitHub Copilot OAuth vs GitHub Models PAT
            var prov_settings = config_mgr.get_settings_for (provider);
            bool use_copilot_oauth = (provider == AiProvider.GITHUB &&
                (prov_settings.auth_type == "oauth_token" || base_endpoint.contains ("githubcopilot.com")));
            if (use_copilot_oauth) {
                key = yield Imladris.AI.CopilotAuthService.get_default ().get_copilot_session_token_async (
                    force_copilot_refresh, req_cancellable
                );
                base_endpoint = "https://api.githubcopilot.com";
            } else if (provider.requires_api_key () && key.length == 0) {
                string help_url = provider.get_api_key_help_url () ?? "";
                string url_hint = help_url.length > 0 ? @"\nGet your key at: $help_url" : "";
                throw new GLib.IOError.NOT_INITIALIZED (
                    @"No API key found for $(provider.get_display_name ()). Please configure your key in AI Settings or set the $(provider.get_env_var_name () ?? "appropriate") environment variable.$url_hint"
                );
            }

            string last_user = "";
            for (int i = safe_messages.size - 1; i >= 0; i--) {
                if (safe_messages[i].role == "user") {
                    last_user = safe_messages[i].content;
                    break;
                }
            }

            // Branded Sulimo In-Process Engine
            if (provider == AiProvider.SULIMO) {
                var history_turns = new Gee.ArrayList<Imladris.AI.ElrondChatTurn> ();
                for (int i = 0; i < safe_messages.size - 1; i++) {
                    history_turns.add (new Imladris.AI.ElrondChatTurn (safe_messages[i].role, safe_messages[i].content));
                }
                string out_txt = yield Imladris.AI.ElrondEngineController.get_default ().write_with_elrond_stream_async (
                    "text", "", "", last_user, history_turns, on_token, req_cancellable
                );
                var sul_res = new AiTurnResult ();
                sul_res.content = out_txt;
                return sul_res;
            }

            // Agent Harnesses (Antigravity agy, Hermes, Pi Agent)
            if (provider == AiProvider.ANTIGRAVITY || provider == AiProvider.HERMES || provider == AiProvider.PI_AGENT) {
                string full_p = safe_system_prompt.length > 0 ? (safe_system_prompt + "\n\n" + last_user) : last_user;
                string harness_out;
                if (provider == AiProvider.ANTIGRAVITY) {
                    harness_out = yield Imladris.AI.ElrondEngineController.run_agy_prompt_async (full_p, req_cancellable);
                } else if (provider == AiProvider.HERMES) {
                    harness_out = yield Imladris.AI.ElrondEngineController.run_cli_harness_prompt_async ("hermes", full_p, req_cancellable);
                } else {
                    harness_out = yield Imladris.AI.ElrondEngineController.run_cli_harness_prompt_async ("pi", full_p, req_cancellable);
                }
                if (on_token != null && harness_out.length > 0) {
                    on_token (harness_out);
                }
                var h_res = new AiTurnResult ();
                h_res.content = harness_out;
                return h_res;
            }

            // Claude / Anthropic uses /v1/messages API with custom headers and body format
            if (provider == AiProvider.CLAUDE) {
                return yield send_anthropic_message_async (
                    base_endpoint, key, model, safe_system_prompt, safe_messages,
                    tools, on_token, req_cancellable, max_tokens, override_temp
                );
            }

            // 2. Prepare OpenAI-Compatible JSON Payload
            bool use_stream = (on_token != null);
            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("model");
            builder.add_string_value (model);

            builder.set_member_name ("temperature");
            builder.add_double_value (override_temp ?? config_mgr.temperature);

            if (max_tokens > 0) {
                builder.set_member_name ("max_tokens");
                builder.add_int_value (max_tokens);
            }

            if (use_stream) {
                builder.set_member_name ("stream");
                builder.add_boolean_value (true);
            }

            if (stop_sequences != null && stop_sequences.length > 0) {
                builder.set_member_name ("stop");
                builder.begin_array ();
                foreach (string s in stop_sequences) {
                    builder.add_string_value (s);
                }
                builder.end_array ();
            }

            if (tools != null && tools.get_length () > 0) {
                builder.set_member_name ("tools");
                builder.begin_array ();
                for (uint i = 0; i < tools.get_length (); i++) {
                    var t_obj = tools.get_object_element (i);
                    builder.begin_object ();
                    builder.set_member_name ("type");
                    builder.add_string_value ("function");
                    builder.set_member_name ("function");
                    builder.begin_object ();
                    builder.set_member_name ("name");
                    builder.add_string_value (t_obj.get_string_member ("name"));
                    builder.set_member_name ("description");
                    builder.add_string_value (t_obj.get_string_member ("description"));
                    if (t_obj.has_member ("inputSchema")) {
                        builder.set_member_name ("parameters");
                        builder.add_value (t_obj.get_member ("inputSchema"));
                    }
                    builder.end_object ();
                    builder.end_object ();
                }
                builder.end_array ();
            }

            builder.set_member_name ("messages");
            builder.begin_array ();

            if (safe_system_prompt.length > 0) {
                builder.begin_object ();
                builder.set_member_name ("role");
                builder.add_string_value ("system");
                builder.set_member_name ("content");
                builder.add_string_value (safe_system_prompt);
                builder.end_object ();
            }

            foreach (var m_item in safe_messages) {
                builder.begin_object ();
                builder.set_member_name ("role");
                builder.add_string_value (m_item.role);
                if (m_item.role == "tool") {
                    builder.set_member_name ("tool_call_id");
                    builder.add_string_value (m_item.tool_call_id);
                    builder.set_member_name ("content");
                    builder.add_string_value (m_item.content);
                } else if (m_item.role == "assistant" && m_item.tool_calls.size > 0) {
                    if (m_item.content.length > 0) {
                        builder.set_member_name ("content");
                        builder.add_string_value (m_item.content);
                    } else {
                        builder.set_member_name ("content");
                        builder.add_null_value ();
                    }
                    builder.set_member_name ("tool_calls");
                    builder.begin_array ();
                    foreach (var tc in m_item.tool_calls) {
                        builder.begin_object ();
                        builder.set_member_name ("id");
                        builder.add_string_value (tc.id);
                        builder.set_member_name ("type");
                        builder.add_string_value ("function");
                        builder.set_member_name ("function");
                        builder.begin_object ();
                        builder.set_member_name ("name");
                        builder.add_string_value (tc.name);
                        builder.set_member_name ("arguments");
                        builder.add_string_value (tc.arguments_json);
                        builder.end_object ();
                        builder.end_object ();
                    }
                    builder.end_array ();
                } else {
                    builder.set_member_name ("content");
                    builder.add_string_value (m_item.content);
                }
                builder.end_object ();
            }

            builder.end_array ();
            builder.end_object ();

            var generator = new Json.Generator ();
            generator.set_root (builder.get_root ());
            string json_payload = generator.to_data (null);

            // 3. Build Target URL
            string target_url = AiConfigManager.normalize_endpoint (base_endpoint, "/chat/completions");

            var msg = new Soup.Message ("POST", target_url);
            msg.set_request_body_from_bytes ("application/json", new GLib.Bytes (json_payload.data));

            if (key.length > 0) {
                msg.request_headers.append ("Authorization", @"Bearer $key");
            }

            if (use_copilot_oauth) {
                msg.request_headers.append ("Editor-Version", Imladris.AI.CopilotAuthService.EDITOR_VERSION);
                msg.request_headers.append ("Editor-Plugin-Version", Imladris.AI.CopilotAuthService.EDITOR_PLUGIN_VERSION);
                msg.request_headers.append ("Openai-Organization", "github-copilot");
            } else {
                msg.request_headers.append ("User-Agent", "Imladris-IDE/1.0");
            }

            active_cancellables.add (req_cancellable);

            try {
                if (use_stream) {
                    InputStream stream = yield session.send_async (msg, GLib.Priority.DEFAULT, req_cancellable);
                    if (msg.status_code == 401 && use_copilot_oauth && !force_copilot_refresh) {
                        active_cancellables.remove (req_cancellable);
                        return yield dispatch_provider_request_async (
                            provider, system_prompt, messages, tools, on_token, req_cancellable,
                            max_tokens, stop_sequences, override_temp, true
                        );
                    }
                    if (msg.status_code < 200 || msg.status_code >= 300) {
                        string err_body = yield read_stream_text_async (stream, req_cancellable);
                        string friendly_err = parse_error_response (err_body, msg.status_code, msg.reason_phrase, provider);
                        throw new GLib.IOError.FAILED (friendly_err);
                    }
                    return yield read_openai_sse_stream_async (stream, on_token, req_cancellable, provider);
                }

                GLib.Bytes? bytes = yield session.send_and_read_async (msg, GLib.Priority.DEFAULT, req_cancellable);
                if (msg.status_code == 401 && use_copilot_oauth && !force_copilot_refresh) {
                    active_cancellables.remove (req_cancellable);
                    return yield dispatch_provider_request_async (
                        provider, system_prompt, messages, tools, on_token, req_cancellable,
                        max_tokens, stop_sequences, override_temp, true
                    );
                }
                if (bytes == null) {
                    throw new GLib.IOError.FAILED ("No response received from server.");
                }
                string response_str = AiConfigManager.bytes_to_string (bytes);
                if (msg.status_code < 200 || msg.status_code >= 300) {
                    string friendly_err = parse_error_response (response_str, msg.status_code, msg.reason_phrase, provider);
                    throw new GLib.IOError.FAILED (friendly_err);
                }
                return parse_openai_completion_response (response_str, provider);
            } finally {
                active_cancellables.remove (req_cancellable);
            }
        }

        private static async string read_stream_text_async (InputStream stream, Cancellable? cancellable) {
            var dis = new DataInputStream (stream);
            var sb = new StringBuilder ();
            try {
                string? line;
                while ((line = yield dis.read_line_async (GLib.Priority.DEFAULT, cancellable)) != null) {
                    sb.append (line).append_c ('\n');
                    if (sb.len > 4096) break;
                }
            } catch (GLib.Error e) {}
            return sb.str;
        }

        private async AiTurnResult read_openai_sse_stream_async (
            InputStream stream,
            Imladris.AI.StreamTokenCallback? on_token,
            Cancellable? cancellable,
            AiProvider provider
        ) throws GLib.Error {
            var dis = new DataInputStream (stream);
            var content_sb = new StringBuilder ();
            var reasoning_sb = new StringBuilder ();
            var tool_acc = new Gee.HashMap<int, AiToolCall> ();
            string finish_reason = "";
            string? stream_err = null;
            bool reasoning_header_emitted = false;
            bool answer_header_emitted = false;

            string? line;
            while ((line = yield dis.read_line_async (GLib.Priority.DEFAULT, cancellable)) != null) {
                bool is_done = false;
                string? err_out = null;
                parse_openai_sse_line (line, content_sb, reasoning_sb, tool_acc, ref finish_reason, out is_done, out err_out, (delta, is_reasoning) => {
                    if (on_token == null) return;
                    if (is_reasoning) {
                        if (!reasoning_header_emitted) {
                            reasoning_header_emitted = true;
                            on_token ("💭 *Reasoning Process:*\n");
                        }
                        on_token (delta);
                    } else {
                        if (reasoning_header_emitted && !answer_header_emitted) {
                            answer_header_emitted = true;
                            on_token ("\n\n");
                        }
                        on_token (delta);
                    }
                });
                if (err_out != null) {
                    stream_err = err_out;
                    break;
                }
                if (is_done) {
                    break;
                }
            }

            if (stream_err != null) {
                throw new GLib.IOError.FAILED (@"$(provider.get_short_name ()) stream error: $stream_err");
            }

            var res = new AiTurnResult ();
            res.content = content_sb.str;
            res.reasoning = reasoning_sb.str;
            res.finish_reason = finish_reason;
            var keys = new Gee.ArrayList<int> ();
            foreach (int k in tool_acc.keys) keys.add (k);
            keys.sort ((a, b) => a - b);
            foreach (int k in keys) {
                res.tool_calls.add (tool_acc.get (k));
            }
            return res;
        }

        public delegate void SseDeltaHandler (string delta, bool is_reasoning);

        public static void parse_openai_sse_line (
            string line,
            StringBuilder content_sb,
            StringBuilder reasoning_sb,
            Gee.HashMap<int, AiToolCall> tool_acc,
            ref string finish_reason,
            out bool is_done,
            out string? err_out,
            SseDeltaHandler? on_delta = null
        ) {
            is_done = false;
            err_out = null;
            string trimmed = line.strip ();
            if (trimmed.length == 0 || trimmed.has_prefix (":")) {
                return;
            }
            if (trimmed == "data: [DONE]" || trimmed == "data:[DONE]") {
                is_done = true;
                return;
            }
            string json_part = trimmed.has_prefix ("data:") ? trimmed.substring (5).strip () : trimmed;
            if (!json_part.has_prefix ("{")) {
                return;
            }

            try {
                var parser = new Json.Parser ();
                parser.load_from_data (json_part, -1);
                var root = parser.get_root ();
                if (root == null || root.get_node_type () != Json.NodeType.OBJECT) return;
                var obj = root.get_object ();

                if (obj.has_member ("error") && !obj.get_null_member ("error")) {
                    var en = obj.get_member ("error");
                    if (en.get_node_type () == Json.NodeType.OBJECT) {
                        var eo = en.get_object ();
                        err_out = eo.has_member ("message") ? (eo.get_string_member ("message") ?? "Stream error") : "Stream error";
                    } else if (en.get_node_type () == Json.NodeType.VALUE) {
                        err_out = en.get_string () ?? "Stream error";
                    }
                    return;
                }

                if (!obj.has_member ("choices") || obj.get_null_member ("choices")) return;
                var choices = obj.get_array_member ("choices");
                if (choices.get_length () == 0) return;
                var ch0 = choices.get_object_element (0);
                if (ch0.has_member ("finish_reason") && !ch0.get_null_member ("finish_reason")) {
                    string? fr = ch0.get_string_member ("finish_reason");
                    if (fr != null && fr.length > 0) finish_reason = fr;
                }

                if (ch0.has_member ("delta") && !ch0.get_null_member ("delta")) {
                    var delta = ch0.get_object_member ("delta");
                    if (delta.has_member ("reasoning_content") && !delta.get_null_member ("reasoning_content")) {
                        string? r_tok = delta.get_string_member ("reasoning_content");
                        if (r_tok != null && r_tok.length > 0) {
                            reasoning_sb.append (r_tok);
                            if (on_delta != null) on_delta (r_tok, true);
                        }
                    }
                    if (delta.has_member ("content") && !delta.get_null_member ("content")) {
                        string? tok = delta.get_string_member ("content");
                        if (tok != null && tok.length > 0) {
                            content_sb.append (tok);
                            if (on_delta != null) on_delta (tok, false);
                        }
                    }
                    if (delta.has_member ("tool_calls") && !delta.get_null_member ("tool_calls")) {
                        var tcs = delta.get_array_member ("tool_calls");
                        for (uint i = 0; i < tcs.get_length (); i++) {
                            var tc_obj = tcs.get_object_element (i);
                            int idx = tc_obj.has_member ("index") ? (int) tc_obj.get_int_member ("index") : (int) i;
                            AiToolCall acc = tool_acc.has_key (idx) ? tool_acc.get (idx) : new AiToolCall ("", "", "");
                            if (!tool_acc.has_key (idx)) {
                                tool_acc.set (idx, acc);
                            }
                            if (tc_obj.has_member ("id") && !tc_obj.get_null_member ("id")) {
                                string? id_str = tc_obj.get_string_member ("id");
                                if (id_str != null && id_str.length > 0) acc.id = id_str;
                            }
                            if (tc_obj.has_member ("function") && !tc_obj.get_null_member ("function")) {
                                var fn = tc_obj.get_object_member ("function");
                                if (fn.has_member ("name") && !fn.get_null_member ("name")) {
                                    string? fn_name = fn.get_string_member ("name");
                                    if (fn_name != null && fn_name.length > 0) acc.name += fn_name;
                                }
                                if (fn.has_member ("arguments") && !fn.get_null_member ("arguments")) {
                                    string? fn_args = fn.get_string_member ("arguments");
                                    if (fn_args != null && fn_args.length > 0) acc.arguments_json += fn_args;
                                }
                            }
                        }
                    }
                } else if (ch0.has_member ("message") && !ch0.get_null_member ("message")) {
                    var mobj = ch0.get_object_member ("message");
                    if (mobj.has_member ("content") && !mobj.get_null_member ("content")) {
                        string? whole = mobj.get_string_member ("content");
                        if (whole != null && whole.length > 0) {
                            content_sb.append (whole);
                            if (on_delta != null) on_delta (whole, false);
                        }
                    }
                }
            } catch (GLib.Error e) {
                // Ignore malformed SSE chunk
            }
        }

        public static AiTurnResult parse_openai_completion_response (string response_str, AiProvider provider) throws GLib.Error {
            var parser = new Json.Parser ();
            try {
                parser.load_from_data (response_str, -1);
            } catch (GLib.Error e) {
                throw new GLib.IOError.INVALID_DATA (@"Invalid JSON response from $(provider.get_short_name ()): $(e.message)");
            }

            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                throw new GLib.IOError.INVALID_DATA ("Root node in completion response is not a valid JSON object.");
            }

            var root_obj = root.get_object ();
            if (!root_obj.has_member ("choices")) {
                if (root_obj.has_member ("error")) {
                    string err_msg = extract_json_error_message_static (root_obj.get_object_member ("error"));
                    throw new GLib.IOError.FAILED (@"$(provider.get_short_name ()) Error: $err_msg");
                }
                throw new GLib.IOError.INVALID_DATA (@"No 'choices' returned in $(provider.get_short_name ()) response.");
            }

            var res = new AiTurnResult ();
            var choices = root_obj.get_array_member ("choices");
            if (choices.get_length () == 0) {
                return res;
            }

            var first_choice = choices.get_object_element (0);
            if (first_choice.has_member ("finish_reason") && !first_choice.get_null_member ("finish_reason")) {
                res.finish_reason = first_choice.get_string_member ("finish_reason") ?? "";
            }
            if (first_choice.has_member ("message") && !first_choice.get_member ("message").is_null () && first_choice.get_member ("message").get_node_type () == Json.NodeType.OBJECT) {
                var message_obj = first_choice.get_object_member ("message");

                if (message_obj.has_member ("reasoning_content") && !message_obj.get_member ("reasoning_content").is_null () && message_obj.get_member ("reasoning_content").get_node_type () == Json.NodeType.VALUE) {
                    res.reasoning = message_obj.get_string_member ("reasoning_content") ?? "";
                }

                if (message_obj.has_member ("content") && !message_obj.get_member ("content").is_null () && message_obj.get_member ("content").get_node_type () == Json.NodeType.VALUE) {
                    res.content = message_obj.get_string_member ("content") ?? "";
                }

                if (message_obj.has_member ("tool_calls") && !message_obj.get_member ("tool_calls").is_null () && message_obj.get_member ("tool_calls").get_node_type () == Json.NodeType.ARRAY) {
                    var tcs = message_obj.get_array_member ("tool_calls");
                    for (uint i = 0; i < tcs.get_length (); i++) {
                        var tc_obj = tcs.get_object_element (i);
                        string tc_id = tc_obj.has_member ("id") ? (tc_obj.get_string_member ("id") ?? @"call_$i") : @"call_$i";
                        if (tc_obj.has_member ("function") && !tc_obj.get_null_member ("function")) {
                            var fn = tc_obj.get_object_member ("function");
                            string fn_name = fn.has_member ("name") ? (fn.get_string_member ("name") ?? "") : "";
                            string fn_args = fn.has_member ("arguments") ? (fn.get_string_member ("arguments") ?? "{}") : "{}";
                            if (fn_name.length > 0) {
                                res.tool_calls.add (new AiToolCall (tc_id, fn_name, fn_args));
                            }
                        }
                    }
                }
            } else if (first_choice.has_member ("text") && !first_choice.get_member ("text").is_null () && first_choice.get_member ("text").get_node_type () == Json.NodeType.VALUE) {
                res.content = first_choice.get_string_member ("text") ?? "";
            }

            return res;
        }

        private async AiTurnResult send_anthropic_message_async (
            string base_endpoint,
            string key,
            string model,
            string system_prompt,
            Gee.ArrayList<AiChatMessage> messages,
            Json.Array? tools,
            Imladris.AI.StreamTokenCallback? on_token,
            Cancellable cancellable,
            int max_tokens,
            double? override_temp
        ) throws GLib.Error {
            bool use_stream = (on_token != null);
            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("model");
            builder.add_string_value (model);

            builder.set_member_name ("max_tokens");
            builder.add_int_value (max_tokens > 0 ? max_tokens : 8192);

            builder.set_member_name ("temperature");
            builder.add_double_value (override_temp ?? config_mgr.temperature);

            if (use_stream) {
                builder.set_member_name ("stream");
                builder.add_boolean_value (true);
            }

            if (system_prompt.length > 0) {
                builder.set_member_name ("system");
                builder.add_string_value (system_prompt);
            }

            if (tools != null && tools.get_length () > 0) {
                builder.set_member_name ("tools");
                builder.begin_array ();
                for (uint i = 0; i < tools.get_length (); i++) {
                    var t_obj = tools.get_object_element (i);
                    builder.begin_object ();
                    builder.set_member_name ("name");
                    builder.add_string_value (t_obj.get_string_member ("name"));
                    builder.set_member_name ("description");
                    builder.add_string_value (t_obj.get_string_member ("description"));
                    if (t_obj.has_member ("inputSchema")) {
                        builder.set_member_name ("input_schema");
                        builder.add_value (t_obj.get_member ("inputSchema"));
                    }
                    builder.end_object ();
                }
                builder.end_array ();
            }

            builder.set_member_name ("messages");
            builder.begin_array ();
            foreach (var m_item in messages) {
                if (m_item.role == "tool") {
                    builder.begin_object ();
                    builder.set_member_name ("role");
                    builder.add_string_value ("user");
                    builder.set_member_name ("content");
                    builder.begin_array ();
                    builder.begin_object ();
                    builder.set_member_name ("type");
                    builder.add_string_value ("tool_result");
                    builder.set_member_name ("tool_use_id");
                    builder.add_string_value (m_item.tool_call_id);
                    builder.set_member_name ("content");
                    builder.add_string_value (m_item.content);
                    builder.end_object ();
                    builder.end_array ();
                    builder.end_object ();
                } else if (m_item.role == "assistant" && m_item.tool_calls.size > 0) {
                    builder.begin_object ();
                    builder.set_member_name ("role");
                    builder.add_string_value ("assistant");
                    builder.set_member_name ("content");
                    builder.begin_array ();
                    if (m_item.content.length > 0) {
                        builder.begin_object ();
                        builder.set_member_name ("type");
                        builder.add_string_value ("text");
                        builder.set_member_name ("text");
                        builder.add_string_value (m_item.content);
                        builder.end_object ();
                    }
                    foreach (var tc in m_item.tool_calls) {
                        builder.begin_object ();
                        builder.set_member_name ("type");
                        builder.add_string_value ("tool_use");
                        builder.set_member_name ("id");
                        builder.add_string_value (tc.id);
                        builder.set_member_name ("name");
                        builder.add_string_value (tc.name);
                        builder.set_member_name ("input");
                        try {
                            var p = new Json.Parser ();
                            p.load_from_data (tc.arguments_json, -1);
                            if (p.get_root () != null && p.get_root ().get_node_type () == Json.NodeType.OBJECT) {
                                builder.add_value (p.get_root ());
                            } else {
                                builder.begin_object ();
                                builder.end_object ();
                            }
                        } catch (GLib.Error e) {
                            builder.begin_object ();
                            builder.end_object ();
                        }
                        builder.end_object ();
                    }
                    builder.end_array ();
                    builder.end_object ();
                } else {
                    builder.begin_object ();
                    builder.set_member_name ("role");
                    builder.add_string_value (m_item.role == "assistant" ? "assistant" : "user");
                    builder.set_member_name ("content");
                    builder.add_string_value (m_item.content);
                    builder.end_object ();
                }
            }
            builder.end_array ();

            builder.end_object ();

            var generator = new Json.Generator ();
            generator.set_root (builder.get_root ());
            string json_payload = generator.to_data (null);

            string target_url = AiConfigManager.normalize_endpoint (base_endpoint, "/messages");
            var msg = new Soup.Message ("POST", target_url);
            msg.set_request_body_from_bytes ("application/json", new GLib.Bytes (json_payload.data));
            msg.request_headers.append ("x-api-key", key);
            msg.request_headers.append ("anthropic-version", "2023-06-01");

            active_cancellables.add (cancellable);
            try {
                if (use_stream) {
                    InputStream stream = yield session.send_async (msg, GLib.Priority.DEFAULT, cancellable);
                    if (msg.status_code < 200 || msg.status_code >= 300) {
                        string err_body = yield read_stream_text_async (stream, cancellable);
                        string friendly_err = parse_error_response (err_body, msg.status_code, msg.reason_phrase, AiProvider.CLAUDE);
                        throw new GLib.IOError.FAILED (friendly_err);
                    }
                    return yield read_anthropic_sse_stream_async (stream, on_token, cancellable);
                }

                GLib.Bytes? bytes = yield session.send_and_read_async (msg, GLib.Priority.DEFAULT, cancellable);
                if (bytes == null) {
                    throw new GLib.IOError.FAILED ("No response received from Anthropic API.");
                }
                string response_str = AiConfigManager.bytes_to_string (bytes);
                if (msg.status_code < 200 || msg.status_code >= 300) {
                    string friendly_err = parse_error_response (response_str, msg.status_code, msg.reason_phrase, AiProvider.CLAUDE);
                    throw new GLib.IOError.FAILED (friendly_err);
                }
                return parse_anthropic_response (response_str);
            } finally {
                active_cancellables.remove (cancellable);
            }
        }

        private async AiTurnResult read_anthropic_sse_stream_async (
            InputStream stream,
            Imladris.AI.StreamTokenCallback? on_token,
            Cancellable? cancellable
        ) throws GLib.Error {
            var dis = new DataInputStream (stream);
            var content_sb = new StringBuilder ();
            var reasoning_sb = new StringBuilder ();
            var tool_acc = new Gee.HashMap<int, AiToolCall> ();
            string finish_reason = "";
            string? stream_err = null;
            bool reasoning_header_emitted = false;
            bool answer_header_emitted = false;

            string? line;
            while ((line = yield dis.read_line_async (GLib.Priority.DEFAULT, cancellable)) != null) {
                string trimmed = line.strip ();
                if (!trimmed.has_prefix ("data:")) continue;
                string json_part = trimmed.substring (5).strip ();
                if (!json_part.has_prefix ("{")) continue;
                try {
                    var parser = new Json.Parser ();
                    parser.load_from_data (json_part, -1);
                    var root = parser.get_root ();
                    if (root == null || root.get_node_type () != Json.NodeType.OBJECT) continue;
                    var obj = root.get_object ();
                    string ev_type = obj.has_member ("type") ? (obj.get_string_member ("type") ?? "") : "";
                    if (ev_type == "error" && obj.has_member ("error")) {
                        stream_err = extract_json_error_message (obj.get_object_member ("error"));
                        break;
                    } else if (ev_type == "content_block_start" && obj.has_member ("content_block")) {
                        int idx = obj.has_member ("index") ? (int) obj.get_int_member ("index") : 0;
                        var cb = obj.get_object_member ("content_block");
                        string cb_type = cb.has_member ("type") ? (cb.get_string_member ("type") ?? "") : "";
                        if (cb_type == "tool_use") {
                            string id_s = cb.has_member ("id") ? (cb.get_string_member ("id") ?? @"toolu_$idx") : @"toolu_$idx";
                            string name_s = cb.has_member ("name") ? (cb.get_string_member ("name") ?? "") : "";
                            tool_acc.set (idx, new AiToolCall (id_s, name_s, ""));
                        }
                    } else if (ev_type == "content_block_delta" && obj.has_member ("delta")) {
                        int idx = obj.has_member ("index") ? (int) obj.get_int_member ("index") : 0;
                        var delta = obj.get_object_member ("delta");
                        string d_type = delta.has_member ("type") ? (delta.get_string_member ("type") ?? "") : "";
                        if (d_type == "text_delta" && delta.has_member ("text")) {
                            string tok = delta.get_string_member ("text") ?? "";
                            if (tok.length > 0) {
                                content_sb.append (tok);
                                if (on_token != null) {
                                    if (reasoning_header_emitted && !answer_header_emitted) {
                                        answer_header_emitted = true;
                                        on_token ("\n\n");
                                    }
                                    on_token (tok);
                                }
                            }
                        } else if (d_type == "thinking_delta" && delta.has_member ("thinking")) {
                            string r_tok = delta.get_string_member ("thinking") ?? "";
                            if (r_tok.length > 0) {
                                reasoning_sb.append (r_tok);
                                if (on_token != null) {
                                    if (!reasoning_header_emitted) {
                                        reasoning_header_emitted = true;
                                        on_token ("💭 *Reasoning Process:*\n");
                                    }
                                    on_token (r_tok);
                                }
                            }
                        } else if (d_type == "input_json_delta" && delta.has_member ("partial_json")) {
                            string part = delta.get_string_member ("partial_json") ?? "";
                            if (tool_acc.has_key (idx)) {
                                tool_acc.get (idx).arguments_json += part;
                            }
                        }
                    } else if (ev_type == "message_delta" && obj.has_member ("delta")) {
                        var md = obj.get_object_member ("delta");
                        if (md.has_member ("stop_reason") && !md.get_null_member ("stop_reason")) {
                            finish_reason = md.get_string_member ("stop_reason") ?? "";
                        }
                    }
                } catch (GLib.Error e) {}
            }

            if (stream_err != null) {
                throw new GLib.IOError.FAILED (@"Claude stream error: $stream_err");
            }

            var res = new AiTurnResult ();
            res.content = content_sb.str;
            res.reasoning = reasoning_sb.str;
            res.finish_reason = finish_reason;
            var keys = new Gee.ArrayList<int> ();
            foreach (int k in tool_acc.keys) keys.add (k);
            keys.sort ((a, b) => a - b);
            foreach (int k in keys) {
                var tc = tool_acc.get (k);
                if (tc.arguments_json.strip ().length == 0) tc.arguments_json = "{}";
                res.tool_calls.add (tc);
            }
            return res;
        }

        private AiTurnResult parse_anthropic_response (string response_str) throws GLib.Error {
            var parser = new Json.Parser ();
            try {
                parser.load_from_data (response_str, -1);
            } catch (GLib.Error e) {
                throw new GLib.IOError.INVALID_DATA (@"Invalid JSON response from Claude: $(e.message)");
            }

            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                throw new GLib.IOError.INVALID_DATA ("Invalid response structure from Claude.");
            }

            var root_obj = root.get_object ();
            if (!root_obj.has_member ("content")) {
                if (root_obj.has_member ("error")) {
                    string err_msg = extract_json_error_message (root_obj.get_object_member ("error"));
                    throw new GLib.IOError.FAILED (@"Claude Error: $err_msg");
                }
                throw new GLib.IOError.INVALID_DATA ("No 'content' returned in Claude response.");
            }

            var res = new AiTurnResult ();
            if (root_obj.has_member ("stop_reason") && !root_obj.get_null_member ("stop_reason")) {
                res.finish_reason = root_obj.get_string_member ("stop_reason") ?? "";
            }
            var content_arr = root_obj.get_array_member ("content");
            var full_text_sb = new GLib.StringBuilder ();
            var full_thinking_sb = new GLib.StringBuilder ();

            for (uint i = 0; i < content_arr.get_length (); i++) {
                var block_node = content_arr.get_element (i);
                if (block_node == null || block_node.is_null () || block_node.get_node_type () != Json.NodeType.OBJECT) {
                    continue;
                }
                var block = block_node.get_object ();
                string type_str = (block.has_member ("type") && !block.get_member ("type").is_null () && block.get_member ("type").get_node_type () == Json.NodeType.VALUE)
                    ? (block.get_string_member ("type") ?? "") : "";
                if (type_str == "text" && block.has_member ("text") && !block.get_member ("text").is_null () && block.get_member ("text").get_node_type () == Json.NodeType.VALUE) {
                    full_text_sb.append (block.get_string_member ("text") ?? "");
                } else if (type_str == "thinking" && block.has_member ("thinking") && !block.get_member ("thinking").is_null () && block.get_member ("thinking").get_node_type () == Json.NodeType.VALUE) {
                    full_thinking_sb.append (block.get_string_member ("thinking") ?? "");
                } else if (type_str == "tool_use") {
                    string tc_id = block.has_member ("id") ? (block.get_string_member ("id") ?? @"toolu_$i") : @"toolu_$i";
                    string tc_name = block.has_member ("name") ? (block.get_string_member ("name") ?? "") : "";
                    string tc_args = "{}";
                    if (block.has_member ("input") && !block.get_null_member ("input")) {
                        var g = new Json.Generator ();
                        g.set_root (block.get_member ("input"));
                        tc_args = g.to_data (null);
                    }
                    if (tc_name.length > 0) {
                        res.tool_calls.add (new AiToolCall (tc_id, tc_name, tc_args));
                    }
                }
            }

            res.content = full_text_sb.str;
            res.reasoning = full_thinking_sb.str;
            return res;
        }

        private string parse_error_response (string body, uint status_code, string reason, AiProvider provider) {
            string detail = "";
            try {
                var parser = new Json.Parser ();
                parser.load_from_data (body, -1);
                var root = parser.get_root ();
                if (root != null && root.get_node_type () == Json.NodeType.OBJECT) {
                    var obj = root.get_object ();
                    if (obj.has_member ("error")) {
                        var err_node = obj.get_member ("error");
                        if (err_node.get_node_type () == Json.NodeType.OBJECT) {
                            detail = extract_json_error_message (err_node.get_object ());
                        } else if (err_node.get_node_type () == Json.NodeType.VALUE) {
                            detail = err_node.get_string ();
                        }
                    } else if (obj.has_member ("message") && !obj.get_member ("message").is_null () && obj.get_member ("message").get_node_type () == Json.NodeType.VALUE) {
                        detail = obj.get_string_member ("message") ?? "";
                    }
                }
            } catch (GLib.Error e) {
                // Could not parse as JSON; use raw body if brief
                if (body.strip ().length > 0 && body.length < 200) {
                    detail = body.strip ();
                }
            }

            string provider_name = provider.get_display_name ();
            string? help_url = provider.get_api_key_help_url ();
            string help_suffix = help_url != null ? @"\nVisit: $help_url" : "";

            if (detail.length > 0) {
                return @"$provider_name Error (HTTP $status_code): $detail$help_suffix";
            } else {
                return @"$provider_name Error (HTTP $status_code: $reason)$help_suffix";
            }
        }

        private static string extract_json_error_message_static (Json.Object err_obj) {
            if (err_obj.has_member ("message")) {
                var msg_node = err_obj.get_member ("message");
                if (msg_node != null && msg_node.get_node_type () == Json.NodeType.VALUE && msg_node.get_value_type () == typeof (string)) {
                    return msg_node.get_string () ?? "Unknown error";
                }
            }
            if (err_obj.has_member ("code")) {
                var code_node = err_obj.get_member ("code");
                if (code_node != null && code_node.get_node_type () == Json.NodeType.VALUE) {
                    if (code_node.get_value_type () == typeof (string)) {
                        return @"Code: $(code_node.get_string () ?? "")";
                    } else if (code_node.get_value_type () == typeof (int64)) {
                        return @"Code: $(code_node.get_int ())";
                    }
                }
            }
            return "Unknown error";
        }

        private string extract_json_error_message (Json.Object err_obj) {
            return extract_json_error_message_static (err_obj);
        }

        public async string complete_code_async (string prefix, string suffix, Cancellable? cancellable = null, string language = "") throws GLib.Error {
            string lang_hint = language.strip ().length > 0 ? @"$language " : "";
            string system_prompt = @"You are a specialized $(lang_hint)code completion engine for scientific and technical documents (Quarto, R Markdown, Python, R, Julia). Return ONLY the code completion to fill in between the prefix and suffix. Do not wrap in markdown quotes, backticks, or conversational explanations.";
            string prompt = @"[PREFIX]\n$prefix\n[SUFFIX]\n$suffix\n[COMPLETION]";
            var msgs = new Gee.ArrayList<AiChatMessage> ();
            msgs.add (new AiChatMessage ("user", prompt));
            var req_cancellable = cancellable ?? new Cancellable ();
            var res = yield dispatch_agent_request_with_retry_async (
                config_mgr.active_provider,
                system_prompt,
                msgs,
                null,
                null,
                req_cancellable,
                128,
                { "\n\n", "```" },
                0.1
            );
            string text = res.content.strip ();
            if (text.has_prefix ("```")) {
                int nl = text.index_of ("\n");
                if (nl != -1) text = text.substring (nl + 1);
                if (text.has_suffix ("```")) text = text.substring (0, text.length - 3);
            }
            return text.strip ();
        }
    }
}
