// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Json;
using Gee;
using Imladris.Core;

namespace Imladris.Tests {

    public static int main (string[] args) {
        try {
            string tmp_xdg = GLib.DirUtils.make_tmp ("imladris-ai-test-XXXXXX");
            GLib.Environment.set_variable ("HOME", tmp_xdg, true);
            GLib.Environment.set_variable ("XDG_CONFIG_HOME", GLib.Path.build_filename (tmp_xdg, "config"), true);
            GLib.Environment.set_variable ("XDG_DATA_HOME", GLib.Path.build_filename (tmp_xdg, "data"), true);
            GLib.Environment.set_variable ("XDG_CACHE_HOME", GLib.Path.build_filename (tmp_xdg, "cache"), true);
        } catch (GLib.Error e) {}
        GLib.Environment.set_variable ("GSETTINGS_BACKEND", "memory", true);
        GLib.Test.init (ref args);

        GLib.Test.add_func ("/ai/provider_metadata", test_ai_provider_metadata);
        GLib.Test.add_func ("/ai/url_normalization", test_url_normalization);
        GLib.Test.add_func ("/ai/bytes_to_string", test_bytes_to_string);
        GLib.Test.add_func ("/ai/model_list_parsing", test_model_list_parsing);
        GLib.Test.add_func ("/ai/local_model_catalog", test_local_model_catalog);
        GLib.Test.add_func ("/ai/response_detail", test_response_detail);
        GLib.Test.add_func ("/ai/config_manager_defaults_and_persistence", test_config_manager);
        GLib.Test.add_func ("/ai/deepseek_reasoning_parsing", test_deepseek_reasoning_parsing);
        GLib.Test.add_func ("/ai/claude_messages_parsing", test_claude_messages_parsing);
        GLib.Test.add_func ("/ai/think_tag_extraction", test_think_tag_extraction);
        GLib.Test.add_func ("/ai/env_var_fallback", test_env_var_fallback);
        GLib.Test.add_func ("/theming/app_theme_metadata", test_app_theme);
        GLib.Test.add_func ("/theming/gnome_accent_metadata", test_gnome_accent_metadata);
        GLib.Test.add_func ("/core/distro_detection", test_distro_detection);
        GLib.Test.add_func ("/core/toolchain_path_validation", test_toolchain_path_validation);
        GLib.Test.add_func ("/ai/elrond_binary_discovery", test_elrond_binary_discovery);
        GLib.Test.add_func ("/ai/side_panel_position", test_side_panel_position);
        GLib.Test.add_func ("/ai/free_and_copilot_providers", test_free_and_copilot_providers);
        GLib.Test.add_func ("/ai/failover_error_classification", test_failover_error_classification);
        GLib.Test.add_func ("/ai/copilot_json_parsing", test_copilot_json_parsing);
        GLib.Test.add_func ("/ai/chunk_edit_preserving_options", test_chunk_edit_preserving_options);
        GLib.Test.add_func ("/ai/elrond_intent_routing_and_history", test_elrond_intent_routing_and_history);
        GLib.Test.add_func ("/ai/elrond_hardware_auto_optimizer", test_elrond_hardware_auto_optimizer);
        GLib.Test.add_func ("/core/flatpak_host_bridge_and_router", test_flatpak_host_bridge_and_router);
        GLib.Test.add_func ("/security/airgapped_policy_and_phi_guard", test_airgapped_policy_and_phi_guard);

        return GLib.Test.run ();
    }

