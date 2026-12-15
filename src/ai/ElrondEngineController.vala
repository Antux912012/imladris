// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Soup;
using Json;
using Gee;
using Imladris.Core;

namespace Imladris.AI {

    public enum ElrondIntent {
        CODE_EDIT,
        MATH_CHEM,
        CITATION_LOOKUP,
        GENERAL_CHAT;

        public string to_label () {
            switch (this) {
                case CODE_EDIT: return "Code";
                case MATH_CHEM: return "Math/Chem";
                case CITATION_LOOKUP: return "Citations";
                case GENERAL_CHAT:
                default: return "Chat";
            }
        }
    }

    public class ElrondChatTurn : GLib.Object {
        public string role { owned get; set; }
        public string content { owned get; set; }

        public ElrondChatTurn (string role, string content) {
            this.role = role;
            this.content = content;
        }
    }

    public delegate void StreamTokenCallback (string delta);

    /**
     * ElrondEngineController
     *
     * Smart Local AI Server & Agent Harness Bridge.
     * Connects Imladris to running local inference servers (Ollama, LM Studio,
     * Cherry Studio, LocalAI, llama-server) and local agent harnesses (Antigravity agy,
     * OpenCode, OpenClaude, Pi).
     *
     * Eliminates container exit 127 crashes by relying on standard localhost HTTP
     * endpoints and host-managed agent harnesses instead of fragile in-container
     * process spawning.
     */
    public class ElrondEngineController : GLib.Object {
        private static ElrondEngineController? _instance;

        private Soup.Session soup_session;
        private Cancellable? probe_cancellable = null;
        private Subprocess? managed_server_process = null;
        private string managed_server_launch_key = "";
        private StringBuilder managed_stderr_buf = new StringBuilder ();
        private int managed_last_exit_code = 0;
        private bool hardware_probed_with_binary = false;
        private SulimoEngineBridge sulimo_bridge = new SulimoEngineBridge ();

        public signal void status_updated (string status_text, bool is_busy, double progress_fraction);
        public signal void statusbar_telemetry_updated (string statusbar_text, bool active);
        public signal void hardware_probe_updated (ElrondHardwareProbeResult result);
        public signal void toast_notification_requested (string message);

        public bool is_ready { get; private set; default = false; }
        public ElrondMode active_mode { get; private set; default = ElrondMode.AUTO_DETECT; }
        public string active_endpoint { get; private set; default = ""; }
        public string active_model_name { get; private set; default = ""; }
        public string active_display_name { get; private set; default = "Local AI"; }
        public ElrondHardwareProbeResult? hardware_probe_result { get; private set; default = null; }
        public ElrondHarnessInfo? active_harness { get; private set; default = null; }

        public ElrondHarnessManager harness_manager {
            get { return ElrondHarnessManager.get_default (); }
        }

        private ElrondEngineController () {
            soup_session = new Soup.Session () {
                idle_timeout = 30,
                timeout = 45,
                max_conns = 8,
                max_conns_per_host = 4
            };

            SettingsManager.get_default ().ai_settings_changed.connect (() => {
                sync_with_preferences.begin ();
            });

            var application = GLib.Application.get_default ();
            if (application != null) {
                application.shutdown.connect (() => {
                    stop_daemon ();
                });
            }

            if (SettingsManager.get_default ().elrond_enabled) {
                ensure_hardware_probe_async.begin ();
                sync_with_preferences.begin ();
            }
        }

        public async ElrondHardwareProbeResult ensure_hardware_probe_async (bool force_reprobe = false) {
            if (hardware_probe_result != null && !force_reprobe && hardware_probed_with_binary) {
                return hardware_probe_result;
            }
            bool is_host_binary = false;
            string? binary = find_llama_server_binary (ElrondBackend.VULKAN, out is_host_binary);
            hardware_probed_with_binary = (binary != null);
            var res = yield ElrondHardwareProbe.probe_async (binary, is_host_binary);
            hardware_probe_result = res;
            hardware_probe_updated (res);
            return res;
        }

        public static ElrondEngineController get_default () {
            if (_instance == null) {
                _instance = new ElrondEngineController ();
            }
            return _instance;
        }

        public async void sync_with_preferences () {
            var settings = SettingsManager.get_default ();

            if (!settings.elrond_enabled) {
                stop_daemon ();
                status_updated ("Elrond Assistance Disabled", false, 0.0);
                statusbar_telemetry_updated ("Elrond AI: Off", false);
                return;
            }

            yield probe_servers_async ();
        }

        public void stop_daemon () {
            is_ready = false;
            active_endpoint = "";
            active_model_name = "";
            active_display_name = "Local AI";
            active_harness = null;
            ElrondHarnessManager.get_default ().cancel_all_tasks ();
            if (probe_cancellable != null) {
                probe_cancellable.cancel ();
                probe_cancellable = null;
            }
            if (managed_server_process != null) {
                managed_server_process.force_exit ();
                managed_server_process = null;
                managed_server_launch_key = "";
            }
            sulimo_bridge.unload ();
        }

