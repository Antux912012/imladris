// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Json;
using Gee;

namespace Imladris.Core {

    public enum AiProvider {
        OPENAI_COMPATIBLE,
        CLAUDE,
        NVIDIA_NIM,
        GITHUB,
        ANTIGRAVITY,
        HERMES,
        PI_AGENT,
        SULIMO,
        LM_STUDIO,
        COLIBRI,
        AIRLLM,
        UNSLOTH,
        HUGGINGFACE;

        public string to_string_id () {
            switch (this) {
                case OPENAI_COMPATIBLE: return "openai_compatible";
                case CLAUDE: return "claude";
                case NVIDIA_NIM: return "nvidia_nim";
                case GITHUB: return "github";
                case ANTIGRAVITY: return "antigravity";
                case HERMES: return "hermes";
                case PI_AGENT: return "pi_agent";
                case SULIMO: return "sulimo";
                case LM_STUDIO: return "lm_studio";
                case COLIBRI: return "colibri";
                case AIRLLM: return "airllm";
                case UNSLOTH: return "unsloth";
                case HUGGINGFACE: return "huggingface";
                default: return "sulimo";
            }
        }

        public static AiProvider from_string_id (string id) {
            switch (id.down ()) {
                case "openai_compatible":
                case "openai":
                case "chatgpt":
                case "gemini":
                case "deepseek":
                case "kimi":
                case "qwen":
                case "cursor":
                case "groq":
                case "cerebras":
                case "openrouter":
                case "openrouter_free":
                case "freellmapi":
                case "freellmapi_local":
                case "custom":
                    return OPENAI_COMPATIBLE;
                case "claude":
                case "anthropic":
                    return CLAUDE;
                case "nvidia":
                case "nvidia_nim":
                case "nim":
                    return NVIDIA_NIM;
                case "github":
                case "github_models":
                case "github_copilot":
                case "copilot":
                    return GITHUB;
                case "antigravity":
                case "agy":
                    return ANTIGRAVITY;
                case "hermes":
                    return HERMES;
                case "pi_agent":
                case "piagent":
                case "pi":
                    return PI_AGENT;
                case "sulimo":
                case "elrond":
                    return SULIMO;
                case "lm_studio":
                case "local_llama":
                case "ollama":
                case "cherry":
                case "cherry_studio":
                    return LM_STUDIO;
                case "colibri":
                    return COLIBRI;
                case "airllm":
                    return AIRLLM;
                case "unsloth":
                    return UNSLOTH;
                case "huggingface":
                case "hf":
                    return HUGGINGFACE;
                default:
                    return SULIMO;
            }
        }

        public string get_display_name () {
            switch (this) {
                case OPENAI_COMPATIBLE: return "OpenAI-Compatible API (OpenAI / Gemini / DeepSeek / Custom)";
                case CLAUDE: return "Claude (Anthropic API)";
                case NVIDIA_NIM: return "NVIDIA NIM (integrate.api.nvidia.com)";
                case GITHUB: return "GitHub (Models & Copilot)";
                case ANTIGRAVITY: return "Antigravity (agy Agent Harness)";
                case HERMES: return "Hermes Agent Harness";
                case PI_AGENT: return "Pi Agent Harness";
                case SULIMO: return "Sulimo Engine (Elrond Mini & Standard)";
                case LM_STUDIO: return "LM Studio (localhost:1234)";
                case COLIBRI: return "Colibrì Local Engine (localhost:11435)";
                case AIRLLM: return "AirLLM Local Engine (localhost:11436)";
                case UNSLOTH: return "Unsloth Local Engine (localhost:11437)";
                case HUGGINGFACE: return "HuggingFace (Local / Inference API)";
                default: return "Unknown";
            }
        }