    private static void test_ai_provider_metadata () {
        // 1. Google Gemini
        var gemini = AiProvider.GEMINI;
        assert (gemini.to_string_id () == "gemini");
        assert (AiProvider.from_string_id ("gemini") == AiProvider.GEMINI);
        assert (gemini.get_default_endpoint () == "https://generativelanguage.googleapis.com/v1beta/openai");
        assert (gemini.get_default_model () == "gemini-3.6-flash");
        assert (gemini.get_api_key_help_url () == "https://aistudio.google.com/app/apikey");
        assert (gemini.get_env_var_name () == "GEMINI_API_KEY");
        assert (gemini.requires_api_key () == true);

        // 2. Claude (Anthropic)
        var claude = AiProvider.CLAUDE;
        assert (claude.to_string_id () == "claude");
        assert (AiProvider.from_string_id ("claude") == AiProvider.CLAUDE);
        assert (AiProvider.from_string_id ("anthropic") == AiProvider.CLAUDE);
        assert (claude.get_default_endpoint () == "https://api.anthropic.com/v1");
        assert (claude.get_default_model () == "claude-3-5-sonnet-20241022");
        assert (claude.get_api_key_help_url () == "https://console.anthropic.com/settings/keys");
        assert (claude.get_env_var_name () == "ANTHROPIC_API_KEY");
        assert (claude.requires_api_key () == true);

        // 3. OpenAI
        var openai = AiProvider.OPENAI;
        assert (openai.to_string_id () == "openai");
        assert (AiProvider.from_string_id ("openai") == AiProvider.OPENAI);
        assert (AiProvider.from_string_id ("chatgpt") == AiProvider.OPENAI);
        assert (openai.get_default_endpoint () == "https://api.openai.com/v1");
        assert (openai.get_default_model () == "gpt-4o");
        assert (openai.get_api_key_help_url () == "https://platform.openai.com/api-keys");
        assert (openai.get_env_var_name () == "OPENAI_API_KEY");
        assert (openai.requires_api_key () == true);

        // 4. DeepSeek
        var ds = AiProvider.DEEPSEEK;
        assert (ds.to_string_id () == "deepseek");
        assert (AiProvider.from_string_id ("deepseek") == AiProvider.DEEPSEEK);
        assert (ds.get_default_endpoint () == "https://api.deepseek.com/v1");
        assert (ds.get_default_model () == "deepseek-chat");
        assert (ds.get_api_key_help_url () == "https://platform.deepseek.com/api_keys");
        assert (ds.get_env_var_name () == "DEEPSEEK_API_KEY");
        assert (ds.requires_api_key () == true);

        // 5. Kimi
        var kimi = AiProvider.KIMI;
        assert (kimi.to_string_id () == "kimi");
        assert (AiProvider.from_string_id ("kimi") == AiProvider.KIMI);
        assert (kimi.get_default_endpoint () == "https://api.moonshot.cn/v1");
        assert (kimi.get_default_model () == "moonshot-v1-8k");
        assert (kimi.get_api_key_help_url () == "https://platform.moonshot.cn/console/api-keys");
        assert (kimi.get_env_var_name () == "MOONSHOT_API_KEY");
        assert (kimi.requires_api_key () == true);

        // 6. Qwen
        var qwen = AiProvider.QWEN;
        assert (qwen.to_string_id () == "qwen");
        assert (AiProvider.from_string_id ("qwen") == AiProvider.QWEN);
        assert (qwen.get_default_endpoint () == "https://dashscope-intl.aliyuncs.com/compatible-mode/v1");
        assert (qwen.get_default_model () == "qwen2.5-coder-32b-instruct");
        assert (qwen.get_api_key_help_url () == "https://dashscope.console.aliyun.com/apiKey");
        assert (qwen.get_env_var_name () == "DASHSCOPE_API_KEY");
        assert (qwen.requires_api_key () == true);

        // 7. Cursor API Compatibility
        var cursor = AiProvider.CURSOR;
        assert (cursor.to_string_id () == "cursor");
        assert (AiProvider.from_string_id ("cursor") == AiProvider.CURSOR);
        assert (cursor.get_default_endpoint () == "https://api.cursor.sh/v1");
        assert (cursor.get_default_model () == "cursor-small");
        assert (cursor.get_api_key_help_url () == "https://cursor.com");
        assert (cursor.get_env_var_name () == "CURSOR_API_KEY");
        assert (cursor.requires_api_key () == true);

        // 8. NVIDIA NIM
        var nvidia = AiProvider.NVIDIA_NIM;
        assert (nvidia.to_string_id () == "nvidia_nim");
        assert (AiProvider.from_string_id ("nvidia_nim") == AiProvider.NVIDIA_NIM);
        assert (AiProvider.from_string_id ("nvidia") == AiProvider.NVIDIA_NIM);
        assert (AiProvider.from_string_id ("nim") == AiProvider.NVIDIA_NIM);
        assert (nvidia.get_default_endpoint () == "https://integrate.api.nvidia.com/v1");
        assert (nvidia.get_default_model () == "meta/llama-3.3-70b-instruct");
        assert (nvidia.get_api_key_help_url () == "https://build.nvidia.com");
        assert (nvidia.get_env_var_name () == "NVIDIA_API_KEY");
        assert (nvidia.requires_api_key () == true);

        // 9. Local engines
        var ollama = AiProvider.OLLAMA;
        assert (ollama.requires_api_key () == false);
        assert (ollama.get_default_endpoint () == "http://localhost:11434/v1");

        var lm_studio = AiProvider.LM_STUDIO;
        assert (lm_studio.to_string_id () == "lm_studio");
        assert (AiProvider.from_string_id ("lm_studio") == AiProvider.LM_STUDIO);
        assert (AiProvider.from_string_id ("local_llama") == AiProvider.LM_STUDIO);
        assert (lm_studio.requires_api_key () == false);
        assert (lm_studio.get_default_endpoint () == "http://localhost:1234/v1");
        assert (lm_studio.get_default_model () == "default");

        var cherry = AiProvider.CHERRY_STUDIO;
        assert (cherry.to_string_id () == "cherry_studio");
        assert (AiProvider.from_string_id ("cherry_studio") == AiProvider.CHERRY_STUDIO);
        assert (AiProvider.from_string_id ("cherry") == AiProvider.CHERRY_STUDIO);
        assert (cherry.requires_api_key () == false);
        assert (cherry.get_default_endpoint () == "http://localhost:23333/v1");
        assert (cherry.get_icon_name () == "ai-custom");

        var agy = AiProvider.ANTIGRAVITY;
        assert (agy.to_string_id () == "antigravity");
        assert (AiProvider.from_string_id ("antigravity") == AiProvider.ANTIGRAVITY);
        assert (AiProvider.from_string_id ("agy") == AiProvider.ANTIGRAVITY);
        assert (agy.requires_api_key () == false);
        assert (agy.get_default_endpoint () == "local://agy");
        assert (agy.get_icon_name () == "ai-elrond");

        // 10. AI Model Logo Icon Identifiers
        assert (gemini.get_icon_name () == "ai-gemini");
        assert (claude.get_icon_name () == "ai-claude");
        assert (openai.get_icon_name () == "ai-openai");
        assert (ds.get_icon_name () == "ai-deepseek");
        assert (kimi.get_icon_name () == "ai-kimi");
        assert (qwen.get_icon_name () == "ai-qwen");
        assert (cursor.get_icon_name () == "ai-cursor");
        assert (nvidia.get_icon_name () == "ai-nvidia");
        assert (ollama.get_icon_name () == "ai-ollama");
        assert (lm_studio.get_icon_name () == "ai-lmstudio");
        assert (cherry.get_icon_name () == "ai-custom");
        assert (agy.get_icon_name () == "ai-elrond");
        assert (AiProvider.CUSTOM.get_icon_name () == "ai-custom");
    }

    private static void test_url_normalization () {
        // Base URLs with and without trailing slashes
        assert (AiConfigManager.normalize_endpoint ("https://api.deepseek.com/v1") == "https://api.deepseek.com/v1/chat/completions");
        assert (AiConfigManager.normalize_endpoint ("https://api.deepseek.com/v1/") == "https://api.deepseek.com/v1/chat/completions");
        assert (AiConfigManager.normalize_endpoint ("https://api.deepseek.com/v1///") == "https://api.deepseek.com/v1/chat/completions");

        // Already contains endpoint
        assert (AiConfigManager.normalize_endpoint ("https://api.deepseek.com/v1/chat/completions") == "https://api.deepseek.com/v1/chat/completions");
        assert (AiConfigManager.normalize_endpoint ("https://api.deepseek.com/v1/chat/completions/") == "https://api.deepseek.com/v1/chat/completions");

        // Custom path
        assert (AiConfigManager.normalize_endpoint ("http://localhost:11434/v1", "/models") == "http://localhost:11434/v1/models");
    }

    private static void test_bytes_to_string () {
        string original = "Hello from Imladris AI with UTF-8 characters: 🌟🧠🌙⚡";
        var bytes = new GLib.Bytes (original.data);
        string converted = AiConfigManager.bytes_to_string (bytes);
        assert (converted == original);

        var empty_bytes = new GLib.Bytes (new uint8[0]);
        assert (AiConfigManager.bytes_to_string (empty_bytes) == "");
    }

    private static void test_model_list_parsing () {
        string gemini_response = """
        {
          "models": [
            {"name": "models/gemini-3.6-flash", "supportedGenerationMethods": ["generateContent", "countTokens"]},
            {"name": "models/text-embedding-004", "supportedGenerationMethods": ["embedContent"]},
            {"name": "models/gemini-4-argon", "supportedGenerationMethods": ["generateContent"]}
          ]
        }
        """;
        try {
            string[] gemini_models = AiClient.parse_model_ids (gemini_response, AiProvider.GEMINI);
            assert (gemini_models.length == 2);
            assert (gemini_models[0] == "gemini-3.6-flash");
            assert (gemini_models[1] == "gemini-4-argon");

            string openai_response = """{"data":[{"id":"model-a"},{"id":"model-b"},{"id":"model-a"}]}""";
            string[] openai_models = AiClient.parse_model_ids (openai_response, AiProvider.OPENAI);
            assert (openai_models.length == 2);
            assert (openai_models[0] == "model-a");
            assert (openai_models[1] == "model-b");
        } catch (GLib.Error e) {
            assert_not_reached ();
        }
    }

    private static void test_response_detail () {
        assert (AiResponseDetail.from_string_id ("concise") == AiResponseDetail.CONCISE);
        assert (AiResponseDetail.from_string_id ("detailed").get_instruction ().contains ("thorough"));
        assert (AiResponseDetail.from_string_id ("unknown") == AiResponseDetail.BALANCED);
    }