        /**
         * Probes localhost for available AI engines and agent harnesses.
         */
        public async void probe_servers_async () {
            var settings = SettingsManager.get_default ();
            var mode = settings.elrond_mode;

            status_updated ("Probing local AI servers & agent harnesses...", true, 0.2);
            statusbar_telemetry_updated ("Elrond: Probing local servers...", true);

            bool connected = false;

            if (mode == ElrondMode.AUTO_DETECT) {
                // Priority 1: Sulimo In-Process Engine (Elrond Mini / Standard)
                connected = yield probe_sulimo_async ();

                // Priority 2 & 3: Probe all local HTTP servers concurrently (~600ms total vs 10s sequential)
                if (!connected) {
                    connected = yield probe_local_servers_parallel_async ();
                }

                // Priority 4: Agent Harnesses (Antigravity agy, Claude, Codex, Gemini, OpenCode, Hermes, Pi)
                if (!connected) {
                    connected = yield probe_any_harness_async ();
                }
            } else if (mode == ElrondMode.SULIMO) {
                connected = yield probe_sulimo_async ();
            } else if (mode == ElrondMode.LM_STUDIO) {
                connected = yield probe_local_port_async (ElrondMode.LM_STUDIO, "LM Studio", 1234, "default");
            } else if (mode == ElrondMode.COLIBRI) {
                connected = yield probe_local_port_async (ElrondMode.COLIBRI, "Colibrì", 11435, "default");
            } else if (mode == ElrondMode.AIRLLM) {
                connected = yield probe_local_port_async (ElrondMode.AIRLLM, "AirLLM", 11436, "default");
            } else if (mode == ElrondMode.UNSLOTH) {
                connected = yield probe_local_port_async (ElrondMode.UNSLOTH, "Unsloth", 11437, "default");
            } else if (mode == ElrondMode.HUGGINGFACE) {
                connected = yield probe_local_port_async (ElrondMode.HUGGINGFACE, "HuggingFace", 11438, "default");
            } else if (mode == ElrondMode.ANTIGRAVITY) {
                connected = yield probe_antigravity_async ();
            } else if (mode == ElrondMode.HERMES) {
                connected = yield probe_cli_harness_async (ElrondMode.HERMES, "Hermes Agent", "hermes");
            } else if (mode == ElrondMode.PI_AGENT) {
                connected = yield probe_cli_harness_async (ElrondMode.PI_AGENT, "Pi Agent", "pi");
            } else if (mode == ElrondMode.CUSTOM) {
                connected = yield probe_custom_async (settings.custom_local_endpoint);
            }

            if (connected) {
                is_ready = true;
                settings.active_model_name = active_model_name;
                status_updated ("Connected to %s (%s)".printf (active_display_name, active_model_name), false, 1.0);
                statusbar_telemetry_updated ("Elrond Bridge: %s (%s) • Ready".printf (active_display_name, active_model_name), true);
            } else {
                is_ready = false;
                string message;
                if (mode == ElrondMode.SULIMO) {
                    message = "Sulimo in-process engine is not ready. Download Elrond Mini or Elrond Standard in AI Settings.";
                } else {
                    message = "No local AI engine found. Install/start Sulimo, LM Studio, Colibrì, AirLLM, Unsloth, HuggingFace, or an Agent Harness.";
                }
                status_updated (message, false, 0.0);
                statusbar_telemetry_updated ("Elrond: Offline (No local AI server)", false);
            }
        }

        private async bool probe_sulimo_async () {
            var settings = SettingsManager.get_default ();
            string? model_path = SulimoEngineBridge.discover_elrond_mini_path (settings.managed_model_path);
            if (model_path == null) {
                return false;
            }
            try {
                bool ok = yield sulimo_bridge.probe_and_load_async (model_path);
                if (!ok) {
                    return false;
                }
                active_mode = ElrondMode.SULIMO;
                active_display_name = "Sulimo In-Process";
                active_endpoint = "in-process://sulimo";
                active_model_name = sulimo_bridge.loaded_model_name.length > 0
                    ? sulimo_bridge.loaded_model_name
                    : GLib.Path.get_basename (model_path);
                return true;
            } catch (GLib.Error e) {
                GLib.warning ("Sulimo in-process probe failed: %s", e.message);
                return false;
            }
        }

        private async bool probe_managed_llama_async () {
            var settings = SettingsManager.get_default ();
            string model_path = settings.managed_model_path;
            if (model_path.length == 0 || !FileUtils.test (model_path, FileTest.IS_REGULAR)) {
                status_updated ("Choose and download a local GGUF model before starting managed llama.cpp.", false, 0.0);
                return false;
            }

            string launch_key = "%s|%s|%s".printf (
                model_path,
                settings.elrond_auto_optimize.to_string (),
                settings.elrond_compute_mode.to_string_id ()
            );
            if (managed_server_process != null && managed_server_launch_key != launch_key) {
                stop_managed_process_only ();
            }

            var probe_res = yield ensure_hardware_probe_async ();
            bool using_cpu_only = !settings.elrond_auto_optimize &&
                settings.elrond_compute_mode == ElrondComputeMode.CPU;
            bool allow_cpu_retry = !using_cpu_only &&
                probe_res.selected_device != null &&
                probe_res.effective_tier != ElrondHardwareTier.TIER_5_LEGACY_OR_CPU;

            if (managed_server_process == null) {
                bool started = yield start_and_wait_managed_server_async (
                    model_path, probe_res, settings.elrond_auto_optimize, settings.elrond_compute_mode, false
                );
                if (started) {
                    return true;
                }

                if (allow_cpu_retry) {
                    GLib.debug ("llama-server Vulkan startup failed (exit=%d), stderr:\n%s",
                        managed_last_exit_code, managed_stderr_buf.str);
                    GLib.warning ("Vulkan initialization failed for llama-server; retrying in CPU fallback mode.");
                    stop_managed_process_only ();
                    toast_notification_requested ("Vulkan initialization failed. Switched Elrond AI to CPU mode.");
                    status_updated ("Vulkan initialization failed. Retrying Elrond AI in CPU mode...", true, 0.2);

                    bool cpu_started = yield start_and_wait_managed_server_async (
                        model_path, probe_res, settings.elrond_auto_optimize, settings.elrond_compute_mode, true
                    );
                    if (cpu_started) {
                        return true;
                    }
                }

                status_updated ("llama-server did not become ready within 15 seconds. Check its startup logs and system memory.", false, 0.0);
                return false;
            }

            string detected_model = "";
            if (yield probe_http_status_ok_async ("http://127.0.0.1:8081/health")) {
                yield probe_http_endpoint_async ("http://127.0.0.1:8081/v1/models", out detected_model);
                active_mode = ElrondMode.CUSTOM;
                active_display_name = "Imladris Managed llama.cpp";
                active_endpoint = "http://127.0.0.1:8081/v1";
                active_model_name = detected_model.length > 0
                    ? detected_model : GLib.Path.get_basename (model_path);
                return true;
            }
            return false;
        }

        private void stop_managed_process_only () {
            if (managed_server_process != null) {
                managed_server_process.force_exit ();
                managed_server_process = null;
                managed_server_launch_key = "";
            }
            sulimo_bridge.unload ();
        }

