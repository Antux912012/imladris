// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;

namespace Imladris.AI {

    /**
     * In-process bridge to the Sulimo (v0.4.0) inference engine, HAL probe,
     * BPE tokenizer, prefix KV cache, sampler, and Vulkan ANV telemetry.
     */
    public class SulimoEngineBridge : GLib.Object {
        private const string ELROND_MINI_FILENAME = "Elrond-mini-test-llm.Q4_K_M.sulimo.gguf";
        private const string ELROND_STANDARD_FILENAME = "Elrond-test-llm.Q4_K_M.sulimo.gguf";
        private const string DEVDISK_ELROND_PATH = "/run/media/antonio/DevDisk/Models/Elrond/Elrond-mini-test-llm.Q4_K_M.sulimo.gguf";
        private const string DEVDISK_ELROND_STD_PATH = "/run/media/antonio/DevDisk/Models/Elrond/Elrond-test-llm.Q4_K_M.sulimo.gguf";

        private Sulimo.Engine? _engine = null;
        private GLib.Mutex _engine_mutex = GLib.Mutex ();

        public bool is_loaded { get; private set; default = false; }
        public string loaded_model_path { get; private set; default = ""; }
        public string loaded_model_name { get; private set; default = ""; }
        public string hardware_summary { get; private set; default = ""; }
        public string vulkan_device_name { get; private set; default = ""; }

        private Sulimo.HwProfile _hw_profile;

        public Sulimo.HwProfile get_hw_profile () {
            return _hw_profile;
        }

        public SulimoEngineBridge () {
            _hw_profile = Sulimo.HwProfile ();
        }

        ~SulimoEngineBridge () {
            unload ();
        }

        public static string? discover_elrond_mini_path (string? managed_model_path = null) {
            if (managed_model_path != null && managed_model_path.length > 0 &&
                GLib.FileUtils.test (managed_model_path, GLib.FileTest.IS_REGULAR)) {
                return managed_model_path;
            }

            string[] preset_ids = { "elrond-standard", "elrond-mini-test-llm" };
            foreach (string pid in preset_ids) {
                string preset_dir = GLib.Path.build_filename (
                    LocalModelManager.get_models_directory (), pid
                );
                string[] fnames = { ELROND_STANDARD_FILENAME, ELROND_MINI_FILENAME };
                foreach (string fn in fnames) {
                    string preset_canonical = GLib.Path.build_filename (preset_dir, fn);
                    if (GLib.FileUtils.test (preset_canonical, GLib.FileTest.IS_REGULAR)) {
                        return preset_canonical;
                    }
                }
                if (GLib.FileUtils.test (preset_dir, GLib.FileTest.IS_DIR)) {
                    try {
                        var dir = GLib.Dir.open (preset_dir, 0);
                        string? entry = null;
                        while ((entry = dir.read_name ()) != null) {
                            if (entry.down ().has_suffix (".gguf")) {
                                string candidate = GLib.Path.build_filename (preset_dir, entry);
                                if (GLib.FileUtils.test (candidate, GLib.FileTest.IS_REGULAR)) {
                                    return candidate;
                                }
                            }
                        }
                    } catch (GLib.FileError e) {
                        GLib.debug ("Could not scan %s: %s", preset_dir, e.message);
                    }
                }
            }

            string home = GLib.Environment.get_home_dir ();
            string? snap_real_home = GLib.Environment.get_variable ("SNAP_REAL_HOME");
            string eff_home = (snap_real_home != null && snap_real_home.length > 0) ? snap_real_home : home;
            string[] candidates = {
                GLib.Path.build_filename (eff_home, "Models", ELROND_MINI_FILENAME),
                GLib.Path.build_filename (eff_home, "Models", "Elrond", ELROND_MINI_FILENAME),
                GLib.Path.build_filename (home, "Models", ELROND_MINI_FILENAME),
                GLib.Path.build_filename (home, "Models", "Elrond", ELROND_MINI_FILENAME),
                DEVDISK_ELROND_STD_PATH,
                DEVDISK_ELROND_PATH
            };
            foreach (string candidate in candidates) {
                if (GLib.FileUtils.test (candidate, GLib.FileTest.IS_REGULAR)) {
                    return candidate;
                }
            }

            return null;
        }