    private static void test_local_model_catalog () {
        var catalog = Imladris.AI.LocalModelManager.get_catalog ();
        assert (catalog.size == 11);
        assert (catalog[0].id == "elrond-mini-test-llm");
        assert (catalog[0].fits_2gb_profile);
        string tree_json = """
        [
          {"path": "model-Q4_K_M-00001-of-00002.gguf", "size": 600},
          {"path": "model-Q4_K_M-00002-of-00002.gguf", "size": 400},
          {"path": "model-Q4_K_M.gguf", "size": 1024},
          {"path": "model-Q6_K.gguf", "size": 2048},
          {"path": "README.md", "size": 10}
        ]
        """;
        try {
            string[] selected = Imladris.AI.LocalModelManager.select_gguf_files (
                tree_json, { "UD-Q4_K_XL", "Q4_K_M" }
            );
            assert (selected.length == 1);
            assert (selected[0] == "model-Q4_K_M.gguf");
            string[] shard_selection = Imladris.AI.LocalModelManager.select_gguf_files (
                """[{"path":"split-Q4_K_M-00001-of-00002.gguf"},{"path":"split-Q4_K_M-00002-of-00002.gguf"}]""",
                { "Q4_K_M" }
            );
            assert (shard_selection.length == 2);
            assert (shard_selection[0] == "split-Q4_K_M-00001-of-00002.gguf");
            assert (shard_selection[1] == "split-Q4_K_M-00002-of-00002.gguf");
            assert (catalog[8].repository == "bartowski/Qwen_Qwen3-1.7B-GGUF");

            var compact_model = catalog[6];
            string[] standard_args = Imladris.AI.ElrondEngineController.build_managed_server_argv (
                "llama-server", "/tmp/model.gguf", compact_model
            );
            assert (contains_pair (standard_args, "-c", "4096"));
            assert (contains_pair (standard_args, "-ctk", "q8_0"));
            assert (contains_pair (standard_args, "-ctv", "q8_0"));
            assert (contains_pair (standard_args, "-np", "1"));
            assert (contains_pair (standard_args, "-ngl", "0"));
            assert (contains_pair (standard_args, "-fit", "off"));
            assert (contains_pair (standard_args, "-ub", "128"));
            assert (contains_value (standard_args, "--no-warmup"));
            assert (!contains_value (standard_args, "-lm"));
            assert (!contains_value (standard_args, "--mlock"));

            string[] tight_args = Imladris.AI.ElrondEngineController.build_managed_server_argv (
                "llama-server", "/tmp/model.gguf", catalog[7]
            );
            assert (contains_pair (tight_args, "-c", "2048"));
            assert (contains_pair (tight_args, "-ctk", "q4_0"));
            assert (contains_pair (tight_args, "-ctv", "q4_0"));
            assert (contains_pair (tight_args, "-b", "256"));
            assert (ElrondMode.MANAGED_LLAMA.to_string_id () == "managed_llama");
        } catch (GLib.Error e) {
            assert_not_reached ();
        }
    }

    private static bool contains_pair (string[] values, string key, string value) {
        for (int i = 0; i + 1 < values.length; i++) {
            if (values[i] == key && values[i + 1] == value) {
                return true;
            }
        }
        return false;
    }

    private static bool contains_value (string[] values, string value) {
        foreach (string candidate in values) {
            if (candidate == value) {
                return true;
            }
        }
        return false;
    }

    private static void test_config_manager () {
        var mgr = AiConfigManager.get_default ();

        // Test settings retrieval and modification
        mgr.set_provider_config (AiProvider.GEMINI, "https://generativelanguage.googleapis.com/v1beta/openai", "test_gemini_key", "gemini-2.0-flash");
        assert (mgr.get_api_key_for (AiProvider.GEMINI) == "test_gemini_key");
        assert (mgr.get_model_for (AiProvider.GEMINI) == "gemini-2.0-flash");
        assert (mgr.has_valid_key (AiProvider.GEMINI) == true);
        mgr.set_model_for (AiProvider.GEMINI, "gemini-4-flash");
        mgr.response_detail = AiResponseDetail.DETAILED;
        mgr.load ();
        assert (mgr.get_model_for (AiProvider.GEMINI) == "gemini-4-flash");
        assert (mgr.response_detail == AiResponseDetail.DETAILED);

        // Test Claude settings
        mgr.set_provider_config (AiProvider.CLAUDE, "https://api.anthropic.com/v1", "test_claude_key", "claude-3-5-sonnet-20241022");
        assert (mgr.get_api_key_for (AiProvider.CLAUDE) == "test_claude_key");
        assert (mgr.get_model_for (AiProvider.CLAUDE) == "claude-3-5-sonnet-20241022");
        assert (mgr.has_valid_key (AiProvider.CLAUDE) == true);

        // Test OpenAI settings
        mgr.set_provider_config (AiProvider.OPENAI, "https://api.openai.com/v1", "test_openai_key", "gpt-4o");
        assert (mgr.get_api_key_for (AiProvider.OPENAI) == "test_openai_key");
        assert (mgr.get_model_for (AiProvider.OPENAI) == "gpt-4o");
        assert (mgr.has_valid_key (AiProvider.OPENAI) == true);

        // Test Cursor settings
        mgr.set_provider_config (AiProvider.CURSOR, "https://api.cursor.sh/v1", "test_cursor_key", "cursor-small");
        assert (mgr.get_api_key_for (AiProvider.CURSOR) == "test_cursor_key");
        assert (mgr.get_model_for (AiProvider.CURSOR) == "cursor-small");
        assert (mgr.has_valid_key (AiProvider.CURSOR) == true);

        // Test NVIDIA NIM settings
        mgr.set_provider_config (AiProvider.NVIDIA_NIM, "https://integrate.api.nvidia.com/v1", "nvapi-test-key", "meta/llama-3.3-70b-instruct");
        assert (mgr.get_api_key_for (AiProvider.NVIDIA_NIM) == "nvapi-test-key");
        assert (mgr.get_model_for (AiProvider.NVIDIA_NIM) == "meta/llama-3.3-70b-instruct");
        assert (mgr.has_valid_key (AiProvider.NVIDIA_NIM) == true);

        // Test DeepSeek settings
        mgr.set_provider_config (AiProvider.DEEPSEEK, "https://api.deepseek.com/v1", "test_ds_key", "deepseek-reasoner");
        assert (mgr.get_api_key_for (AiProvider.DEEPSEEK) == "test_ds_key");
        assert (mgr.get_model_for (AiProvider.DEEPSEEK) == "deepseek-reasoner");

        // Test Kimi settings
        mgr.set_provider_config (AiProvider.KIMI, "https://api.moonshot.cn/v1", "test_kimi_key", "moonshot-v1-32k");
        assert (mgr.get_api_key_for (AiProvider.KIMI) == "test_kimi_key");
        assert (mgr.get_model_for (AiProvider.KIMI) == "moonshot-v1-32k");

        // Test Qwen settings
        mgr.set_provider_config (AiProvider.QWEN, "https://dashscope-intl.aliyuncs.com/compatible-mode/v1", "test_qwen_key", "qwen2.5-coder-32b-instruct");
        assert (mgr.get_api_key_for (AiProvider.QWEN) == "test_qwen_key");
        assert (mgr.get_model_for (AiProvider.QWEN) == "qwen2.5-coder-32b-instruct");

        // Local LM Studio and Ollama servers need no key
        assert (mgr.has_valid_key (AiProvider.LM_STUDIO) == true);
        assert (mgr.has_valid_key (AiProvider.OLLAMA) == true);
    }