        public string get_short_name () {
            switch (this) {
                case OPENAI_COMPATIBLE: return "OpenAI-Compatible";
                case CLAUDE: return "Claude";
                case NVIDIA_NIM: return "NVIDIA NIM";
                case GITHUB: return "GitHub";
                case ANTIGRAVITY: return "Antigravity";
                case HERMES: return "Hermes";
                case PI_AGENT: return "Pi Agent";
                case SULIMO: return "Sulimo (Elrond)";
                case LM_STUDIO: return "LM Studio";
                case COLIBRI: return "Colibrì";
                case AIRLLM: return "AirLLM";
                case UNSLOTH: return "Unsloth";
                case HUGGINGFACE: return "HuggingFace";
                default: return "AI";
            }
        }

        public string get_icon_name () {
            switch (this) {
                case OPENAI_COMPATIBLE: return "ai-openai";
                case CLAUDE: return "ai-claude";
                case NVIDIA_NIM: return "ai-nvidia";
                case GITHUB: return "accessories-text-editor-symbolic";
                case ANTIGRAVITY: return "ai-elrond";
                case HERMES: return "utilities-terminal-symbolic";
                case PI_AGENT: return "utilities-terminal-symbolic";
                case SULIMO: return "ai-elrond";
                case LM_STUDIO: return "ai-lmstudio";
                case COLIBRI: return "ai-custom";
                case AIRLLM: return "ai-custom";
                case UNSLOTH: return "ai-custom";
                case HUGGINGFACE: return "ai-custom";
                default: return "system-run-symbolic";
            }
        }

        public string get_default_endpoint () {
            switch (this) {
                case OPENAI_COMPATIBLE: return "https://api.openai.com/v1";
                case CLAUDE: return "https://api.anthropic.com/v1";
                case NVIDIA_NIM: return "https://integrate.api.nvidia.com/v1";
                case GITHUB: return "https://models.inference.ai.azure.com";
                case ANTIGRAVITY: return "local://agy";
                case HERMES: return "local://hermes";
                case PI_AGENT: return "local://pi";
                case SULIMO: return "local://sulimo";
                case LM_STUDIO: return "http://localhost:1234/v1";
                case COLIBRI: return "http://localhost:11435/v1";
                case AIRLLM: return "http://localhost:11436/v1";
                case UNSLOTH: return "http://localhost:11437/v1";
                case HUGGINGFACE: return "http://localhost:11438/v1";
                default: return "";
            }
        }

        public string get_default_model () {
            switch (this) {
                case OPENAI_COMPATIBLE: return "gpt-4o";
                case CLAUDE: return "claude-sonnet-4-20250514";
                case NVIDIA_NIM: return "meta/llama-3.3-70b-instruct";
                case GITHUB: return "gpt-4o-mini";
                case ANTIGRAVITY: return "gemini-2.5-pro";
                case HERMES: return "default";
                case PI_AGENT: return "default";
                case SULIMO: return "elrond-mini-test-llm";
                case LM_STUDIO: return "default";
                case COLIBRI: return "default";
                case AIRLLM: return "default";
                case UNSLOTH: return "default";
                case HUGGINGFACE: return "Qwen/Qwen2.5-Coder-7B-Instruct";
                default: return "";
            }
        }

        public string[] get_recommended_models () {
            switch (this) {
                case OPENAI_COMPATIBLE:
                    return { "gpt-4o", "gpt-4o-mini", "gemini-2.5-pro", "deepseek-chat", "qwen2.5-coder-32b-instruct" };
                case CLAUDE:
                    return { "claude-sonnet-4-20250514", "claude-3-7-sonnet-20250219", "claude-3-5-haiku-20241022" };
                case NVIDIA_NIM:
                    return { "meta/llama-3.3-70b-instruct", "deepseek-ai/deepseek-r1", "nvidia/llama-3.1-nemotron-70b-instruct", "qwen/qwen2.5-coder-32b-instruct" };
                case GITHUB:
                    return { "gpt-4o-mini", "gpt-4o", "claude-3.5-sonnet", "Meta-Llama-3.1-70B-Instruct" };
                case ANTIGRAVITY:
                    return { "gemini-2.5-pro", "gemini-2.5-flash", "auto" };
                case HERMES:
                    return { "default", "auto" };
                case PI_AGENT:
                    return { "default", "auto" };
                case SULIMO:
                    return { "elrond-mini-test-llm", "elrond-standard" };
                case LM_STUDIO:
                    return { "default", "loaded-model", "qwen2.5-coder-7b", "deepseek-r1-distill-qwen-7b" };
                case COLIBRI:
                    return { "default", "qwen2.5-coder-7b", "llama-3.2-3b" };
                case AIRLLM:
                    return { "default", "Qwen/Qwen2.5-Coder-7B-Instruct", "meta-llama/Llama-3.2-3B-Instruct" };
                case UNSLOTH:
                    return { "default", "unsloth/Qwen3.5-4B-GGUF", "unsloth/Qwen3.5-2B-GGUF" };
                case HUGGINGFACE:
                    return { "Qwen/Qwen2.5-Coder-7B-Instruct", "Qwen/Qwen2.5-Coder-1.5B-Instruct", "LiquidAI/LFM2.5-1.2B-Instruct" };
                default:
                    return {};
            }
        }