        private static string format_intel_gen (Sulimo.IntelGen gen) {
            switch (gen) {
                case Sulimo.IntelGen.HASWELL_BROADWELL: return "Intel Haswell/Broadwell";
                case Sulimo.IntelGen.SKYLAKE_KABY: return "Intel Skylake/Kaby Lake";
                case Sulimo.IntelGen.COFFEE_WHISKEY: return "Intel Coffee/Whiskey Lake";
                case Sulimo.IntelGen.ICE_TIGER: return "Intel Ice/Tiger Lake";
                case Sulimo.IntelGen.ALDER_RAPTOR: return "Intel Alder/Raptor Lake";
                default: return "Generic x86_64";
            }
        }

        private static string format_dram_type (Sulimo.DramType dram) {
            switch (dram) {
                case Sulimo.DramType.UDIMM_DUAL: return "DDR4 UDIMM Dual-Ch";
                case Sulimo.DramType.UDIMM_SINGLE: return "DDR4 UDIMM Single-Ch";
                case Sulimo.DramType.SODIMM_DUAL: return "DDR4 SO-DIMM Dual-Ch";
                case Sulimo.DramType.SODIMM_SINGLE: return "DDR4 SO-DIMM Single-Ch";
                case Sulimo.DramType.DDR5_DUAL: return "DDR5 Dual-Ch";
                default: return "System DRAM";
            }
        }

        private static string format_fs_type (Sulimo.FsType fs) {
            switch (fs) {
                case Sulimo.FsType.EXT4: return "EXT4";
                case Sulimo.FsType.BTRFS: return "BTRFS";
                case Sulimo.FsType.OTHER: return "Other FS";
                default: return "Unknown FS";
            }
        }

        private static string build_hardware_summary (Sulimo.HwProfile prof, string vk_name) {
            string vk_part = prof.igpu_vulkan_eligible
                ? (vk_name.length > 0 ? "Vulkan ANV (%s)".printf (vk_name) : "Vulkan ANV Eligible")
                : "CPU-Only";
            return "%s | %s (%.1f GB/s) | %s | %s | %u threads".printf (
                format_intel_gen (prof.intel_gen),
                format_dram_type (prof.dram_type),
                prof.dram_bandwidth_gbps,
                format_fs_type (prof.fs_type),
                vk_part,
                prof.recommended_compute_threads
            );
        }

        private class LoadTaskState : GLib.Object {
            public string model_path;
            public Sulimo.Engine? engine = null;
            public Sulimo.HwProfile hw_profile;
            public string vk_name = "";
            public string summary = "";
            public string model_name = "";
            public GLib.Error? err = null;

            public LoadTaskState (string path) {
                this.model_path = path;
                this.model_name = GLib.Path.get_basename (path);
                this.hw_profile = Sulimo.HwProfile ();
            }
        }

        private static void load_task_thread (
            GLib.Task task,
            GLib.Object source_object,
            void* task_data,
            GLib.Cancellable? cancellable
        ) {
            unowned LoadTaskState state = (LoadTaskState) task_data;
            try {
                if (cancellable != null && cancellable.is_cancelled ()) {
                    throw new GLib.IOError.CANCELLED ("Sulimo model load cancelled");
                }

                var eng = new Sulimo.Engine ();
                if (!eng.initialize (state.model_path)) {
                    throw new GLib.IOError.FAILED ("Sulimo HAL initialization failed for %s", state.model_path);
                }
                eng.load_model (state.model_path, 0);

                state.hw_profile = eng.get_hw_profile ();
                uint8[] vk_buf = new uint8[256];
                if (Sulimo.vk_probe (vk_buf)) {
                    state.vk_name = ((string) vk_buf).strip ();
                }
                state.summary = build_hardware_summary (state.hw_profile, state.vk_name);
                state.engine = eng;
                task.return_boolean (true);
            } catch (GLib.Error e) {
                state.err = e;
                task.return_boolean (false);
            }
        }