    private static void test_deepseek_reasoning_parsing () {
        string mock_response = """
        {
            "id": "chatcmpl-test",
            "choices": [
                {
                    "index": 0,
                    "message": {
                        "role": "assistant",
                        "content": "Here is the ggplot code:\n```r\nggplot(mtcars, aes(wt, mpg)) + geom_point()\n```",
                        "reasoning_content": "The user wants an R plot using ggplot2. mtcars is a built-in dataset."
                    },
                    "finish_reason": "stop"
                }
            ]
        }
        """;

        var parser = new Json.Parser ();
        try {
            parser.load_from_data (mock_response, -1);
        } catch (GLib.Error e) {
            assert_not_reached ();
        }
        var root_obj = parser.get_root ().get_object ();
        var choices = root_obj.get_array_member ("choices");
        var first_choice = choices.get_object_element (0);
        var msg_obj = first_choice.get_object_member ("message");

        assert (msg_obj.has_member ("reasoning_content"));
        string reasoning = msg_obj.get_string_member ("reasoning_content");
        string content = msg_obj.get_string_member ("content");

        assert (reasoning.contains ("The user wants an R plot"));
        assert (content.contains ("ggplot(mtcars"));
    }

    private static void test_claude_messages_parsing () {
        string mock_claude_response = """
        {
            "id": "msg_01X9vy8u7K",
            "type": "message",
            "role": "assistant",
            "model": "claude-3-5-sonnet-20241022",
            "content": [
                {
                    "type": "thinking",
                    "thinking": "The user needs an R ggplot2 example using the iris dataset."
                },
                {
                    "type": "text",
                    "text": "```r\nlibrary(ggplot2)\nggplot(iris, aes(Sepal.Length, Sepal.Width, color = Species)) + geom_point()\n```"
                }
            ],
            "stop_reason": "end_turn"
        }
        """;

        var parser = new Json.Parser ();
        try {
            parser.load_from_data (mock_claude_response, -1);
        } catch (GLib.Error e) {
            assert_not_reached ();
        }

        var root_obj = parser.get_root ().get_object ();
        assert (root_obj.has_member ("content"));
        var content_arr = root_obj.get_array_member ("content");
        assert (content_arr.get_length () == 2);

        string text_content = "";
        string thinking_content = "";

        for (uint i = 0; i < content_arr.get_length (); i++) {
            var block = content_arr.get_object_element (i);
            string type_str = block.get_string_member ("type");
            if (type_str == "text") {
                text_content += block.get_string_member ("text");
            } else if (type_str == "thinking") {
                thinking_content += block.get_string_member ("thinking");
            }
        }

        assert (thinking_content.contains ("The user needs an R ggplot2 example"));
        assert (text_content.contains ("library(ggplot2)"));
    }

    private static void test_think_tag_extraction () {
        string raw_content = "<think>\nAnalyze user query: request for python pandas summary.\nCompute df.describe().\n</think>\nHere is the summary code:\n```python\nimport pandas as pd\ndf.describe()\n```";

        assert (raw_content.contains ("<think>") && raw_content.contains ("</think>"));
        int start_idx = raw_content.index_of ("<think>");
        int end_idx = raw_content.index_of ("</think>");
        string thought = raw_content.substring (start_idx + 7, end_idx - (start_idx + 7)).strip ();
        string ans = raw_content.substring (end_idx + 8).strip ();

        assert (thought.contains ("Analyze user query"));
        assert (ans.contains ("import pandas as pd"));
    }

    private static void test_env_var_fallback () {
        var mgr = AiConfigManager.get_default ();

        // Clear in-memory key for DeepSeek
        var ds_settings = mgr.get_settings_for (AiProvider.DEEPSEEK);
        string original_key = ds_settings.api_key;
        ds_settings.api_key = "";

        // Set env var
        GLib.Environment.set_variable ("DEEPSEEK_API_KEY", "sk-env-deepseek-12345", true);
        assert (mgr.get_api_key_for (AiProvider.DEEPSEEK) == "sk-env-deepseek-12345");
        assert (mgr.has_valid_key (AiProvider.DEEPSEEK) == true);

        // Restore
        ds_settings.api_key = original_key;
        GLib.Environment.unset_variable ("DEEPSEEK_API_KEY");
    }

    private static void test_app_theme () {
        assert (AppTheme.SYSTEM.to_string_id () == "system");
        assert (AppTheme.LIGHT.to_string_id () == "light");
        assert (AppTheme.DARK.to_string_id () == "dark");
        assert (AppTheme.EYE_FRIENDLY.to_string_id () == "eye-friendly");

        assert (AppTheme.from_string_id ("system") == AppTheme.SYSTEM);
        assert (AppTheme.from_string_id ("light") == AppTheme.LIGHT);
        assert (AppTheme.from_string_id ("dark") == AppTheme.DARK);
        assert (AppTheme.from_string_id ("eye-friendly") == AppTheme.EYE_FRIENDLY);
        assert (AppTheme.from_string_id ("sepia") == AppTheme.EYE_FRIENDLY);

        assert (AppTheme.SYSTEM.get_display_name () == "System Theme");
        assert (AppTheme.LIGHT.get_display_name () == "Light");
        assert (AppTheme.DARK.get_display_name () == "Dark");
        assert (AppTheme.EYE_FRIENDLY.get_display_name () == "Eye Friendly");

        var settings = SettingsManager.get_default ();
        settings.app_theme = AppTheme.EYE_FRIENDLY;
        assert (settings.app_theme == AppTheme.EYE_FRIENDLY);

        settings.app_theme = AppTheme.SYSTEM;
        assert (settings.app_theme == AppTheme.SYSTEM);
    }

    private static void test_gnome_accent_metadata () {
        // Test all 9 GNOME standard accent colors
        assert (GnomeAccent.BLUE.to_string_id () == "blue");
        assert (GnomeAccent.TEAL.to_string_id () == "teal");
        assert (GnomeAccent.GREEN.to_string_id () == "green");
        assert (GnomeAccent.YELLOW.to_string_id () == "yellow");
        assert (GnomeAccent.ORANGE.to_string_id () == "orange");
        assert (GnomeAccent.RED.to_string_id () == "red");
        assert (GnomeAccent.PINK.to_string_id () == "pink");
        assert (GnomeAccent.PURPLE.to_string_id () == "purple");
        assert (GnomeAccent.SLATE.to_string_id () == "slate");

        assert (GnomeAccent.from_string_id ("blue") == GnomeAccent.BLUE);
        assert (GnomeAccent.from_string_id ("teal") == GnomeAccent.TEAL);
        assert (GnomeAccent.from_string_id ("green") == GnomeAccent.GREEN);
        assert (GnomeAccent.from_string_id ("yellow") == GnomeAccent.YELLOW);
        assert (GnomeAccent.from_string_id ("orange") == GnomeAccent.ORANGE);
        assert (GnomeAccent.from_string_id ("red") == GnomeAccent.RED);
        assert (GnomeAccent.from_string_id ("pink") == GnomeAccent.PINK);
        assert (GnomeAccent.from_string_id ("purple") == GnomeAccent.PURPLE);
        assert (GnomeAccent.from_string_id ("slate") == GnomeAccent.SLATE);

        assert (GnomeAccent.BLUE.get_display_name () == "Blue");
        assert (GnomeAccent.TEAL.get_display_name () == "Teal");
        assert (GnomeAccent.GREEN.get_display_name () == "Green");
        assert (GnomeAccent.YELLOW.get_display_name () == "Yellow");
        assert (GnomeAccent.ORANGE.get_display_name () == "Orange");
        assert (GnomeAccent.RED.get_display_name () == "Red");
        assert (GnomeAccent.PINK.get_display_name () == "Pink");
        assert (GnomeAccent.PURPLE.get_display_name () == "Purple");
        assert (GnomeAccent.SLATE.get_display_name () == "Slate");

        assert (GnomeAccent.BLUE.get_hex_color () == "#3584e4");
        assert (GnomeAccent.TEAL.get_hex_color () == "#2190a4");
        assert (GnomeAccent.GREEN.get_hex_color () == "#3a944a");
        assert (GnomeAccent.YELLOW.get_hex_color () == "#c88800");
        assert (GnomeAccent.ORANGE.get_hex_color () == "#ed5b00");
        assert (GnomeAccent.RED.get_hex_color () == "#e62d42");
        assert (GnomeAccent.PINK.get_hex_color () == "#d56199");
        assert (GnomeAccent.PURPLE.get_hex_color () == "#9141ac");
        assert (GnomeAccent.SLATE.get_hex_color () == "#6f8396");

        var settings = SettingsManager.get_default ();
        settings.accent_color = GnomeAccent.PURPLE;
        assert (settings.accent_color == GnomeAccent.PURPLE);

        settings.accent_color = GnomeAccent.BLUE;
        assert (settings.accent_color == GnomeAccent.BLUE);
    }

