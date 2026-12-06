// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Soup;
using Json;
using Imladris.Core;

namespace Imladris {

    public enum ProviderLocality {
        LOCAL_LOOPBACK,
        LAN_SELF_HOSTED,
        CLOUD_EXTERNAL
    }

    /**
     * Routes AI completion requests to local llama.cpp, Ollama, or opt-in cloud providers.
     */
    public class AiClient : GLib.Object {

        private Soup.Session session;
        private AiConfigManager config_mgr;
        private Cancellable? active_cancellable = null;

        public signal void provider_failover_triggered (AiProvider from_provider, AiProvider to_provider);

        public static ProviderLocality get_provider_locality (AiProvider provider, string endpoint) {
            if (provider == AiProvider.GITHUB_COPILOT || provider == AiProvider.ANTIGRAVITY) {
                return ProviderLocality.CLOUD_EXTERNAL;
            }
            if (SettingsManager.is_local_url (endpoint)) {
                return ProviderLocality.LOCAL_LOOPBACK;
            }
            if (provider == AiProvider.OLLAMA || provider == AiProvider.LM_STUDIO ||
                provider == AiProvider.CHERRY_STUDIO || provider == AiProvider.FREELMAPI_LOCAL) {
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
                    config_mgr.active_provider = AiProvider.LM_STUDIO;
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
                if (provider == AiProvider.GITHUB_COPILOT || provider == AiProvider.ANTIGRAVITY) {
                    throw new GLib.IOError.PERMISSION_DENIED (
                        @"Air-Gapped Mode blocks $(provider.get_display_name ()). Only localhost AI servers are permitted."
                    );
                }
                if (!SettingsManager.is_local_url (endpoint)) {
                    throw new GLib.IOError.PERMISSION_DENIED (
                        @"Air-Gapped Mode blocks outbound AI requests to '$endpoint'. Only localhost/127.0.0.1/::1 endpoints are permitted."
                    );
                }
            }
            if (settings.phi_data_lock) {
                if (provider == AiProvider.GITHUB_COPILOT || provider == AiProvider.ANTIGRAVITY ||
                    !SettingsManager.is_local_url (endpoint)) {
                    throw new GLib.IOError.PERMISSION_DENIED (
                        @"PHI Data Lock blocks sending clinical/patient data to non-local AI provider '$(provider.get_display_name ())'."
                    );
                }
            }
            if (!SettingsManager.is_local_url (endpoint) && !endpoint.down ().has_prefix ("https://")) {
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

        public static string redact_phi_pii (string text) {
            if (text.length == 0) return text;
            try {
                if (cached_ssn_rx == null) cached_ssn_rx = new GLib.Regex ("\\b\\d{3}-\\d{2}-\\d{4}\\b");
                if (cached_email_rx == null) cached_email_rx = new GLib.Regex ("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}");
                if (cached_mrn_rx == null) cached_mrn_rx = new GLib.Regex ("(?i)\\b(MRN|PATIENT[_ ]?ID|SUBJID|HH[_ ]?ID|PERS[_ ]?ID|ENT[_ ]?ID|VAT|TIN)\\s*[:=]\\s*[A-Za-z0-9_-]{3,}");
                if (cached_iban_rx == null) cached_iban_rx = new GLib.Regex ("\\b[A-Z]{2}\\d{2}[A-Z0-9]{11,30}\\b");
                if (cached_eu_id_rx == null) cached_eu_id_rx = new GLib.Regex ("(?i)\\b(NUTS|LAU)[ _:-]?[A-Z]{2}[A-Z0-9]{2,6}\\b");
                string out_text = text;
                out_text = cached_ssn_rx.replace (out_text, -1, 0, "[REDACTED-SSN]");
                out_text = cached_email_rx.replace (out_text, -1, 0, "[REDACTED-EMAIL]");
                out_text = cached_mrn_rx.replace (out_text, -1, 0, "\\1: [REDACTED-ID]");
                out_text = cached_iban_rx.replace (out_text, -1, 0, "[REDACTED-IBAN]");
                out_text = cached_eu_id_rx.replace (out_text, -1, 0, "[REDACTED-REGION]");
                return out_text;
            } catch (GLib.RegexError e) {
                return text;
            }
        }

        public async string[] list_models_async (AiProvider provider, Cancellable? cancellable = null) throws GLib.Error {
            string endpoint = config_mgr.get_endpoint_for (provider);
            validate_provider_egress (provider, endpoint);
            string models_url;
            if (provider == AiProvider.GEMINI) {
                while (endpoint.has_suffix ("/")) {
                    endpoint = endpoint.substring (0, endpoint.length - 1);
                }
                if (endpoint.has_suffix ("/openai")) {
                    endpoint = endpoint.substring (0, endpoint.length - "/openai".length);
                }
                models_url = AiConfigManager.normalize_endpoint (endpoint, "/models");
            } else {
                models_url = AiConfigManager.normalize_endpoint (endpoint, "/models");
            }

            var msg = new Soup.Message ("GET", models_url);
            string key = config_mgr.get_api_key_for (provider);
            if (provider == AiProvider.GEMINI) {
                if (key.length > 0) {
                    msg.request_headers.append ("x-goog-api-key", key);
                }
            } else if (key.length > 0) {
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
            if (provider == AiProvider.GEMINI) {
                if (!root_obj.has_member ("models")) {
                    throw new GLib.IOError.INVALID_DATA ("Gemini model list does not contain a models array.");
                }
                var models = root_obj.get_array_member ("models");
                for (uint i = 0; i < models.get_length (); i++) {
                    var model = models.get_object_element (i);
                    if (!model.has_member ("name")) {
                        continue;
                    }
                    bool can_generate = true;
                    if (model.has_member ("supportedGenerationMethods")) {
                        can_generate = false;
                        var methods = model.get_array_member ("supportedGenerationMethods");
                        for (uint j = 0; j < methods.get_length (); j++) {
                            if (methods.get_string_element (j) == "generateContent") {
                                can_generate = true;
                                break;
                            }
                        }
                    }
                    string id = model.get_string_member ("name");
                    if (id.has_prefix ("models/")) {
                        id = id.substring ("models/".length);
                    }
                    if (can_generate && id.length > 0 && !result.contains (id)) {
                        result.add (id);
                    }
                }
            } else if (root_obj.has_member ("data")) {
                var models = root_obj.get_array_member ("data");
                for (uint i = 0; i < models.get_length (); i++) {
                    var model = models.get_object_element (i);
                    if (model.has_member ("id")) {
                        string id = model.get_string_member ("id").strip ();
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
            if (active_cancellable != null && !active_cancellable.is_cancelled ()) {
                active_cancellable.cancel ();
                active_cancellable = null;
            }
        }

        public async string send_chat_completion_async (string system_prompt, string user_prompt, Cancellable? cancellable = null) throws GLib.Error {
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
                return yield dispatch_provider_request_async (provider, detail_prompt, user_prompt, req_cancellable);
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
                    if (fallback_prov.is_free_tier () && fallback_prov != AiProvider.FREELMAPI_LOCAL && !config_mgr.free_api_consent_accepted) {
                        continue;
                    }
                    attempted.add (fallback_prov);
                    try {
                        provider_failover_triggered (provider, fallback_prov);
                        return yield dispatch_provider_request_async (fallback_prov, detail_prompt, user_prompt, req_cancellable);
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

        private async string dispatch_provider_request_async (AiProvider provider, string system_prompt, string user_prompt, Cancellable req_cancellable) throws GLib.Error {
            string key = config_mgr.get_api_key_for (provider);
            string model = config_mgr.get_model_for (provider);
            if (model.strip ().length == 0) {
                model = provider.get_default_model ();
            }
            string base_endpoint = config_mgr.get_endpoint_for (provider);
            validate_provider_egress (provider, base_endpoint);

            string safe_user_prompt = SettingsManager.get_default ().phi_data_lock
                ? redact_phi_pii (user_prompt) : user_prompt;
            string safe_system_prompt = SettingsManager.get_default ().phi_data_lock
                ? redact_phi_pii (system_prompt) : system_prompt;

            // 1. Validation
            if (provider == AiProvider.GITHUB_COPILOT) {
                key = yield Imladris.AI.CopilotAuthService.get_default ().get_copilot_session_token_async (false, req_cancellable);
            } else if (provider.requires_api_key () && key.length == 0) {
                string help_url = provider.get_api_key_help_url () ?? "";
                string url_hint = help_url.length > 0 ? @"\nGet your key at: $help_url" : "";
                throw new GLib.IOError.NOT_INITIALIZED (
                    @"No API key found for $(provider.get_display_name ()). Please configure your key in AI Settings or set the $(provider.get_env_var_name () ?? "appropriate") environment variable.$url_hint"
                );
            }

            // Antigravity (agy Agent Harness)
            if (provider == AiProvider.ANTIGRAVITY) {
                string full_p = safe_system_prompt.length > 0 ? (safe_system_prompt + "\n\n" + safe_user_prompt) : safe_user_prompt;
                return yield Imladris.AI.ElrondEngineController.run_agy_prompt_async (full_p, req_cancellable);
            }

            // Claude / Anthropic uses /v1/messages API with custom headers and body format
            if (provider == AiProvider.CLAUDE) {
                return yield send_anthropic_message_async (base_endpoint, key, model, safe_system_prompt, safe_user_prompt, req_cancellable);
            }

            // 2. Prepare JSON Payload
            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("model");
            builder.add_string_value (model);

            builder.set_member_name ("temperature");
            builder.add_double_value (config_mgr.temperature);

            builder.set_member_name ("messages");
            builder.begin_array ();

            // System Message
            if (safe_system_prompt.length > 0) {
                builder.begin_object ();
                builder.set_member_name ("role");
                builder.add_string_value ("system");
                builder.set_member_name ("content");
                builder.add_string_value (safe_system_prompt);
                builder.end_object ();
            }

            // User Message
            builder.begin_object ();
            builder.set_member_name ("role");
            builder.add_string_value ("user");
            builder.set_member_name ("content");
            builder.add_string_value (safe_user_prompt);
            builder.end_object ();

            builder.end_array ();
            builder.end_object ();

            var generator = new Json.Generator ();
            generator.set_root (builder.get_root ());
            string json_payload = generator.to_data (null);

            // 3. Build Target URL
            string target_url = AiConfigManager.normalize_endpoint (base_endpoint, "/chat/completions");

            var msg = new Soup.Message ("POST", target_url);
            msg.set_request_body_from_bytes ("application/json", new GLib.Bytes (json_payload.data));

            // Set Authorization Header
            if (key.length > 0) {
                msg.request_headers.append ("Authorization", @"Bearer $key");
            }

            // Specific header adjustments for providers
            if (provider == AiProvider.GEMINI) {
                // Google AI Studio OpenAI endpoint accepts standard Bearer token
                msg.request_headers.append ("User-Agent", "Imladris-IDE/1.0");
            } else if (provider == AiProvider.QWEN) {
                msg.request_headers.append ("X-DashScope-Client", "Imladris-IDE");
            } else if (provider == AiProvider.GITHUB_COPILOT) {
                msg.request_headers.append ("Editor-Version", Imladris.AI.CopilotAuthService.EDITOR_VERSION);
                msg.request_headers.append ("Editor-Plugin-Version", Imladris.AI.CopilotAuthService.EDITOR_PLUGIN_VERSION);
                msg.request_headers.append ("Openai-Organization", "github-copilot");
            }

            // Manage Cancellable
            active_cancellable = req_cancellable;

            GLib.Bytes? bytes = null;
            try {
                bytes = yield session.send_and_read_async (msg, GLib.Priority.DEFAULT, req_cancellable);
            } finally {
                if (active_cancellable == req_cancellable) {
                    active_cancellable = null;
                }
            }

            if (bytes == null) {
                throw new GLib.IOError.FAILED ("No response received from server.");
            }

            string response_str = AiConfigManager.bytes_to_string (bytes);

            // 4. Handle HTTP Errors
            if (msg.status_code < 200 || msg.status_code >= 300) {
                string friendly_err = parse_error_response (response_str, msg.status_code, msg.reason_phrase, provider);
                throw new GLib.IOError.FAILED (friendly_err);
            }

            // 5. Parse Successful JSON Response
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
                    string err_msg = extract_json_error_message (root_obj.get_object_member ("error"));
                    throw new GLib.IOError.FAILED (@"$(provider.get_short_name ()) Error: $err_msg");
                }
                throw new GLib.IOError.INVALID_DATA (@"No 'choices' returned in $(provider.get_short_name ()) response.");
            }

            var choices = root_obj.get_array_member ("choices");
            if (choices.get_length () == 0) {
                return "";
            }

            var first_choice = choices.get_object_element (0);
            if (first_choice.has_member ("message")) {
                var message_obj = first_choice.get_object_member ("message");

                string reasoning = "";
                if (message_obj.has_member ("reasoning_content") && !message_obj.get_null_member ("reasoning_content")) {
                    reasoning = message_obj.get_string_member ("reasoning_content");
                }

                string content = "";
                if (message_obj.has_member ("content") && !message_obj.get_null_member ("content")) {
                    content = message_obj.get_string_member ("content");
                }

                if (reasoning.strip ().length > 0) {
                    return @"💭 *Reasoning Process:*\n$reasoning\n\n$content";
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
            } else if (first_choice.has_member ("text") && !first_choice.get_null_member ("text")) {
                return first_choice.get_string_member ("text") ?? "";
            }

            return "";
        }

        private async string send_anthropic_message_async (string base_endpoint, string key, string model, string system_prompt, string user_prompt, Cancellable cancellable) throws GLib.Error {
            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("model");
            builder.add_string_value (model);

            builder.set_member_name ("max_tokens");
            builder.add_int_value (8192);

            builder.set_member_name ("temperature");
            builder.add_double_value (config_mgr.temperature);

            if (system_prompt.length > 0) {
                builder.set_member_name ("system");
                builder.add_string_value (system_prompt);
            }

            builder.set_member_name ("messages");
            builder.begin_array ();
            builder.begin_object ();
            builder.set_member_name ("role");
            builder.add_string_value ("user");
            builder.set_member_name ("content");
            builder.add_string_value (user_prompt);
            builder.end_object ();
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

            active_cancellable = cancellable;
            GLib.Bytes? bytes = null;
            try {
                bytes = yield session.send_and_read_async (msg, GLib.Priority.DEFAULT, cancellable);
            } finally {
                if (active_cancellable == cancellable) {
                    active_cancellable = null;
                }
            }

            if (bytes == null) {
                throw new GLib.IOError.FAILED ("No response received from Anthropic API.");
            }

            string response_str = AiConfigManager.bytes_to_string (bytes);

            if (msg.status_code < 200 || msg.status_code >= 300) {
                string friendly_err = parse_error_response (response_str, msg.status_code, msg.reason_phrase, AiProvider.CLAUDE);
                throw new GLib.IOError.FAILED (friendly_err);
            }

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

            var content_arr = root_obj.get_array_member ("content");
            var full_text_sb = new GLib.StringBuilder ();
            var full_thinking_sb = new GLib.StringBuilder ();

            for (uint i = 0; i < content_arr.get_length (); i++) {
                var block = content_arr.get_object_element (i);
                string type_str = block.has_member ("type") ? block.get_string_member ("type") : "";
                if (type_str == "text" && block.has_member ("text")) {
                    full_text_sb.append (block.get_string_member ("text"));
                } else if (type_str == "thinking" && block.has_member ("thinking")) {
                    full_thinking_sb.append (block.get_string_member ("thinking"));
                }
            }

            if (full_thinking_sb.str.strip ().length > 0) {
                return @"💭 *Reasoning Process:*\n$(full_thinking_sb.str)\n\n$(full_text_sb.str)";
            }
            return full_text_sb.str;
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
                    } else if (obj.has_member ("message")) {
                        detail = obj.get_string_member ("message");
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

        private string extract_json_error_message (Json.Object err_obj) {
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

        public async string complete_code_async (string prefix, string suffix, Cancellable? cancellable = null) throws GLib.Error {
            string system_prompt = "You are a specialized code completion engine for scientific and technical documents (Quarto, R Markdown, Python, R, Julia). Return ONLY the code completion to fill in between the prefix and suffix. Do not wrap in markdown quotes, backticks, or conversational explanations.";
            string prompt = @"[PREFIX]\n$prefix\n[SUFFIX]\n$suffix\n[COMPLETION]";
            return yield send_chat_completion_async (system_prompt, prompt, cancellable);
        }
    }
}