        public string? get_api_key_help_url () {
            switch (this) {
                case OPENAI_COMPATIBLE: return "https://platform.openai.com/api-keys";
                case CLAUDE: return "https://console.anthropic.com/settings/keys";
                case NVIDIA_NIM: return "https://build.nvidia.com";
                case GITHUB: return "https://github.com/marketplace/models";
                case LM_STUDIO: return "https://lmstudio.ai";
                case HUGGINGFACE: return "https://huggingface.co/settings/tokens";
                case SULIMO: return "https://github.com/Antux912012/Sulimo";
                default: return null;
            }
        }

        public string? get_env_var_name () {
            switch (this) {
                case OPENAI_COMPATIBLE: return "OPENAI_API_KEY";
                case CLAUDE: return "ANTHROPIC_API_KEY";
                case NVIDIA_NIM: return "NVIDIA_API_KEY";
                case GITHUB: return "GITHUB_TOKEN";
                case HUGGINGFACE: return "HF_TOKEN";
                default: return null;
            }
        }

        public bool requires_api_key () {
            switch (this) {
                case SULIMO:
                case LM_STUDIO:
                case COLIBRI:
                case AIRLLM:
                case UNSLOTH:
                case HUGGINGFACE:
                case ANTIGRAVITY:
                case HERMES:
                case PI_AGENT:
                    return false;
                default:
                    return true;
            }
        }

        public bool is_free_tier () {
            switch (this) {
                case NVIDIA_NIM:
                case GITHUB:
                    return true;
                default:
                    return false;
            }
        }

        public bool is_local () {
            switch (this) {
                case SULIMO:
                case LM_STUDIO:
                case COLIBRI:
                case AIRLLM:
                case UNSLOTH:
                case HUGGINGFACE:
                    return true;
                default:
                    return false;
            }
        }

        public bool is_agent_harness () {
            switch (this) {
                case ANTIGRAVITY:
                case HERMES:
                case PI_AGENT:
                    return true;
                default:
                    return false;
            }
        }
    }

    public class ProviderSettings : GLib.Object {
        public string endpoint { get; set; default = ""; }
        public string api_key { get; set; default = ""; }
        public string model { get; set; default = ""; }
        public string auth_type { get; set; default = "api_key"; } // "api_key" or "oauth_token"

        public ProviderSettings clone () {
            var copy = new ProviderSettings ();
            copy.endpoint = this.endpoint;
            copy.api_key = this.api_key;
            copy.model = this.model;
            copy.auth_type = this.auth_type;
            return copy;
        }
    }

    public enum AiResponseDetail {
        CONCISE,
        BALANCED,
        DETAILED;

        public string to_string_id () {
            switch (this) {
                case CONCISE: return "concise";
                case DETAILED: return "detailed";
                default: return "balanced";
            }
        }

        public static AiResponseDetail from_string_id (string id) {
            switch (id.down ()) {
                case "concise": return CONCISE;
                case "detailed": return DETAILED;
                default: return BALANCED;
            }
        }