        private async bool start_and_wait_managed_server_async (
            string model_path,
            ElrondHardwareProbeResult probe_res,
            bool auto_optimize,
            ElrondComputeMode compute_mode,
            bool force_cpu_fallback
        ) {
            bool is_host_binary = false;
            string? binary = find_llama_server_binary (ElrondBackend.VULKAN, out is_host_binary);
            if (binary == null || is_host_binary) {
                status_updated ("llama-server is not installed. Use Download & Use in AI settings to install it.", false, 0.0);
                return false;
            }

            managed_stderr_buf.truncate (0);
            managed_last_exit_code = 0;

            string[] argv = ElrondOptimizer.build_optimized_argv (
                binary,
                model_path,
                find_preset_for_model_path (model_path),
                probe_res,
                auto_optimize,
                compute_mode,
                force_cpu_fallback
            );

            try {
                managed_server_process = new Subprocess.newv (
                    argv, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE
                );
                managed_server_launch_key = "%s|%s|%s".printf (
                    model_path,
                    auto_optimize.to_string (),
                    compute_mode.to_string_id ()
                );
                monitor_managed_output.begin (new DataInputStream (managed_server_process.get_stdout_pipe ()), false);
                monitor_managed_output.begin (new DataInputStream (managed_server_process.get_stderr_pipe ()), true);
                watch_managed_process.begin (managed_server_process);
            } catch (GLib.Error e) {
                managed_server_process = null;
                status_updated ("Could not start llama-server: %s".printf (e.message), false, 0.0);
                return false;
            }

            status_updated ("Starting llama-server with the selected model...", true, 0.15);
            // Monitor startup for 15 seconds (30 * 500ms) or until /health returns HTTP 200
            for (int attempt = 0; attempt < 30; attempt++) {
                if (managed_server_process == null) {
                    break;
                }
                if (!force_cpu_fallback && ElrondOptimizer.is_vulkan_failure_stderr (managed_stderr_buf.str)) {
                    break;
                }
                if (yield probe_http_status_ok_async ("http://127.0.0.1:8081/health")) {
                    string detected_model = "";
                    yield probe_http_endpoint_async ("http://127.0.0.1:8081/v1/models", out detected_model);
                    active_mode = ElrondMode.CUSTOM;
                    active_display_name = "Imladris Managed llama.cpp";
                    active_endpoint = "http://127.0.0.1:8081/v1";
                    active_model_name = detected_model.length > 0
                        ? detected_model : GLib.Path.get_basename (model_path);
                    return true;
                }
                yield delay_async (500);
            }
            return false;
        }

        private async bool probe_http_status_ok_async (string url) {
            uint tid = 0;
            try {
                var msg = new Soup.Message ("GET", url);
                var cancellable = new Cancellable ();
                tid = Timeout.add (1000, () => {
                    tid = 0;
                    cancellable.cancel ();
                    return Source.REMOVE;
                });
                Bytes bytes = yield soup_session.send_and_read_async (msg, Priority.DEFAULT, cancellable);
                return msg.status_code == Soup.Status.OK && bytes != null;
            } catch (Error e) {
                return false;
            } finally {
                if (tid != 0) {
                    Source.remove (tid);
                }
            }
        }

        private async void monitor_managed_output (DataInputStream stream, bool is_stderr = false) {
            try {
                while (true) {
                    string? line = yield stream.read_line_async (Priority.DEFAULT, null);
                    if (line == null) {
                        break;
                    }
                    if (is_stderr) {
                        managed_stderr_buf.append (line);
                        managed_stderr_buf.append_c ('\n');
                    }
                    status_updated (line, true, 0.5);
                }
            } catch (GLib.Error e) {
                warning ("Could not read llama-server output: %s", e.message);
            }
        }

        private async void watch_managed_process (Subprocess process) {
            try {
                yield process.wait_async (null);
                if (process.get_if_exited ()) {
                    managed_last_exit_code = process.get_exit_status ();
                } else {
                    managed_last_exit_code = -1;
                }
            } catch (GLib.Error e) {
                warning ("Could not monitor managed llama-server: %s", e.message);
                managed_last_exit_code = -1;
            }
            if (managed_server_process == process) {
                managed_server_process = null;
                managed_server_launch_key = "";
                is_ready = false;
                status_updated ("Managed llama-server exited. Check its startup logs and memory requirements.", false, 0.0);
            }
        }

        private async void delay_async (uint milliseconds) {
            Timeout.add (milliseconds, () => {
                delay_async.callback ();
                return Source.REMOVE;
            });
            yield;
        }

