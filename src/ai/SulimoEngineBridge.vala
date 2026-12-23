// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;

namespace Imladris {
    /**
     * Lightweight stub retained for API compatibility after removing the bundled
     * in-process Sulimo C/Vulkan engine. Use OpenAI-compatible cloud APIs or local
     * HTTP servers (LM Studio, llama.cpp, Unsloth, Strata, Ollama) instead.
     */
    public class SulimoEngineBridge : GLib.Object {
        public bool is_loaded { get; private set; default = false; }
        public string loaded_model_name { get; private set; default = ""; }
        public string loaded_model_path { get; private set; default = ""; }
        public string hardware_summary { get; private set; default = "External API / Local HTTP Server mode"; }
        public int last_tps { get; private set; default = 0; }

        public delegate void TokenCallback (string token);

        public static string? discover_elrond_mini_path (string? override_path = null) {
            return null;
        }

        public async bool probe_and_load_async (string model_path, Cancellable? cancellable = null) throws GLib.Error {
            is_loaded = false;
            throw new GLib.IOError.NOT_SUPPORTED (
                "In-process local inference has been removed to keep Imladris lightweight. " +
                "Connect an OpenAI-compatible API key or a local server (LM Studio, llama.cpp, Unsloth, Strata, Ollama)."
            );
        }

        public async string generate_stream_async (
            string system_prompt,
            string user_prompt,
            int max_tokens = 256,
            TokenCallback? on_token = null,
            Cancellable? cancellable = null
        ) throws GLib.Error {
            throw new GLib.IOError.NOT_CONNECTED (
                "In-process local engine is disabled. Configure an OpenAI-compatible API or local server."
            );
        }

        public void unload () {
            is_loaded = false;
            loaded_model_name = "";
            loaded_model_path = "";
        }
    }
}