    private static void test_distro_detection () {
        var distro = PlatformUtils.detect_linux_distro ();
        assert (distro != null);
        assert (distro.id.length > 0);
        assert (distro.name.length > 0);
        assert (distro.install_cmd.length > 0);
        assert (distro.install_cmd.contains ("llama"));
    }

    private static void test_toolchain_path_validation () {
        assert (!ToolchainManager.is_valid_base_dir_path (""));
        assert (!ToolchainManager.is_valid_base_dir_path ("relative/toolchains"));
        assert (!ToolchainManager.is_valid_base_dir_path ("/"));
        assert (ToolchainManager.is_valid_base_dir_path ("/tmp/imladris-toolchains"));
    }

    private static void test_elrond_binary_discovery () {
        // Test is_binary_runnable on nonexistent path
        assert (!Imladris.AI.ElrondEngineController.is_binary_runnable ("/nonexistent/path/to/binary"));

        // If llama-server exists, discovery should find it and it should be runnable
        bool is_host = false;
        string? found = Imladris.AI.ElrondEngineController.find_llama_server_binary (ElrondBackend.VULKAN, out is_host);
        if (found != null) {
            assert (Imladris.AI.ElrondEngineController.is_binary_runnable (found, is_host));
        }

        // Test ElrondMode enum serialization and parsing
        assert (ElrondMode.AUTO_DETECT.to_string_id () == "auto");
        assert (ElrondMode.OLLAMA.to_string_id () == "ollama");
        assert (ElrondMode.LM_STUDIO.to_string_id () == "lm_studio");
        assert (ElrondMode.CHERRY_STUDIO.to_string_id () == "cherry_studio");
        assert (ElrondMode.ANTIGRAVITY.to_string_id () == "antigravity");
        assert (ElrondMode.CUSTOM.to_string_id () == "custom");

        assert (ElrondMode.from_string_id ("auto") == ElrondMode.AUTO_DETECT);
        assert (ElrondMode.from_string_id ("ollama") == ElrondMode.OLLAMA);
        assert (ElrondMode.from_string_id ("lm_studio") == ElrondMode.LM_STUDIO);
        assert (ElrondMode.from_string_id ("cherry_studio") == ElrondMode.CHERRY_STUDIO);
        assert (ElrondMode.from_string_id ("cherry") == ElrondMode.CHERRY_STUDIO);
        assert (ElrondMode.from_string_id ("antigravity") == ElrondMode.ANTIGRAVITY);
        assert (ElrondMode.from_string_id ("agy") == ElrondMode.ANTIGRAVITY);
        assert (ElrondMode.from_string_id ("custom") == ElrondMode.CUSTOM);
        assert (ElrondMode.from_string_id ("unknown") == ElrondMode.AUTO_DETECT);

        // Test Antigravity CLI binary resolution
        string? agy_bin = Imladris.AI.ElrondEngineController.find_agy_binary ();
        // If agy is installed on the testing host, it should resolve to a valid path
        if (agy_bin != null) {
            assert (agy_bin.length > 0);
        }
    }

    private static void test_side_panel_position () {
        // 1. SidePanelPosition enum tests
        assert (SidePanelPosition.RIGHT.to_string_id () == "right");
        assert (SidePanelPosition.LEFT.to_string_id () == "left");
        assert (SidePanelPosition.from_string_id ("right") == SidePanelPosition.RIGHT);
        assert (SidePanelPosition.from_string_id ("left") == SidePanelPosition.LEFT);
        assert (SidePanelPosition.from_string_id ("invalid") == SidePanelPosition.RIGHT);
        assert (SidePanelPosition.RIGHT.get_display_name () == "Right");
        assert (SidePanelPosition.LEFT.get_display_name () == "Left");

        // 2. SettingsManager chat_panel_position mutability
        var settings = SettingsManager.get_default ();
        var orig_pos = settings.chat_panel_position;

        settings.chat_panel_position = SidePanelPosition.LEFT;
        assert (settings.chat_panel_position == SidePanelPosition.LEFT);

        settings.chat_panel_position = SidePanelPosition.RIGHT;
        assert (settings.chat_panel_position == SidePanelPosition.RIGHT);

        // Restore original
        settings.chat_panel_position = orig_pos;
    }

    private static void test_free_and_copilot_providers () {
        assert (AiProvider.GROQ.to_string_id () == "groq");
        assert (AiProvider.from_string_id ("groq") == AiProvider.GROQ);
        assert (AiProvider.GROQ.is_free_tier () == true);
        assert (AiProvider.GROQ.requires_api_key () == true);
        assert (AiProvider.GROQ.get_default_endpoint ().contains ("groq.com"));

        assert (AiProvider.CEREBRAS.to_string_id () == "cerebras");
        assert (AiProvider.from_string_id ("cerebras") == AiProvider.CEREBRAS);
        assert (AiProvider.CEREBRAS.is_free_tier () == true);

        assert (AiProvider.OPENROUTER_FREE.to_string_id () == "openrouter_free");
        assert (AiProvider.from_string_id ("openrouter_free") == AiProvider.OPENROUTER_FREE);
        assert (AiProvider.OPENROUTER_FREE.is_free_tier () == true);
        assert (AiProvider.OPENROUTER_FREE.get_default_model ().contains (":free"));

        assert (AiProvider.GITHUB_MODELS.to_string_id () == "github_models");
        assert (AiProvider.from_string_id ("github_models") == AiProvider.GITHUB_MODELS);
        assert (AiProvider.GITHUB_MODELS.is_free_tier () == true);

        assert (AiProvider.FREELMAPI_LOCAL.to_string_id () == "freellmapi_local");
        assert (AiProvider.from_string_id ("freellmapi_local") == AiProvider.FREELMAPI_LOCAL);
        assert (AiProvider.FREELMAPI_LOCAL.is_free_tier () == true);
        assert (AiProvider.FREELMAPI_LOCAL.requires_api_key () == false);

        assert (AiProvider.GITHUB_COPILOT.to_string_id () == "github_copilot");
        assert (AiProvider.from_string_id ("github_copilot") == AiProvider.GITHUB_COPILOT);
        assert (AiProvider.GITHUB_COPILOT.is_free_tier () == false);
        assert (AiProvider.GITHUB_COPILOT.requires_api_key () == false);
        assert (AiProvider.GITHUB_COPILOT.get_default_endpoint ().contains ("githubcopilot.com"));

        var cfg = AiConfigManager.get_default ();
        var groq_settings = cfg.get_settings_for (AiProvider.GROQ);
        string orig_groq_key = groq_settings.api_key;
        groq_settings.api_key = "gsk_test_dummy_key";

        var candidates = cfg.get_free_fallback_candidates (AiProvider.CLAUDE);
        assert (candidates.contains (AiProvider.GROQ));
        assert (candidates.contains (AiProvider.FREELMAPI_LOCAL));
        assert (!candidates.contains (AiProvider.CLAUDE));

        var groq_excluded = cfg.get_free_fallback_candidates (AiProvider.GROQ);
        assert (!groq_excluded.contains (AiProvider.GROQ));

        groq_settings.api_key = orig_groq_key;
    }