        public async void ensure_managed_server_async (Cancellable? cancellable = null) throws GLib.Error {
            bool is_host_binary = false;
            if (find_llama_server_binary (ElrondBackend.VULKAN, out is_host_binary) != null && !is_host_binary) {
                return;
            }

            string? script_path = find_llama_installer_script ();
            if (script_path == null) {
                throw new GLib.IOError.NOT_FOUND ("The bundled llama.cpp installer script is not available.");
            }

            status_updated ("Installing llama.cpp server...", true, 0.1);
            string[] argv = { "bash", script_path, "vulkan" };
            var proc = new Subprocess.newv (argv, SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
            monitor_managed_output.begin (new DataInputStream (proc.get_stdout_pipe ()));
            monitor_managed_output.begin (new DataInputStream (proc.get_stderr_pipe ()));
            try {
                yield proc.wait_check_async (cancellable);
            } catch (GLib.Error e) {
                proc.force_exit ();
                throw e;
            }
            is_host_binary = false;
            if (find_llama_server_binary (ElrondBackend.VULKAN, out is_host_binary) == null || is_host_binary) {
                throw new GLib.IOError.FAILED ("The llama.cpp installer completed, but llama-server was not found.");
            }
            yield ensure_hardware_probe_async (true);
        }

        public static string[] build_managed_server_argv (
            string binary,
            string model_path,
            LocalModelPreset? preset,
            int port = 8081
        ) {
            bool compact = preset != null && preset.fits_2gb_profile;
            bool ultra_tight = preset != null && preset.id == "qwen35-2b";
            string context = compact && !ultra_tight ? "4096" : "2048";
            string cache_type = ultra_tight ? "q4_0" : "q8_0";
            string batch = ultra_tight ? "256" : "512";
            string port_text = port.to_string ();
            return {
                binary, "-m", model_path,
                "-c", context,
                "-np", "1",
                "-fa", "on",
                "-ctk", cache_type,
                "-ctv", cache_type,
                "-b", batch,
                "-ub", "128",
                "-ngl", "0",
                "-fit", "off",
                "--no-warmup",
                "--host", "127.0.0.1",
                "--port", port_text
            };
        }

        private static LocalModelPreset? find_preset_for_model_path (string model_path) {
            string parent = GLib.Path.get_basename (GLib.Path.get_dirname (model_path));
            foreach (var preset in LocalModelManager.get_catalog ()) {
                if (preset.id == parent) {
                    return preset;
                }
            }
            return null;
        }

        private static string? find_llama_installer_script () {
            foreach (string data_dir in Environment.get_system_data_dirs ()) {
                string candidate = GLib.Path.build_filename (data_dir, "imladris", "scripts", "install-llama-server.sh");
                if (FileUtils.test (candidate, FileTest.IS_REGULAR)) {
                    return candidate;
                }
            }
            string current_dir = Environment.get_current_dir ();
            string[] source_candidates = {
                GLib.Path.build_filename (current_dir, "scripts", "install-llama-server.sh"),
                GLib.Path.build_filename (current_dir, "..", "scripts", "install-llama-server.sh")
            };
            foreach (string candidate in source_candidates) {
                if (FileUtils.test (candidate, FileTest.IS_REGULAR)) {
                    return candidate;
                }
            }
            return null;
        }

        private async bool probe_local_port_async (ElrondMode target_mode, string display_name, int port, string default_model) {
            string detected_model = "";
            string ep = "http://127.0.0.1:%d/v1".printf (port);
            bool ok = yield probe_http_endpoint_async (ep + "/models", out detected_model);
            if (ok) {
                active_mode = target_mode;
                active_display_name = display_name;
                active_endpoint = ep;
                active_model_name = (detected_model.length > 0) ? detected_model : default_model;
                return true;
            }
            return false;
        }

        private async bool probe_local_servers_parallel_async () {
            ElrondMode[] modes = {
                ElrondMode.LM_STUDIO,
                ElrondMode.COLIBRI,
                ElrondMode.AIRLLM,
                ElrondMode.UNSLOTH,
                ElrondMode.HUGGINGFACE
            };
            string[] names = { "LM Studio", "Colibrì", "AirLLM", "Unsloth", "HuggingFace" };
            int[] ports = { 1234, 11435, 11436, 11437, 11438 };

            bool[] ok_flags = new bool[modes.length];
            string[] detected_models = new string[modes.length];
            int pending = modes.length;
            SourceFunc resume = probe_local_servers_parallel_async.callback;

            for (int i = 0; i < modes.length; i++) {
                int idx = i;
                string url = "http://127.0.0.1:%d/v1/models".printf (ports[idx]);
                probe_http_endpoint_result_async.begin (url, (obj, res) => {
                    string model_name = "";
                    ok_flags[idx] = probe_http_endpoint_result_async.end (res, out model_name);
                    detected_models[idx] = model_name;
                    pending--;
                    if (pending == 0) {
                        Idle.add ((owned) resume);
                    }
                });
            }
            yield;

            for (int i = 0; i < modes.length; i++) {
                if (ok_flags[i]) {
                    active_mode = modes[i];
                    active_display_name = names[i];
                    active_endpoint = "http://127.0.0.1:%d/v1".printf (ports[i]);
                    active_model_name = (detected_models[i].length > 0) ? detected_models[i] : "default";
                    active_harness = null;
                    return true;
                }
            }
            return false;
        }

        private async bool probe_any_harness_async () {
            var harnesses = yield ElrondHarnessManager.get_default ().discover_local_harnesses_async ();
            if (harnesses.size == 0) {
                return false;
            }
            ElrondHarnessInfo chosen = harnesses[0];
            select_harness (chosen);
            return true;
        }

        public void select_harness (ElrondHarnessInfo harness) {
            active_harness = harness;
            if (harness.kind == HarnessKind.ANTIGRAVITY) {
                active_mode = ElrondMode.ANTIGRAVITY;
            } else if (harness.kind == HarnessKind.HERMES) {
                active_mode = ElrondMode.HERMES;
            } else if (harness.kind == HarnessKind.PI_AGENT) {
                active_mode = ElrondMode.PI_AGENT;
            } else {
                active_mode = ElrondMode.CUSTOM;
            }
            active_display_name = harness.display_name;
            active_endpoint = (harness.location == HarnessLocation.REMOTE_VPS)
                ? @"vps://$(harness.vps_profile_id)/$(harness.binary_name)"
                : @"local://$(harness.binary_name)";
            active_model_name = (harness.version.length > 0)
                ? @"$(harness.binary_name) $(harness.version)"
                : harness.binary_name;
        }

        private async bool probe_http_endpoint_result_async (string url, out string detected_model) {
            return yield probe_http_endpoint_async (url, out detected_model);
        }

        private async bool probe_cli_harness_async (ElrondMode target_mode, string display_name, string binary_name) {
            HarnessKind? kind = HarnessKind.from_binary_name (binary_name);
            string? bin = (kind != null)
                ? ElrondHarnessManager.find_local_harness_binary (kind)
                : GLib.Environment.find_program_in_path (binary_name);
            if (bin != null) {
                active_mode = target_mode;
                active_display_name = display_name;
                active_endpoint = "local://" + binary_name;
                active_model_name = binary_name;
                active_harness = (kind != null)
                    ? new ElrondHarnessInfo (kind, HarnessLocation.LOCAL, bin)
                    : null;
                return true;
            }
            return false;
        }

        private async bool probe_antigravity_async () {
            string? agy_bin = find_agy_binary ();
            if (agy_bin != null) {
                string ver = yield get_agy_version_async (agy_bin);
                if (ver.length > 0) {
                    active_mode = ElrondMode.ANTIGRAVITY;
                    active_display_name = "Antigravity CLI (agy)";
                    active_endpoint = "local://agy";
                    active_model_name = @"agy $ver";
                    return true;
                }
            }
            return false;
        }

        private async bool probe_custom_async (string custom_endpoint) {
            string ep = custom_endpoint.strip ();
            if (ep.has_suffix ("/")) {
                ep = ep.substring (0, ep.length - 1);
            }
            string models_url = ep.has_suffix ("/v1") ? ep + "/models" : ep + "/v1/models";
            string detected_model = "";
            bool ok = yield probe_http_endpoint_async (models_url, out detected_model);
            if (ok) {
                active_mode = ElrondMode.CUSTOM;
                active_display_name = "Custom Local Server";
                active_endpoint = ep;
                active_model_name = (detected_model.length > 0) ? detected_model : "default";
                return true;
            }
            return false;
        }

        private async bool probe_http_endpoint_async (string url, out string detected_model) {
            detected_model = "";
            uint tid = 0;
            try {
                var msg = new Soup.Message ("GET", url);
                var cancellable = new Cancellable ();

                // Set a 600ms localhost probe deadline to avoid delaying startup
                tid = Timeout.add (600, () => {
                    tid = 0;
                    cancellable.cancel ();
                    return Source.REMOVE;
                });

                Bytes bytes = yield soup_session.send_and_read_async (msg, Priority.DEFAULT, cancellable);
                if (msg.status_code == Soup.Status.OK && bytes != null) {
                    detected_model = extract_model_from_json (bytes);
                    return true;
                }
            } catch (Error e) {
            } finally {
                if (tid != 0) {
                    Source.remove (tid);
                }
            }
            return false;
        }

        private static string extract_model_from_json (Bytes bytes) {
            try {
                var parser = new Json.Parser ();
                parser.load_from_data (Core.PlatformUtils.bytes_to_string (bytes), -1);
                var root = parser.get_root ();
                if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                    return "";
                }
                var obj = root.get_object ();

                // Ollama /api/tags format: {"models": [{"name": "qwen2.5-coder:latest"}]}
                if (obj.has_member ("models")) {
                    var arr = obj.get_array_member ("models");
                    if (arr.get_length () > 0) {
                        var first = arr.get_object_element (0);
                        if (first.has_member ("name")) {
                            return first.get_string_member ("name");
                        }
                    }
                }

                // OpenAI /v1/models format: {"data": [{"id": "model-id"}]}
                if (obj.has_member ("data")) {
                    var arr = obj.get_array_member ("data");
                    if (arr.get_length () > 0) {
                        var first = arr.get_object_element (0);
                        if (first.has_member ("id")) {
                            return first.get_string_member ("id");
                        }
                    }
                }
            } catch (Error e) {}
            return "";
        }