        public string get_display_name () {
            switch (this) {
                case CONCISE: return "Concise";
                case DETAILED: return "Detailed";
                default: return "Balanced";
            }
        }

        public string get_instruction () {
            switch (this) {
                case CONCISE:
                    return "Keep the answer brief and direct. Include only essential explanation and code.";
                case DETAILED:
                    return "Provide a thorough, well-structured answer with relevant assumptions, steps, and caveats.";
                default:
                    return "Balance clear explanations with concise, directly usable code.";
            }
        }
    }

    public class AiConfigManager : GLib.Object {
        private static AiConfigManager? _instance = null;

        private AiProvider _active_provider = AiProvider.SULIMO;
        public AiProvider active_provider {
            get { return _active_provider; }
            set {
                if (_active_provider != value) {
                    _active_provider = value;
                    provider_changed (value);
                    config_changed ();
                    save ();
                }
            }
        }

        private double _temperature = 0.2;
        public double temperature {
            get { return _temperature; }
            set {
                if (_temperature != value) {
                    _temperature = value;
                    config_changed ();
                    save ();
                }
            }
        }

        private AiResponseDetail _response_detail = AiResponseDetail.BALANCED;
        public AiResponseDetail response_detail {
            get { return _response_detail; }
            set {
                if (_response_detail != value) {
                    _response_detail = value;
                    config_changed ();
                    save ();
                }
            }
        }

        public bool auto_failover_enabled { get; set; default = false; }
        public bool free_api_consent_accepted { get; set; default = false; }

        private Gee.HashMap<string, ProviderSettings> providers;

        public signal void config_changed ();
        public signal void provider_changed (AiProvider provider);

        public static AiConfigManager get_default () {
            if (_instance == null) {
                _instance = new AiConfigManager ();
            }
            return _instance;
        }

        private AiConfigManager () {
            providers = new Gee.HashMap<string, ProviderSettings> ();
            init_defaults ();
            load ();
            auto_detect_env_keys ();
        }

        private void init_defaults () {
            AiProvider[] all = {
                AiProvider.OPENAI_COMPATIBLE,
                AiProvider.CLAUDE,
                AiProvider.NVIDIA_NIM,
                AiProvider.GITHUB,
                AiProvider.ANTIGRAVITY,
                AiProvider.HERMES,
                AiProvider.PI_AGENT,
                AiProvider.SULIMO,
                AiProvider.LM_STUDIO,
                AiProvider.COLIBRI,
                AiProvider.AIRLLM,
                AiProvider.UNSLOTH,
                AiProvider.HUGGINGFACE
            };

            foreach (var prov in all) {
                string id = prov.to_string_id ();
                if (!providers.has_key (id)) {
                    var s = new ProviderSettings ();
                    s.endpoint = prov.get_default_endpoint ();
                    s.model = prov.get_default_model ();
                    s.api_key = "";
                    s.auth_type = "api_key";
                    providers.set (id, s);
                }
            }
        }

        private void auto_detect_env_keys () {
            // Check if user has environment variables set and use them if config has no key
            AiProvider[] check_order = {
                AiProvider.OPENAI_COMPATIBLE,
                AiProvider.CLAUDE,
                AiProvider.NVIDIA_NIM,
                AiProvider.GITHUB,
                AiProvider.HUGGINGFACE
            };

            foreach (var prov in check_order) {
                string? env_var = prov.get_env_var_name ();
                string? env_val = null;
                if (env_var != null) {
                    env_val = GLib.Environment.get_variable (env_var);
                }
                if (prov == AiProvider.CLAUDE && (env_val == null || env_val == "")) {
                    env_val = GLib.Environment.get_variable ("CLAUDE_API_KEY");
                }
                if (prov == AiProvider.NVIDIA_NIM && (env_val == null || env_val == "")) {
                    env_val = GLib.Environment.get_variable ("NIM_API_KEY");
                }

                if (env_val != null && env_val.strip ().length > 0) {
                    var s = get_settings_for (prov);
                    if (s.api_key == "") {
                        s.api_key = env_val.strip ();
                    }
                }
            }
        }