    private static void test_failover_error_classification () {
        assert (AiClient.is_failover_eligible_error (new GLib.IOError.FAILED ("HTTP 429 Too Many Requests")) == true);
        assert (AiClient.is_failover_eligible_error (new GLib.IOError.FAILED ("Too Many Requests")) == true);
        assert (AiClient.is_failover_eligible_error (new GLib.IOError.FAILED ("HTTP 402 Payment Required: quota exceeded")) == true);
        assert (AiClient.is_failover_eligible_error (new GLib.IOError.FAILED ("rate limit reached for model")) == true);
        assert (AiClient.is_failover_eligible_error (new GLib.IOError.FAILED ("HTTP 503 Service Unavailable")) == false);
        assert (AiClient.is_failover_eligible_error (new GLib.IOError.FAILED ("HTTP 401 Invalid API key")) == false);
        assert (AiClient.is_failover_eligible_error (new GLib.IOError.FAILED ("HTTP 404 Model not found")) == false);
    }

    private static void test_copilot_json_parsing () {
        string dc_json = "{\"device_code\":\"dc_abc\",\"user_code\":\"ABCD-1234\",\"verification_uri\":\"https://github.com/login/device\",\"expires_in\":900,\"interval\":5}";
        var dc = Imladris.AI.CopilotAuthService.parse_device_code_json (dc_json);
        assert (dc.device_code == "dc_abc");
        assert (dc.user_code == "ABCD-1234");
        assert (dc.verification_uri == "https://github.com/login/device");
        assert (dc.expires_in == 900);
        assert (dc.interval == 5);

        string tok_json = "{\"token\":\"tid=123;exp=9999\",\"expires_at\":1893456000}";
        string? session_tok = null;
        int64 exp_at = 0;
        bool ok = Imladris.AI.CopilotAuthService.parse_copilot_token_json (tok_json, out session_tok, out exp_at);
        assert (ok == true);
        assert (session_tok == "tid=123;exp=9999");
        assert (exp_at == 1893456000);
    }

    private static void test_chunk_edit_preserving_options () {
        string doc = "# Title\n\n```{r}\n#| label: fig-cars\n#| echo: false\nplot(cars)\n```\n\nEnd.";
        // Line 5 is inside the chunk ("plot(cars)")
        string? updated = Imladris.Editor.AiBufferEditHelper.replace_active_chunk_preserving_options (
            doc, 5, "ggplot(cars, aes(speed, dist)) + geom_point()"
        );
        assert (updated != null);
        assert (updated.contains ("#| label: fig-cars"));
        assert (updated.contains ("#| echo: false"));
        assert (updated.contains ("ggplot(cars, aes(speed, dist)) + geom_point()"));
        assert (!updated.contains ("plot(cars)"));

        // Line 0 ("# Title") is outside any chunk
        string? outside = Imladris.Editor.AiBufferEditHelper.replace_active_chunk_preserving_options (
            doc, 0, "x <- 1"
        );
        assert (outside == null);
    }

    private static void test_elrond_intent_routing_and_history () {
        assert (Imladris.AI.ElrondEngineController.classify_intent_fast ("Balance \\ce{H2 + O2 -> H2O}") == Imladris.AI.ElrondIntent.MATH_CHEM);
        assert (Imladris.AI.ElrondEngineController.classify_intent_fast ("Find BibTeX for doi:10.1038/s41586-020-2649-2") == Imladris.AI.ElrondIntent.CITATION_LOOKUP);
        assert (Imladris.AI.ElrondEngineController.classify_intent_fast ("Fix this ggplot2 dataframe plot") == Imladris.AI.ElrondIntent.CODE_EDIT);
        assert (Imladris.AI.ElrondEngineController.classify_intent_fast ("Summarize the key takeaways") == Imladris.AI.ElrondIntent.GENERAL_CHAT);

        var turn = new Imladris.AI.ElrondChatTurn ("user", "hello");
        assert (turn.role == "user");
        assert (turn.content == "hello");
    }