        /**
         * Resolves the Antigravity CLI binary on the host or system.
         */
        public static string? find_agy_binary () {
            string home_agy = GLib.Path.build_filename (Environment.get_home_dir (), ".local", "bin", "agy");
            if (FileUtils.test (home_agy, FileTest.IS_EXECUTABLE)) {
                return home_agy;
            }

            string? in_path = Environment.find_program_in_path ("agy");
            if (in_path != null && FileUtils.test (in_path, FileTest.IS_EXECUTABLE)) {
                return in_path;
            }

            string[] paths = { "/usr/local/bin/agy", "/usr/bin/agy" };
            foreach (var p in paths) {
                if (FileUtils.test (p, FileTest.IS_EXECUTABLE)) return p;
            }

            if (PlatformUtils.is_flatpak ()) {
                string? resolved = null;
                string? env_pfx = null;
                var source = PlatformUtils.resolve_runtime ("agy", null, out resolved, out env_pfx);
                if ((source == RuntimeSource.HOST_FLATPAK_SPAWN || source == RuntimeSource.HOST_NATIVE) && resolved != null) {
                    return resolved;
                }
            }
            return null;
        }

        private static async string get_agy_version_async (string agy_bin) {
            try {
                string[] argv = HostBridge.wrap_command ({ agy_bin, "--version" });

                var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_SILENCE);
                var proc = launcher.spawnv (argv);

                string stdout_buf;
                yield proc.communicate_utf8_async (null, null, out stdout_buf, null);
                if (proc.get_if_exited () && proc.get_exit_status () == 0) {
                    return stdout_buf.strip ();
                }
            } catch (Error e) {}
            return "";
        }

        /**
         * Runs a non-interactive prompt via the Antigravity CLI harness (`agy -p`).
         */
        public static async string run_agy_prompt_async (string prompt, Cancellable? cancellable = null) throws GLib.Error {
            string? agy_bin = find_agy_binary ();
            if (agy_bin == null) {
                throw new GLib.IOError.NOT_FOUND ("Antigravity CLI (agy) not found in system or ~/.local/bin");
            }

            string[] argv = HostBridge.wrap_command ({ agy_bin, "-p", prompt, "--disable-slash-commands" });

            var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
            var proc = launcher.spawnv (argv);

            string stdout_buf;
            string stderr_buf;
            yield proc.communicate_utf8_async (null, cancellable, out stdout_buf, out stderr_buf);

            if (!proc.get_if_exited () || proc.get_exit_status () != 0) {
                string err_msg = stderr_buf.strip ().length > 0 ? stderr_buf.strip () : "Process exited with code %d".printf (proc.get_exit_status ());
                throw new GLib.IOError.FAILED ("Antigravity (agy) error: %s", err_msg);
            }

            return stdout_buf.strip ();
        }

        public static async string run_cli_harness_prompt_async (string binary_name, string prompt, Cancellable? cancellable = null) throws GLib.Error {
            string engine_id = (binary_name == "pi") ? "pi_agent" : binary_name;
            string? bin = LocalEngineInstaller.find_installed_binary (engine_id);
            if (bin == null) {
                bin = GLib.Environment.find_program_in_path (binary_name);
            }
            if (bin == null) {
                throw new GLib.IOError.NOT_FOUND ("%s CLI was not found. Install it in AI Settings -> Local Engines.".printf (binary_name));
            }
            string[] argv = HostBridge.wrap_command ({ bin, "-p", prompt });
            var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
            var proc = launcher.spawnv (argv);
            string stdout_buf;
            string stderr_buf;
            yield proc.communicate_utf8_async (null, cancellable, out stdout_buf, out stderr_buf);
            if (!proc.get_if_exited () || proc.get_exit_status () != 0) {
                string err_msg = stderr_buf.strip ().length > 0 ? stderr_buf.strip () : "Process exited with code %d".printf (proc.get_exit_status ());
                throw new GLib.IOError.FAILED ("%s error: %s", binary_name, err_msg);
            }
            return stdout_buf.strip ();
        }

        /**
         * Fast, zero-latency local intent router ("System 1" triage) that classifies
         * user prompts without burning an LLM roundtrip.
         */
        public static ElrondIntent classify_intent_fast (string prompt) {
            string lower = prompt.down ().strip ();
            if (lower.length == 0) return ElrondIntent.GENERAL_CHAT;

            if (lower.contains ("\\ce{") || lower.contains ("\\frac") || lower.contains ("$$") ||
                lower.contains ("equation") || lower.contains ("integral") || lower.contains ("derivative") ||
                lower.contains ("stoichiometry") || lower.contains ("molarity") || lower.contains ("latex math")) {
                return ElrondIntent.MATH_CHEM;
            }

            if (lower.contains ("doi:") || lower.contains ("bibtex") || lower.contains ("zotero") ||
                lower.contains ("citation") || lower.contains ("bibliography") || lower.contains ("@")) {
                return ElrondIntent.CITATION_LOOKUP;
            }

            string[] code_hints = {
                "```", "ggplot", "tidyverse", "dplyr", "pandas", "numpy", "dataframe",
                "function", "refactor", "debug", "error", "traceback", "plot", "chunk",
                "rscript", "python", "sql", "typescript", "quarto", "fix ", "write code"
            };
            foreach (string kw in code_hints) {
                if (lower.contains (kw)) {
                    return ElrondIntent.CODE_EDIT;
                }
            }

            return ElrondIntent.GENERAL_CHAT;
        }