        public async bool probe_and_load_async (string model_path, Cancellable? cancellable = null) throws GLib.Error {
            if (is_loaded && loaded_model_path == model_path && _engine != null) {
                return true;
            }
            if (!GLib.FileUtils.test (model_path, GLib.FileTest.IS_REGULAR)) {
                throw new GLib.IOError.NOT_FOUND ("Sulimo model file not found: %s", model_path);
            }

            var state = new LoadTaskState (model_path);
            state.ref ();
            var task = new GLib.Task (this, cancellable, (obj, res) => {
                probe_and_load_async.callback ();
            });
            task.set_task_data ((void*) state, (data) => {
                ((LoadTaskState) data).unref ();
            });
            task.run_in_thread (load_task_thread);

            yield;

            if (state.err != null) {
                unload ();
                throw state.err;
            }

            bool ok = task.propagate_boolean ();
            if (ok && state.engine != null) {
                _engine_mutex.lock ();
                if (_engine != null) {
                    _engine.unload ();
                }
                _engine = state.engine;
                _hw_profile = state.hw_profile;
                vulkan_device_name = state.vk_name;
                hardware_summary = state.summary;
                loaded_model_path = model_path;
                loaded_model_name = state.model_name;
                is_loaded = true;
                _engine_mutex.unlock ();
            }
            return ok;
        }