    private static void test_airgapped_policy_and_phi_guard () {
        // 1. Localhost URL validation (rejects userinfo bypasses & remote hosts)
        assert (Imladris.Core.SettingsManager.is_local_url ("http://127.0.0.1:8080/v1") == true);
        assert (Imladris.Core.SettingsManager.is_local_url ("http://localhost:11434/v1") == true);
        assert (Imladris.Core.SettingsManager.is_local_url ("http://localhost@evil.com/v1") == false);
        assert (Imladris.Core.SettingsManager.is_local_url ("https://api.openai.com/v1") == false);

        // 2. Enterprise policy.json lock enforcement via IMLADRIS_POLICY_FILE
        string policy_path = GLib.Path.build_filename (GLib.Environment.get_user_config_dir (), "imladris-test-policy.json");
        GLib.DirUtils.create_with_parents (GLib.Environment.get_user_config_dir (), 0700);
        try {
            GLib.FileUtils.set_contents (policy_path, "{\"airgapped_mode\":true,\"phi_data_lock\":true}");
            GLib.Environment.set_variable ("IMLADRIS_POLICY_FILE", policy_path, true);
            var settings = Imladris.Core.SettingsManager.get_default ();
            settings.reload_policy ();
            assert (settings.airgapped_mode == true);
            assert (settings.airgapped_policy_locked == true);
            assert (settings.phi_data_lock == true);

            // Attempt to disable must be ignored when policy-locked
            settings.airgapped_mode = false;
            assert (settings.airgapped_mode == true);

            // Cloud provider egress must be blocked
            bool blocked = false;
            try {
                Imladris.AiClient.validate_provider_egress (Imladris.Core.AiProvider.OPENAI, "https://api.openai.com/v1");
            } catch (GLib.Error e) {
                blocked = true;
            }
            assert (blocked == true);

            // Localhost Ollama must still be allowed
            try {
                Imladris.AiClient.validate_provider_egress (Imladris.Core.AiProvider.OLLAMA, "http://127.0.0.1:11434/v1");
            } catch (GLib.Error e) {
                assert_not_reached ();
            }

            // PHI/PII redaction preserves DOIs while redacting SSNs/emails/MRNs/EU IDs
            string raw = "Patient MRN: P99123 SSN 123-45-6789 email alice@hospital.org IBAN DE89370400440532013000 region NUTS:BE251 doi:10.1038/s41586-020-2649-2";
            string clean = Imladris.AiClient.redact_phi_pii (raw);
            assert (!clean.contains ("123-45-6789"));
            assert (!clean.contains ("alice@hospital.org"));
            assert (!clean.contains ("P99123"));
            assert (!clean.contains ("DE89370400440532013000"));
            assert (!clean.contains ("BE251"));
            assert (clean.contains ("10.1038/s41586-020-2649-2"));

            // ProviderLocality classification
            assert (Imladris.AiClient.get_provider_locality (Imladris.Core.AiProvider.OLLAMA, "http://127.0.0.1:11434/v1") == Imladris.ProviderLocality.LOCAL_LOOPBACK);
            assert (Imladris.AiClient.get_provider_locality (Imladris.Core.AiProvider.FREELMAPI_LOCAL, "http://127.0.0.1:8000/v1") == Imladris.ProviderLocality.LOCAL_LOOPBACK);
            assert (Imladris.AiClient.get_provider_locality (Imladris.Core.AiProvider.ANTIGRAVITY, "local://agy") == Imladris.ProviderLocality.CLOUD_EXTERNAL);
        } catch (GLib.Error e) {
            error ("Policy test failed: %s", e.message);
        } finally {
            GLib.FileUtils.remove (policy_path);
            GLib.Environment.unset_variable ("IMLADRIS_POLICY_FILE");
            Imladris.Core.SettingsManager.get_default ().reload_policy ();
        }

        // 3. LocalModelManager lfm25-1.2b naming fix
        var catalog = Imladris.AI.LocalModelManager.get_catalog ();
        assert (catalog.size == 11);
        assert (catalog[0].id == "elrond-mini-test-llm");
        assert (catalog[0].fits_2gb_profile);
        assert (catalog[10].id == "lfm25-1.2b");
    }

    private static void test_elrond_hardware_auto_optimizer () {
        // 1. Settings & ElrondComputeMode defaults
        var settings = SettingsManager.get_default ();
        assert (settings.elrond_auto_optimize == true);
        assert (settings.elrond_compute_mode == ElrondComputeMode.AUTO);
        assert (ElrondComputeMode.AUTO.to_string_id () == "auto");
        assert (ElrondComputeMode.VULKAN.to_string_id () == "vulkan");
        assert (ElrondComputeMode.CPU.to_string_id () == "cpu");
        assert (ElrondComputeMode.from_string_id ("vulkan") == ElrondComputeMode.VULKAN);
        assert (ElrondComputeMode.from_string_id ("cpu") == ElrondComputeMode.CPU);
        assert (ElrondComputeMode.from_string_id ("unknown") == ElrondComputeMode.AUTO);

        // 2. Hybrid laptop (Intel UHD + NVIDIA RTX) -> selects NVIDIA RTX (Tier 1)
        string hybrid_out = """Available devices:
  Vulkan0: Intel(R) UHD Graphics (TGL GT1) (15800 MiB, 15800 MiB free)
  Vulkan1: NVIDIA GeForce RTX 4070 Laptop GPU (8188 MiB, 7800 MiB free)
  Vulkan2: llvmpipe (LLVM 19.1.0, 256 bits) (32000 MiB, 32000 MiB free)
""";
        var hybrid_probe = Imladris.AI.ElrondHardwareProbe.probe_from_output (hybrid_out, 32768, 8);
        assert (hybrid_probe.selected_device != null);
        assert (hybrid_probe.selected_device.device_id == "Vulkan1");
        assert (hybrid_probe.effective_tier == Imladris.AI.ElrondHardwareTier.TIER_1_NVIDIA_DGPU);
        assert (hybrid_probe.format_profile_badge ().has_prefix ("Auto-Optimized: NVIDIA GeForce RTX 4070 Laptop GPU"));

        string[] hybrid_args = Imladris.AI.ElrondOptimizer.build_optimized_argv (
            "llama-server", "/tmp/model.gguf", null, hybrid_probe
        );
        assert (contains_pair (hybrid_args, "-dev", "Vulkan1"));
        assert (contains_pair (hybrid_args, "-ngl", "auto"));
        assert (contains_pair (hybrid_args, "--fit", "on"));
        assert (contains_pair (hybrid_args, "--fit-target", "256"));
        assert (contains_pair (hybrid_args, "--flash-attn", "on"));
        assert (contains_pair (hybrid_args, "-ctk", "q8_0"));
        assert (contains_pair (hybrid_args, "-ctv", "q8_0"));
        assert (contains_pair (hybrid_args, "-b", "512"));
        assert (contains_pair (hybrid_args, "-ub", "512"));
        assert (contains_pair (hybrid_args, "-t", "4"));

        // 3. Intel Iris Xe only -> selects Tier 4 profile
        string iris_out = """Available devices:
  Vulkan0: Intel(R) Iris(R) Xe Graphics (TGL GT2) (8192 MiB, 7900 MiB free)
""";
        var iris_probe = Imladris.AI.ElrondHardwareProbe.probe_from_output (iris_out, 16384, 8);
        assert (iris_probe.selected_device != null);
        assert (iris_probe.selected_device.device_id == "Vulkan0");
        assert (iris_probe.effective_tier == Imladris.AI.ElrondHardwareTier.TIER_4_MODERN_IGPU);

        string[] iris_args = Imladris.AI.ElrondOptimizer.build_optimized_argv (
            "llama-server", "/tmp/model.gguf", null, iris_probe
        );
        assert (contains_pair (iris_args, "-dev", "Vulkan0"));
        assert (contains_pair (iris_args, "--fit-target", "1024"));
        assert (contains_pair (iris_args, "-b", "256"));
        assert (contains_pair (iris_args, "-ub", "128"));
        assert (contains_pair (iris_args, "-ctk", "q8_0"));
        assert (contains_pair (iris_args, "-t", "4"));

        // 4. Intel HD 630 only -> selects CPU fallback
        string hd630_out = """Available devices:
  Vulkan0: Intel(R) HD Graphics 630 (KBL GT2) (4096 MiB, 3800 MiB free)
""";
        var hd630_probe = Imladris.AI.ElrondHardwareProbe.probe_from_output (hd630_out, 16384, 8);
        assert (hd630_probe.selected_device == null);
        assert (hd630_probe.effective_tier == Imladris.AI.ElrondHardwareTier.TIER_5_LEGACY_OR_CPU);

        string[] hd630_args = Imladris.AI.ElrondOptimizer.build_optimized_argv (
            "llama-server", "/tmp/model.gguf", null, hd630_probe
        );
        assert (!contains_value (hd630_args, "-dev"));
        assert (contains_pair (hd630_args, "-ngl", "0"));
        assert (contains_pair (hd630_args, "-b", "256"));
        assert (contains_pair (hd630_args, "-t", "7"));

        // 5. AMD RX 7800 XT + Radeon 610M -> selects RX 7800 XT (Tier 2)
        string amd_out = """Available devices:
  Vulkan0: AMD Radeon 610M (RADV RAPHAEL_MENDOCINO) (2048 MiB, 1800 MiB free)
  Vulkan1: AMD Radeon RX 7800 XT (RADV NAVI32) (16368 MiB, 16000 MiB free)
""";
        var amd_probe = Imladris.AI.ElrondHardwareProbe.probe_from_output (amd_out, 32768, 8);
        assert (amd_probe.selected_device != null);
        assert (amd_probe.selected_device.device_id == "Vulkan1");
        assert (amd_probe.effective_tier == Imladris.AI.ElrondHardwareTier.TIER_2_AMD_DGPU);

        string[] amd_args = Imladris.AI.ElrondOptimizer.build_optimized_argv (
            "llama-server", "/tmp/model.gguf", null, amd_probe
        );
        assert (contains_pair (amd_args, "-dev", "Vulkan1"));
        assert (contains_pair (amd_args, "--fit-target", "256"));
        assert (!contains_value (amd_args, "-ctk"));

        // 6. Intel Arc A770 -> Tier 3 profile
        string arc_out = """Available devices:
  Vulkan0: Intel(R) Arc(TM) A770 Graphics (16256 MiB, 15900 MiB free)
""";
        var arc_probe = Imladris.AI.ElrondHardwareProbe.probe_from_output (arc_out, 32768, 8);
        assert (arc_probe.selected_device != null);
        assert (arc_probe.effective_tier == Imladris.AI.ElrondHardwareTier.TIER_3_INTEL_ARC_DGPU);
        string[] arc_args = Imladris.AI.ElrondOptimizer.build_optimized_argv (
            "llama-server", "/tmp/model.gguf", null, arc_probe
        );
        assert (contains_pair (arc_args, "--fit-target", "512"));
        assert (contains_pair (arc_args, "-b", "512"));
        assert (contains_pair (arc_args, "-ub", "256"));
        assert (contains_pair (arc_args, "-ctk", "q8_0"));

        // 7. Manual CPU override & crash recovery CPU fallback
        string[] cpu_override_args = Imladris.AI.ElrondOptimizer.build_optimized_argv (
            "llama-server", "/tmp/model.gguf", null, hybrid_probe, false, ElrondComputeMode.CPU
        );
        assert (!contains_value (cpu_override_args, "-dev"));
        assert (contains_pair (cpu_override_args, "-ngl", "0"));

        assert (Imladris.AI.ElrondOptimizer.is_vulkan_failure_stderr (
            "ggml_vulkan: failed to allocate memory (VK_ERROR_OUT_OF_DEVICE_MEMORY)"
        ) == true);
    }