        private static string build_system_prompt_for_intent (ElrondIntent intent) {
            string base_prompt = """You are Elrond, the built-in local AI coding and data analysis assistant inside Imladris IDE.
You specialize in R (tidyverse, ggplot2, biostatistics), Python (pandas, numpy, scipy, matplotlib, seaborn), SQL, HTML, and Quarto/RMarkdown scientific reports.""";
            switch (intent) {
                case ElrondIntent.MATH_CHEM:
                    return base_prompt + "\nFocus on exact LaTeX math ($...$, $$...$$) and mhchem (\\ce{...}) notation, derivations, and dimensional accuracy.";
                case ElrondIntent.CITATION_LOOKUP:
                    return base_prompt + "\nFocus on accurate BibTeX entries, Quarto/Pandoc citation keys ([@key]), and reproducible literature formatting.";
                case ElrondIntent.CODE_EDIT:
                    return base_prompt + "\nAnalyze the report narrative and active dataframe columns to suggest optimal, clean, executable ```r or ```python code chunks.";
                default:
                    return base_prompt + "\nProvide concise, accurate scientific and coding guidance.";
            }
        }

        private string build_chat_payload (
            string system_prompt,
            string user_context,
            int max_tokens,
            bool stream,
            Gee.ArrayList<ElrondChatTurn>? history
        ) {
            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("model");
            builder.add_string_value (active_model_name.length > 0 ? active_model_name : "default");
            builder.set_member_name ("temperature");
            builder.add_double_value (AiConfigManager.get_default ().temperature);
            builder.set_member_name ("max_tokens");
            builder.add_int_value (max_tokens);
            builder.set_member_name ("stream");
            builder.add_boolean_value (stream);
            builder.set_member_name ("messages");
            builder.begin_array ();

            builder.begin_object ();
            builder.set_member_name ("role");
            builder.add_string_value ("system");
            builder.set_member_name ("content");
            builder.add_string_value (system_prompt);
            builder.end_object ();

            if (history != null) {
                foreach (var turn in history) {
                    builder.begin_object ();
                    builder.set_member_name ("role");
                    builder.add_string_value (turn.role);
                    builder.set_member_name ("content");
                    builder.add_string_value (turn.content);
                    builder.end_object ();
                }
            }

            builder.begin_object ();
            builder.set_member_name ("role");
            builder.add_string_value ("user");
            builder.set_member_name ("content");
            builder.add_string_value (user_context);
            builder.end_object ();

            builder.end_array ();
            builder.end_object ();

            var gen = new Json.Generator ();
            gen.set_root (builder.get_root ());
            return gen.to_data (null);
        }

        /**
         * Core "Write with Elrond Assistance (AI)" inference call.
         */
        public async string write_with_elrond (
            string active_language,
            string document_narrative,
            string dataframe_schemas,
            string current_code
        ) throws Error {
            return yield write_with_elrond_stream_async (
                active_language,
                document_narrative,
                dataframe_schemas,
                current_code,
                null,
                null,
                null
            );
        }