        public ProviderSettings get_settings_for (AiProvider provider) {
            string id = provider.to_string_id ();
            if (!providers.has_key (id)) {
                var s = new ProviderSettings ();
                s.endpoint = provider.get_default_endpoint ();
                s.model = provider.get_default_model ();
                s.api_key = "";
                s.auth_type = "api_key";
                providers.set (id, s);
            }
            return providers.get (id);
        }

        public string get_endpoint_for (AiProvider provider) {
            var s = get_settings_for (provider);
            if (s.endpoint.strip ().length > 0) {
                return s.endpoint.strip ();
            }
            return provider.get_default_endpoint ();
        }

        public string get_api_key_for (AiProvider provider) {
            var s = get_settings_for (provider);
            if (s.api_key.strip ().length > 0) {
                return s.api_key.strip ();
            }

            // Fallback to environment variables
            string? env_var = provider.get_env_var_name ();
            if (env_var != null) {
                string? env_val = GLib.Environment.get_variable (env_var);
                if (env_val != null && env_val.strip ().length > 0) {
                    return env_val.strip ();
                }
            }

            if (provider == AiProvider.CLAUDE) {
                string? c_key = GLib.Environment.get_variable ("CLAUDE_API_KEY");
                if (c_key != null && c_key.strip ().length > 0) {
                    return c_key.strip ();
                }
            } else if (provider == AiProvider.NVIDIA_NIM) {
                string? n_key = GLib.Environment.get_variable ("NIM_API_KEY");
                if (n_key != null && n_key.strip ().length > 0) {
                    return n_key.strip ();
                }
            }

            return "";
        }

        public string get_model_for (AiProvider provider) {
            var s = get_settings_for (provider);
            if (s.model.strip ().length > 0) {
                return s.model.strip ();
            }
            return provider.get_default_model ();
        }

        public void set_model_for (AiProvider provider, string model) {
            var settings = get_settings_for (provider);
            string clean_model = model.strip ();
            if (settings.model != clean_model) {
                settings.model = clean_model;
                config_changed ();
                save ();
            }
        }

        public bool has_valid_key (AiProvider provider) {
            if (!provider.requires_api_key ()) {
                return true;
            }
            return get_api_key_for (provider).length > 0;
        }

        public void set_provider_config (AiProvider provider, string endpoint, string api_key, string model, string auth_type = "api_key") {
            var s = get_settings_for (provider);
            s.endpoint = endpoint.strip ();
            s.api_key = api_key.strip ();
            s.model = model.strip ();
            s.auth_type = auth_type.strip ();
            config_changed ();
            save ();
        }

        public Gee.ArrayList<AiProvider> get_free_fallback_candidates (AiProvider primary) {
            var list = new Gee.ArrayList<AiProvider> ();
            AiProvider[] order = {
                AiProvider.NVIDIA_NIM,
                AiProvider.GITHUB
            };
            foreach (var prov in order) {
                if (prov == primary) continue;
                if (get_api_key_for (prov).length > 0) {
                    list.add (prov);
                }
            }
            return list;
        }

        public static string normalize_endpoint (string base_url, string path = "/chat/completions") {
            string clean = base_url.strip ();
            while (clean.has_suffix ("/")) {
                clean = clean.substring (0, clean.length - 1);
            }
            if (clean.has_suffix (path)) {
                return clean;
            }
            return clean + path;
        }

        public static string bytes_to_string (GLib.Bytes bytes) {
            return PlatformUtils.bytes_to_string (bytes);
        }

        public static void open_url (string url) {
            try {
                GLib.AppInfo.launch_default_for_uri (url, null);
            } catch (GLib.Error e) {
                GLib.warning ("Failed to open URL '%s': %s", url, e.message);
            }
        }

        private string get_config_file_path () {
            string dir = GLib.Path.build_filename (GLib.Environment.get_user_config_dir (), "imladris");
            GLib.DirUtils.create_with_parents (dir, 0700);
            return GLib.Path.build_filename (dir, "ai_config.json");
        }