    private static void test_flatpak_host_bridge_and_router () {
        // 1. HostBridge command wrapping (Flatpak mode)
        string[] wrapped = HostBridge.wrap_command (
            { "Rscript", "-e", "getwd()" },
            "/home/user/project",
            { "RETICULATE_PYTHON=/home/user/project/.venv/bin/python" },
            true
        );
        assert (wrapped[0] == "flatpak-spawn");
        assert (contains_value (wrapped, "--host"));
        assert (contains_value (wrapped, "--watch-bus"));
        assert (contains_value (wrapped, "--directory=/home/user/project"));
        assert (contains_value (wrapped, "--env=RETICULATE_PYTHON=/home/user/project/.venv/bin/python"));
        assert (contains_value (wrapped, "--"));
        assert (wrapped[wrapped.length - 3] == "Rscript");

        // 2. EnvDiscovery single-shot JSON parsing (including multi-version rig R selection)
        string mock_json = """{
            "workspace": "/home/user/proj",
            "project": {"venv": "/home/user/proj/.venv", "renv": true, "pyproject": true, "uv_lock": true, "pixi": false},
            "uv": {"bin": "/home/user/.local/bin/uv"},
            "conda_bin": "/usr/bin/conda",
            "conda": ["/home/user/.conda/envs/bio"],
            "quarto": {"bin": "/usr/local/bin/quarto", "version": "1.6.40"},
            "python": {"bin": "/usr/bin/python3"},
            "r": [
                {"path": "/opt/R/4.4.3/bin/Rscript", "version": "4.4.3"},
                {"path": "/opt/R/4.5.0/bin/Rscript", "version": "4.5.0"}
            ]
        }""";
        var probe = EnvDiscovery.parse_probe_json (mock_json, "/home/user/proj");
        assert (probe.has_renv == true);
        assert (probe.has_uv_lock == true);
        assert (probe.latest_r_version == "4.5.0");
        assert (probe.latest_r_path == "/opt/R/4.5.0/bin/Rscript");
        assert (probe.quarto_path == "/usr/local/bin/quarto");

        // 3. ExecutionRouter: uv project, Conda, venv, Host R/renv, Quarto
        string[] py_env;
        string[] uv_cmd = ExecutionRouter.build_python_command (probe, { "-c", "import os; print(os.getcwd())" }, "/home/user/proj", null, out py_env);
        assert (uv_cmd[0] == "/home/user/.local/bin/uv");
        assert (contains_pair (uv_cmd, "--project", "/home/user/proj"));

        var conda_env = new DiscoveredEnv (DiscoveredEnvKind.CONDA_MAMBA, "bio", "/home/user/.conda/envs/bio");
        string[] conda_cmd = ExecutionRouter.build_python_command (probe, { "script.py" }, "/home/user/proj", conda_env, out py_env);
        assert (conda_cmd[0] == "/usr/bin/conda");
        assert (contains_value (conda_cmd, "run"));
        assert (contains_value (conda_cmd, "--no-capture-output"));
        assert (contains_pair (conda_cmd, "-p", "/home/user/.conda/envs/bio"));

        var venv_env = new DiscoveredEnv (DiscoveredEnvKind.VENV, "Project .venv", "/home/user/proj/.venv");
        string[] venv_cmd = ExecutionRouter.build_python_command (probe, { "script.py" }, "/home/user/proj", venv_env, out py_env);
        assert (venv_cmd[0] == "/home/user/proj/.venv/bin/python");

        string[] r_env;
        string[] r_cmd = ExecutionRouter.build_r_command (probe, { "-e", "getwd()" }, "/home/user/proj", null, false, out r_env);
        assert (r_cmd[0] == "/opt/R/4.5.0/bin/Rscript");

        string[] q_env;
        string[] q_cmd = ExecutionRouter.build_quarto_command (probe, { "render", "report.qmd" }, "/home/user/proj", venv_env, out q_env);
        assert (q_cmd[0] == "/usr/local/bin/quarto");
        assert (contains_value (q_env, "QUARTO_PYTHON=/home/user/proj/.venv/bin/python"));
        assert (contains_value (q_env, "QUARTO_R=/opt/R/4.5.0/bin/R"));

        // 4. KernelOption & unpinned latest r-base
        assert (KernelOption.QUARTO.to_string_id () == "quarto");
        assert (KernelOption.R.to_string_id () == "r");
        assert (KernelOption.PYTHON.to_string_id () == "python");
        assert (KernelOption.from_string_id ("quarto") == KernelOption.QUARTO);

        var r_pkgs = new GLib.GenericArray<string> ();
        ToolchainManager.append_packages_for_component (r_pkgs, ToolchainComponent.R);
        assert (r_pkgs[0] == "r-base");
    }
}