        /**
         * Streaming-capable Elrond inference call with multi-turn history and local intent routing.
         */
        public async string write_with_elrond_stream_async (
            string active_language,
            string document_narrative,
            string dataframe_schemas,
            string current_code,
            Gee.ArrayList<ElrondChatTurn>? history = null,
            StreamTokenCallback? on_token = null,
            Cancellable? cancellable = null
        ) throws Error {
            if (!is_ready) {
                throw new IOError.NOT_CONNECTED ("No local AI server or agent harness is connected. Please start Ollama, LM Studio, Cherry Studio, or Antigravity (agy).");
            }

            var level = SettingsManager.get_default ().elrond_level;
            var intent = classify_intent_fast (current_code);
            string system_prompt = build_system_prompt_for_intent (intent) + "\n\n" +
                AiConfigManager.get_default ().response_detail.get_instruction ();

            string user_context;
            if (level == AiAssistanceLevel.LOW) {
                user_context = "[Language: %s]\n[Code]:\n%s".printf (active_language, current_code);
            } else if (level == AiAssistanceLevel.MEDIUM) {
                user_context = "[Language: %s]\n[Active Dataframes]:\n%s\n[Current Chunk]:\n%s".printf (
                    active_language, dataframe_schemas, current_code
                );
            } else {
                user_context = "[Language: %s]\n[Report Topic & Narrative]:\n%s\n[Active Dataframes & Columns]:\n%s\n[Current Chunk]:\n%s\nWrite or suggest the optimal code, statistical function, or visualization for this report.".printf (
                    active_language, document_narrative, dataframe_schemas, current_code
                );
            }

            if (active_mode == ElrondMode.SULIMO) {
                var prompt_sb = new StringBuilder ();
                if (history != null && history.size > 0) {
                    foreach (var turn in history) {
                        prompt_sb.append_printf ("[%s]: %s\n", turn.role, turn.content);
                    }
                }
                prompt_sb.append (user_context);
                return yield sulimo_bridge.generate_stream_async (
                    system_prompt, prompt_sb.str, level.get_max_tokens (), on_token, cancellable
                );
            }

            if (active_harness != null) {
                string full_prompt = system_prompt + "\n\n" + user_context;
                string h_out = yield ElrondHarnessManager.get_default ().run_harness_prompt_async (
                    active_harness, full_prompt, null, cancellable
                );
                if (on_token != null && h_out.length > 0) {
                    on_token (h_out);
                }
                return h_out;
            }

            if (active_mode == ElrondMode.ANTIGRAVITY) {
                string full_prompt = system_prompt + "\n\n" + user_context;
                string agy_out = yield run_agy_prompt_async (full_prompt, cancellable);
                if (on_token != null && agy_out.length > 0) {
                    on_token (agy_out);
                }
                return agy_out;
            }
            if (active_mode == ElrondMode.HERMES) {
                string full_prompt = system_prompt + "\n\n" + user_context;
                string h_out = yield run_cli_harness_prompt_async ("hermes", full_prompt, cancellable);
                if (on_token != null && h_out.length > 0) {
                    on_token (h_out);
                }
                return h_out;
            }
            if (active_mode == ElrondMode.PI_AGENT) {
                string full_prompt = system_prompt + "\n\n" + user_context;
                string p_out = yield run_cli_harness_prompt_async ("pi", full_prompt, cancellable);
                if (on_token != null && p_out.length > 0) {
                    on_token (p_out);
                }
                return p_out;
            }

            bool use_stream = (on_token != null);
            string payload = build_chat_payload (
                system_prompt, user_context, level.get_max_tokens (), use_stream, history
            );

            string completions_url = active_endpoint.has_suffix ("/chat/completions")
                ? active_endpoint
                : active_endpoint + "/chat/completions";

            var msg = new Soup.Message ("POST", completions_url);
            msg.set_request_body_from_bytes ("application/json", new Bytes (payload.data));

            if (use_stream) {
                InputStream stream = yield soup_session.send_async (msg, Priority.DEFAULT, cancellable);
                if (msg.status_code != Soup.Status.OK) {
                    throw new IOError.FAILED ("Local AI server error (HTTP %u: %s)", msg.status_code, msg.reason_phrase);
                }

                var dis = new DataInputStream (stream);
                var full_sb = new StringBuilder ();
                string? line;
                while ((line = yield dis.read_line_async (Priority.DEFAULT, cancellable)) != null) {
                    string trimmed = line.strip ();
                    if (trimmed.length == 0 || trimmed == "data: [DONE]") {
                        if (trimmed == "data: [DONE]") break;
                        continue;
                    }
                    string json_part = trimmed.has_prefix ("data:") ? trimmed.substring (5).strip () : trimmed;
                    if (!json_part.has_prefix ("{")) continue;

                    try {
                        var parser = new Json.Parser ();
                        parser.load_from_data (json_part, -1);
                        var root = parser.get_root ();
                        if (root == null || root.get_node_type () != Json.NodeType.OBJECT) continue;
                        var obj = root.get_object ();
                        if (!obj.has_member ("choices") || obj.get_null_member ("choices")) continue;
                        var choices = obj.get_array_member ("choices");
                        if (choices.get_length () == 0) continue;
                        var ch0 = choices.get_object_element (0);
                        if (ch0.has_member ("delta") && !ch0.get_null_member ("delta")) {
                            var delta = ch0.get_object_member ("delta");
                            if (delta.has_member ("content") && !delta.get_null_member ("content")) {
                                string? tok = delta.get_string_member ("content");
                                if (tok != null && tok.length > 0) {
                                    full_sb.append (tok);
                                    on_token (tok);
                                }
                            }
                        } else if (ch0.has_member ("message") && !ch0.get_null_member ("message")) {
                            var mobj = ch0.get_object_member ("message");
                            if (mobj.has_member ("content") && !mobj.get_null_member ("content")) {
                                string? whole = mobj.get_string_member ("content");
                                if (whole != null && whole.length > 0) {
                                    full_sb.append (whole);
                                    on_token (whole);
                                }
                            }
                        }
                    } catch (GLib.Error e) {
                        // Ignore malformed SSE chunk and continue reading stream
                    }
                }
                return full_sb.str;
            }

            Bytes bytes = yield soup_session.send_and_read_async (msg, Priority.DEFAULT, cancellable);
            if (msg.status_code != Soup.Status.OK) {
                throw new IOError.FAILED ("Local AI server error (HTTP %u: %s)", msg.status_code, msg.reason_phrase);
            }

            var parser = new Json.Parser ();
            yield parser.load_from_stream_async (new MemoryInputStream.from_bytes (bytes), cancellable);

            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                throw new IOError.INVALID_DATA ("Invalid JSON returned by local AI engine");
            }

            var root_obj = root.get_object ();
            if (root_obj.has_member ("error")) {
                var err_node = root_obj.get_member ("error");
                string detail = "Unknown error";
                if (err_node.get_node_type () == Json.NodeType.OBJECT) {
                    var err_obj = err_node.get_object ();
                    if (err_obj.has_member ("message")) detail = err_obj.get_string_member ("message");
                } else if (err_node.get_node_type () == Json.NodeType.VALUE) {
                    detail = err_node.get_string ();
                }
                throw new IOError.FAILED ("Local AI Error: %s", detail);
            }

            if (!root_obj.has_member ("choices")) {
                throw new IOError.INVALID_DATA ("No 'choices' returned in response");
            }

            var choices = root_obj.get_array_member ("choices");
            if (choices.get_length () == 0) return "";

            var first_choice = choices.get_object_element (0);
            if (!first_choice.has_member ("message")) return "";

            var message_obj = first_choice.get_object_member ("message");
            if (!message_obj.has_member ("content") || message_obj.get_null_member ("content")) return "";