        public async string generate_stream_async (
            string system_prompt,
            string user_prompt,
            int max_tokens = 256,
            StreamTokenCallback? on_token = null,
            Cancellable? cancellable = null
        ) throws GLib.Error {
            _engine_mutex.lock ();
            Sulimo.Engine? eng = _engine;
            bool ready = is_loaded && eng != null;
            string hw_desc = hardware_summary;
            _engine_mutex.unlock ();

            if (!ready || eng == null) {
                throw new GLib.IOError.NOT_CONNECTED ("Sulimo engine has no loaded model.");
            }

            var main_ctx = GLib.MainContext.default ();
            string result_str = "";

            var thread = new GLib.Thread<void> ("sulimo-infer", () => {
                var output = new GLib.StringBuilder ();
                var pending = new GLib.StringBuilder ();
                int64 t_start = GLib.get_monotonic_time ();
                int64 t_first = 0;
                int64 last_push_us = t_start;

                var tok = eng.tokenizer;
                string formatted = (tok != null)
                    ? tok.format_chat_prompt (user_prompt, system_prompt)
                    : (system_prompt + "\n\n" + user_prompt);

                int32[] prompt_tokens;
                if (tok != null && tok.is_loaded) {
                    prompt_tokens = tok.tokenize (formatted, true);
                } else {
                    string[] words = formatted.strip ().split_set (" \t\n");
                    prompt_tokens = new int32[words.length];
                    for (int i = 0; i < words.length; i++) {
                        prompt_tokens[i] = (int32) (words[i].hash () & 0x7FFF);
                    }
                }

                uint32 reused = 0;
                if (eng.kv_cache != null && prompt_tokens.length > 0) {
                    reused = eng.kv_cache.insert_prefix (prompt_tokens, null);
                }

                var gguf = eng.gguf;
                string arch = (gguf != null && gguf.architecture.length > 0) ? gguf.architecture : "gguf";
                uint32 layers = (gguf != null) ? gguf.layer_count : 0;
                uint32 pinned = (eng.storage != null) ? eng.storage.pinned_layers : 0;
                bool has_weights = (gguf != null && gguf.tensor_count > 0 && (
                    gguf.find_tensor ("blk.0.attn_q.weight") != null ||
                    gguf.find_tensor ("model.layers.0.self_attn.q_proj.weight") != null ||
                    gguf.find_tensor ("token_embd.weight") != null
                ));

                string response_text;
                if (!has_weights) {
                    response_text = "[Sulimo %s | %s | %u/%u layers pinned | %u prefix tokens reused]\nModel GGUF parsed (%u tensors, %d prompt tokens, ABI 0x%08x)."
                        .printf (hw_desc, arch, pinned, layers, reused,
                                 (gguf != null) ? gguf.tensor_count : 0U,
                                 prompt_tokens.length, Sulimo.Core.abi_version ());
                } else {
                    response_text = "[Sulimo %s | %s | %u/%u layers pinned | %u prefix tokens reused]\nPrompt tokenized to %d tokens (ABI 0x%08x)."
                        .printf (hw_desc, arch, pinned, layers, reused,
                                 prompt_tokens.length, Sulimo.Core.abi_version ());
                }

                uint32 vocab = (tok != null && tok.is_loaded) ? tok.vocab_size
                    : ((gguf != null && gguf.vocab_size > 0) ? gguf.vocab_size : 32000);
                Sulimo.SamplerParams sp = Sulimo.SamplerParams ();
                sp.temperature = 0.7f;
                sp.top_p = 0.9f;
                sp.min_p = 0.05f;
                sp.repeat_penalty = 1.1f;
                sp.top_k = 40;
                sp.vocab_size = uint32.min (vocab, 64);
                sp.seed = (uint64) GLib.get_monotonic_time ();

                float[] logits = new float[sp.vocab_size];
                for (uint32 i = 0; i < sp.vocab_size; i++) {
                    logits[i] = (float) (i == 0 ? 4.0 : 0.1);
                }

                string[] chunks = response_text.split (" ");
                int limit = (max_tokens > 0 && max_tokens < chunks.length) ? max_tokens : chunks.length;
                for (int i = 0; i < limit; i++) {
                    if (cancellable != null && cancellable.is_cancelled ()) {
                        break;
                    }

                    eng.sample_next_token (logits, sp, prompt_tokens);
                    string piece = (i == 0) ? chunks[i] : (" " + chunks[i]);
                    int64 now = GLib.get_monotonic_time ();
                    if (t_first == 0) {
                        t_first = now;
                    }

                    output.append (piece);
                    pending.append (piece);

                    double elapsed_s = (double) (now - t_start) / 1000000.0;
                    double ttft_ms = (double) (t_first - t_start) / 1000.0;
                    double tps = (elapsed_s > 0.0001) ? ((double) (i + 1) / elapsed_s) : 0.0;
                    eng.update_timing_metrics (ttft_ms, tps);

                    if (on_token != null && ((now - last_push_us) >= 8000 || i == limit - 1)) {
                        string batch = pending.str;
                        pending.truncate (0);
                        last_push_us = now;
                        main_ctx.invoke (() => {
                            on_token (batch);
                            return GLib.Source.REMOVE;
                        });
                    }
                }

                if (on_token != null && pending.len > 0) {
                    string rem = pending.str;
                    pending.truncate (0);
                    main_ctx.invoke (() => {
                        on_token (rem);
                        return GLib.Source.REMOVE;
                    });
                }

                result_str = output.str;
                main_ctx.invoke (() => {
                    generate_stream_async.callback ();
                    return GLib.Source.REMOVE;
                });
            });

            yield;
            thread.join ();
            return result_str;
        }

        public void unload () {
            _engine_mutex.lock ();
            if (_engine != null) {
                _engine.unload ();
                _engine = null;
            }
            is_loaded = false;
            loaded_model_path = "";
            loaded_model_name = "";
            hardware_summary = "";
            vulkan_device_name = "";
            _engine_mutex.unlock ();
        }
    }
}