        public void load () {
            string config_file = get_config_file_path ();
            if (!GLib.FileUtils.test (config_file, GLib.FileTest.EXISTS)) {
                return;
            }

            try {
                string content;
                GLib.FileUtils.get_contents (config_file, out content);
                var parser = new Json.Parser ();
                parser.load_from_data (content, -1);
                var root = parser.get_root ();
                if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                    return;
                }

                var root_obj = root.get_object ();
                if (root_obj.has_member ("active_provider")) {
                    _active_provider = AiProvider.from_string_id (root_obj.get_string_member ("active_provider"));
                }
                if (root_obj.has_member ("temperature")) {
                    _temperature = root_obj.get_double_member ("temperature");
                }
                if (root_obj.has_member ("response_detail")) {
                    _response_detail = AiResponseDetail.from_string_id (root_obj.get_string_member ("response_detail"));
                }
                if (root_obj.has_member ("auto_failover_enabled")) {
                    auto_failover_enabled = root_obj.get_boolean_member ("auto_failover_enabled");
                }
                if (root_obj.has_member ("free_api_consent_accepted")) {
                    free_api_consent_accepted = root_obj.get_boolean_member ("free_api_consent_accepted");
                }

                if (root_obj.has_member ("providers")) {
                    var provs_obj = root_obj.get_object_member ("providers");
                    foreach (var member_name in provs_obj.get_members ()) {
                        var prov_data = provs_obj.get_object_member (member_name);
                        var s = new ProviderSettings ();
                        if (prov_data.has_member ("endpoint")) s.endpoint = prov_data.get_string_member ("endpoint");
                        if (prov_data.has_member ("api_key")) s.api_key = prov_data.get_string_member ("api_key");
                        if (prov_data.has_member ("model")) s.model = prov_data.get_string_member ("model");
                        if (prov_data.has_member ("auth_type")) s.auth_type = prov_data.get_string_member ("auth_type");
                        providers.set (member_name, s);
                    }
                }
            } catch (GLib.Error e) {
                GLib.warning ("Failed to load AI configuration: %s", e.message);
            }
        }

        public void save () {
            try {
                string config_file = get_config_file_path ();
                var builder = new Json.Builder ();
                builder.begin_object ();

                builder.set_member_name ("active_provider");
                builder.add_string_value (active_provider.to_string_id ());

                builder.set_member_name ("temperature");
                builder.add_double_value (temperature);

                builder.set_member_name ("response_detail");
                builder.add_string_value (response_detail.to_string_id ());

                builder.set_member_name ("auto_failover_enabled");
                builder.add_boolean_value (auto_failover_enabled);

                builder.set_member_name ("free_api_consent_accepted");
                builder.add_boolean_value (free_api_consent_accepted);

                builder.set_member_name ("providers");
                builder.begin_object ();

                foreach (var entry in providers.entries) {
                    builder.set_member_name (entry.key);
                    builder.begin_object ();
                    builder.set_member_name ("endpoint");
                    builder.add_string_value (entry.value.endpoint);
                    builder.set_member_name ("api_key");
                    builder.add_string_value (entry.value.api_key);
                    builder.set_member_name ("model");
                    builder.add_string_value (entry.value.model);
                    builder.set_member_name ("auth_type");
                    builder.add_string_value (entry.value.auth_type);
                    builder.end_object ();
                }

                builder.end_object ();
                builder.end_object ();

                var generator = new Json.Generator ();
                generator.set_root (builder.get_root ());
                generator.pretty = true;
                string json_data = generator.to_data (null);

                GLib.FileUtils.set_contents (config_file, json_data);

                // Ensure file is only readable by current user (0600)
                try {
                    var gfile = GLib.File.new_for_path (config_file);
                    gfile.set_attribute_uint32 (GLib.FileAttribute.UNIX_MODE, 0600, GLib.FileQueryInfoFlags.NONE, null);
                } catch (GLib.Error err) {
                    // Ignore filesystem attribute errors
                }
            } catch (GLib.Error e) {
                GLib.warning ("Failed to save AI configuration: %s", e.message);
            }
        }
    }
}