            return message_obj.get_string_member ("content") ?? "";
        }

        private static string clean_completion_output (string raw) {
            string text = raw.strip ();
            if (text.has_prefix ("```")) {
                int first_nl = text.index_of ("\n");
                if (first_nl != -1) {
                    text = text.substring (first_nl + 1);
                }
                if (text.has_suffix ("```")) {
                    text = text.substring (0, text.length - 3);
                }
            }
            return text.strip ();
        }

        public async string complete_code_async (
            string prefix,
            string suffix,
            string language = "",
            Cancellable? cancellable = null
        ) throws Error {
            if (!is_ready) {
                throw new IOError.NOT_CONNECTED ("Local AI engine is not running.");
            }

            if (active_mode == ElrondMode.SULIMO) {
                string sys = "You are an expert AI code completion engine for %s. Return ONLY the code continuation to fill at the cursor. Do not wrap in markdown quotes, backticks, or conversational text.".printf (
                    language.length > 0 ? language : "R, Python, and SQL"
                );
                string usr = "[PREFIX]\n%s\n[CURSOR]\n%s\n[COMPLETION]".printf (prefix, suffix);
                string res = yield sulimo_bridge.generate_stream_async (sys, usr, 128, null, cancellable);
                return clean_completion_output (res);
            }

            if (active_harness != null) {
                string p = "Return ONLY the code continuation for %s.\n[PREFIX]\n%s\n[CURSOR]\n%s\n[COMPLETION]".printf (
                    language.length > 0 ? language : "code", prefix, suffix
                );
                string res = yield ElrondHarnessManager.get_default ().run_harness_prompt_async (
                    active_harness, p, null, cancellable
                );
                return clean_completion_output (res);
            }

            if (active_mode == ElrondMode.ANTIGRAVITY) {
                string p = "You are an expert AI code completion engine for %s. Return ONLY the code continuation to fill at the cursor. Do not wrap in markdown quotes, backticks, or conversational text.\n[PREFIX]\n%s\n[CURSOR]\n%s\n[COMPLETION]".printf (
                    language.length > 0 ? language : "code", prefix, suffix
                );
                string res = yield run_agy_prompt_async (p, cancellable);
                return clean_completion_output (res);
            }
            if (active_mode == ElrondMode.HERMES) {
                string p = "Return ONLY the code continuation for %s.\n[PREFIX]\n%s\n[CURSOR]\n%s\n[COMPLETION]".printf (
                    language.length > 0 ? language : "code", prefix, suffix
                );
                return clean_completion_output (yield run_cli_harness_prompt_async ("hermes", p, cancellable));
            }
            if (active_mode == ElrondMode.PI_AGENT) {
                string p = "Return ONLY the code continuation for %s.\n[PREFIX]\n%s\n[CURSOR]\n%s\n[COMPLETION]".printf (
                    language.length > 0 ? language : "code", prefix, suffix
                );
                return clean_completion_output (yield run_cli_harness_prompt_async ("pi", p, cancellable));
            }

            string system_prompt = "You are an expert AI code completion engine for %s. Return ONLY the code continuation to fill at the cursor. Do not wrap in markdown quotes, backticks, or conversational text.".printf (language.length > 0 ? language : "R, Python, and SQL");
            string user_prompt = "[PREFIX]\n%s\n[CURSOR]\n%s\n[COMPLETION]".printf (prefix, suffix);

            var builder = new Json.Builder ();
            builder.begin_object ();
            builder.set_member_name ("model");
            builder.add_string_value (active_model_name.length > 0 ? active_model_name : "default");
            builder.set_member_name ("temperature");
            builder.add_double_value (0.1);
            builder.set_member_name ("max_tokens");
            builder.add_int_value (128);
            builder.set_member_name ("messages");
            builder.begin_array ();

            builder.begin_object ();
            builder.set_member_name ("role");
            builder.add_string_value ("system");
            builder.set_member_name ("content");
            builder.add_string_value (system_prompt);
            builder.end_object ();

            builder.begin_object ();
            builder.set_member_name ("role");
            builder.add_string_value ("user");
            builder.set_member_name ("content");
            builder.add_string_value (user_prompt);
            builder.end_object ();

            builder.end_array ();
            builder.end_object ();

            var gen = new Json.Generator ();
            gen.set_root (builder.get_root ());
            string payload = gen.to_data (null);

            string completions_url = active_endpoint.has_suffix ("/chat/completions")
                ? active_endpoint
                : active_endpoint + "/chat/completions";

            var msg = new Soup.Message ("POST", completions_url);
            msg.set_request_body_from_bytes ("application/json", new Bytes (payload.data));

            Bytes? bytes = yield soup_session.send_and_read_async (msg, Priority.DEFAULT, cancellable);
            if (msg.status_code < 200 || msg.status_code >= 300 || bytes == null) {
                return "";
            }
            var parser = new Json.Parser ();
            yield parser.load_from_stream_async (new MemoryInputStream.from_bytes (bytes), cancellable);

            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                return "";
            }

            var root_obj = root.get_object ();
            if (!root_obj.has_member ("choices") || root_obj.get_null_member ("choices")) return "";

            var choices = root_obj.get_array_member ("choices");
            if (choices.get_length () == 0) return "";

            var choice = choices.get_object_element (0);
            if (choice == null || !choice.has_member ("message") || choice.get_null_member ("message")) return "";

            var message = choice.get_object_member ("message");
            if (message == null || !message.has_member ("content") || message.get_null_member ("content")) return "";

            string? raw_content = message.get_string_member ("content");
            return (raw_content != null) ? clean_completion_output (raw_content) : "";
        }

        // =========================================================================
        // Compatibility & Utility Methods (Preserved for unit test suites & tools)
        // =========================================================================

        public static bool is_binary_runnable (string bin_path, bool on_host = false) {
            try {
                string[] raw = { bin_path, "--version" };
                string[] argv = on_host ? HostBridge.wrap_command (raw) : raw;

                var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
                var proc = launcher.spawnv (argv);
                var cancellable = new GLib.Cancellable ();
                var done_mutex = GLib.Mutex ();
                var done_cond = GLib.Cond ();
                bool finished = false;

                var watchdog = new GLib.Thread<void*> ("imladris-bin-watchdog", () => {
                    int64 end_time = GLib.get_monotonic_time () + 1500 * 1000;
                    done_mutex.lock ();
                    while (!finished) {
                        if (!done_cond.wait_until (done_mutex, end_time)) {
                            cancellable.cancel ();
                            break;
                        }
                    }
                    done_mutex.unlock ();
                    return null;
                });

                bool ok = false;
                try {
                    proc.wait (cancellable);
                    ok = (proc.get_if_exited () && proc.get_exit_status () == 0);
                } catch (GLib.IOError.CANCELLED e) {
                    proc.force_exit ();
                }
                done_mutex.lock ();
                finished = true;
                done_cond.signal ();
                done_mutex.unlock ();
                watchdog.join ();
                return ok;
            } catch (Error e) {
                return false;
            }
        }

        public static string? find_llama_server_binary (ElrondBackend backend = ElrondBackend.VULKAN, out bool is_host = null) {
            is_host = false;
            string managed_binary = GLib.Path.build_filename (
                Environment.get_user_data_dir (), "imladris", "bin", "llama-server"
            );
            if (is_binary_runnable (managed_binary, false)) {
                return managed_binary;
            }
            string? in_path = Environment.find_program_in_path ("llama-server");
            if (in_path != null && is_binary_runnable (in_path, false)) {
                return in_path;
            }
            if (PlatformUtils.is_flatpak ()) {
                string? resolved = null;
                string? env_pfx = null;
                var source = PlatformUtils.resolve_runtime ("llama-server", null, out resolved, out env_pfx);
                if (source == RuntimeSource.HOST_FLATPAK_SPAWN && resolved != null && is_binary_runnable (resolved, true)) {
                    is_host = true;
                    return resolved;
                }
            }
            return null;
        }
    }
}
