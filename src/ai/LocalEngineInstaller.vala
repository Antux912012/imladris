// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gee;
using Imladris.Core;

namespace Imladris.AI {

    public class LocalEngineSpec : GLib.Object {
        public string id { get; construct; }
        public string name { get; construct; }
        public string description { get; construct; }
        public string kind { get; construct; } // "python_venv", "npm", "builtin", "external"
        public string package_spec { get; construct; }
        public int default_port { get; construct; }
        public string binary_name { get; construct; }

        public LocalEngineSpec (string id, string name, string description, string kind,
                                string package_spec, int default_port, string binary_name) {
            GLib.Object (
                id: id,
                name: name,
                description: description,
                kind: kind,
                package_spec: package_spec,
                default_port: default_port,
                binary_name: binary_name
            );
        }
    }

    /**
     * One-click sandbox-safe installer for local AI engines & agent harnesses.
     * Installs into $XDG_DATA_HOME/imladris/engines/<id> so Flatpak and Snap
     * sandboxes remain fully writable without touching host system directories.
     */
    public class LocalEngineInstaller : GLib.Object {
        private static LocalEngineInstaller? _instance = null;
        private Gee.HashSet<string> active_installs = new Gee.HashSet<string> ();

        public signal void progress_updated (string engine_id, string message, double fraction);
        public signal void engine_state_changed (string engine_id, bool installed);

        public static LocalEngineInstaller get_default () {
            if (_instance == null) {
                _instance = new LocalEngineInstaller ();
            }
            return _instance;
        }

        public static bool is_flatpak () {
            string? fid = GLib.Environment.get_variable ("FLATPAK_ID");
            return (fid != null && fid.length > 0) || GLib.FileUtils.test ("/.flatpak-info", GLib.FileTest.EXISTS);
        }

        public static bool is_snap () {
            string? snap = GLib.Environment.get_variable ("SNAP");
            return snap != null && snap.length > 0;
        }

        public static string get_sandbox_label () {
            if (is_flatpak ()) return "Flatpak Sandbox";
            if (is_snap ()) return "Snap Strict Sandbox";
            return "Host Environment";
        }

        public static string get_engines_root () {
            return GLib.Path.build_filename (Environment.get_user_data_dir (), "imladris", "engines");
        }

        public static string get_engine_dir (string engine_id) {
            return GLib.Path.build_filename (get_engines_root (), engine_id);
        }

        public static Gee.ArrayList<LocalEngineSpec> get_specs () {
            var list = new Gee.ArrayList<LocalEngineSpec> ();
            list.add (new LocalEngineSpec (
                "sulimo",
                "Sulimo Engine (Elrond Mini & Standard)",
                "Built-in zero-overhead AVX2/Vulkan engine. Download Elrond Mini or Standard from GitHub.",
                "builtin", "", 0, "sulimo-opt"
            ));
            list.add (new LocalEngineSpec (
                "colibri",
                "Colibrì Local Engine",
                "Lightweight OpenAI-compatible local inference server (port 11435).",
                "python_venv", "colibri-ai uvicorn fastapi", 11435, "colibri-server"
            ));
            list.add (new LocalEngineSpec (
                "airllm",
                "AirLLM Local Engine",
                "Layer-wise memory-frugal inference for large models on limited RAM/VRAM (port 11436).",
                "python_venv", "airllm transformers accelerate", 11436, "airllm-server"
            ));
            list.add (new LocalEngineSpec (
                "unsloth",
                "Unsloth Local Engine",
                "High-throughput quantized inference & fine-tuned GGUF/LoRA runner (port 11437).",
                "python_venv", "unsloth", 11437, "unsloth-server"
            ));
            list.add (new LocalEngineSpec (
                "huggingface",
                "HuggingFace Local Engine",
                "Transformers + Accelerate local OpenAI-compatible runtime (port 11438).",
                "python_venv", "transformers accelerate huggingface_hub uvicorn fastapi", 11438, "hf-server"
            ));
            list.add (new LocalEngineSpec (
                "lm_studio",
                "LM Studio",
                "Desktop local LLM server (connects on localhost:1234).",
                "external", "https://lmstudio.ai", 1234, "lms"
            ));
            list.add (new LocalEngineSpec (
                "hermes",
                "Hermes Agent Harness",
                "Local Hermes autonomous coding & research agent CLI.",
                "python_venv", "hermes-agent", 0, "hermes"
            ));
            list.add (new LocalEngineSpec (
                "pi_agent",
                "Pi Agent Harness",
                "Lightweight Pi terminal coding agent harness (@mariozechner/pi-coding-agent).",
                "npm", "@mariozechner/pi-coding-agent", 0, "pi"
            ));
            list.add (new LocalEngineSpec (
                "antigravity",
                "Antigravity (agy Harness)",
                "Host or sandboxed agy CLI agent harness.",
                "external", "agy", 0, "agy"
            ));
            return list;
        }

        public static LocalEngineSpec? find_spec (string engine_id) {
            foreach (var s in get_specs ()) {
                if (s.id == engine_id) return s;
            }
            return null;
        }

        public static string? find_installed_binary (string engine_id) {
            var spec = find_spec (engine_id);
            if (spec == null) return null;
            if (spec.kind == "builtin") return "builtin://sulimo";

            string eng_dir = get_engine_dir (engine_id);
            string venv_py = GLib.Path.build_filename (eng_dir, "venv", "bin", "python3");
            string venv_bin = GLib.Path.build_filename (eng_dir, "venv", "bin", spec.binary_name);
            string npm_bin = GLib.Path.build_filename (eng_dir, "npm", "bin", spec.binary_name);
            string marker = GLib.Path.build_filename (eng_dir, ".installed");

            if (GLib.FileUtils.test (venv_bin, GLib.FileTest.IS_EXECUTABLE)) return venv_bin;
            if (GLib.FileUtils.test (npm_bin, GLib.FileTest.IS_EXECUTABLE)) return npm_bin;
            if (GLib.FileUtils.test (marker, GLib.FileTest.IS_REGULAR) &&
                GLib.FileUtils.test (venv_py, GLib.FileTest.IS_EXECUTABLE)) {
                return venv_py;
            }

            return GLib.Environment.find_program_in_path (spec.binary_name);
        }

        public static bool is_installed (string engine_id) {
            return find_installed_binary (engine_id) != null;
        }

        public async bool install_engine_async (string engine_id, Cancellable? cancellable = null) throws GLib.Error {
            if (SettingsManager.get_default ().is_airgapped ()) {
                throw new GLib.IOError.PERMISSION_DENIED (
                    "Air-Gapped Mode is enabled: engine installation is blocked."
                );
            }
            var spec = find_spec (engine_id);
            if (spec == null) {
                throw new GLib.IOError.NOT_FOUND ("Unknown engine: %s".printf (engine_id));
            }
            if (spec.kind == "builtin") {
                progress_updated (engine_id, "Sulimo engine is built into Imladris.", 1.0);
                engine_state_changed (engine_id, true);
                return true;
            }
            if (spec.kind == "external") {
                progress_updated (engine_id, "Checking %s on PATH...".printf (spec.name), 1.0);
                bool found = is_installed (engine_id);
                engine_state_changed (engine_id, found);
                return found;
            }

            if (active_installs.contains (engine_id)) {
                throw new GLib.IOError.BUSY ("Installation for %s is already in progress.".printf (spec.name));
            }
            active_installs.add (engine_id);
            try {
                string eng_dir = get_engine_dir (engine_id);
                GLib.DirUtils.create_with_parents (eng_dir, 0755);

                if (spec.kind == "python_venv") {
                    return yield install_python_venv_async (spec, eng_dir, cancellable);
                }
                if (spec.kind == "npm") {
                    return yield install_npm_async (spec, eng_dir, cancellable);
                }
                return false;
            } finally {
                active_installs.remove (engine_id);
            }
        }

        private async bool install_python_venv_async (LocalEngineSpec spec, string eng_dir, Cancellable? cancellable) throws GLib.Error {
            string? py = GLib.Environment.find_program_in_path ("python3");
            if (py == null) {
                throw new GLib.IOError.NOT_FOUND ("python3 was not found in %s.".printf (get_sandbox_label ()));
            }

            string venv_dir = GLib.Path.build_filename (eng_dir, "venv");
            string venv_pip = GLib.Path.build_filename (venv_dir, "bin", "pip");

            if (!GLib.FileUtils.test (venv_pip, GLib.FileTest.IS_EXECUTABLE)) {
                progress_updated (spec.id, "Creating sandboxed Python environment...", 0.2);
                yield run_cmd_async ({ py, "-m", "venv", venv_dir }, eng_dir, cancellable);
            }

            progress_updated (spec.id, "Installing %s packages...".printf (spec.name), 0.55);
            var argv = new Gee.ArrayList<string> ();
            argv.add (venv_pip);
            argv.add ("install");
            argv.add ("--upgrade");
            foreach (string pkg in spec.package_spec.split (" ")) {
                string clean = pkg.strip ();
                if (clean.length > 0) argv.add (clean);
            }
            yield run_cmd_async (argv.to_array (), eng_dir, cancellable);

            string marker = GLib.Path.build_filename (eng_dir, ".installed");
            GLib.FileUtils.set_contents (marker, "%s\n".printf (spec.id));
            progress_updated (spec.id, "%s installed in %s.".printf (spec.name, get_sandbox_label ()), 1.0);
            engine_state_changed (spec.id, true);
            return true;
        }

        private async bool install_npm_async (LocalEngineSpec spec, string eng_dir, Cancellable? cancellable) throws GLib.Error {
            string? npm = GLib.Environment.find_program_in_path ("npm");
            if (npm == null) {
                throw new GLib.IOError.NOT_FOUND ("npm was not found in %s.".printf (get_sandbox_label ()));
            }

            string npm_prefix = GLib.Path.build_filename (eng_dir, "npm");
            GLib.DirUtils.create_with_parents (npm_prefix, 0755);

            progress_updated (spec.id, "Installing %s via npm...".printf (spec.name), 0.5);
            yield run_cmd_async ({ npm, "install", "--prefix", npm_prefix, spec.package_spec }, eng_dir, cancellable);

            string marker = GLib.Path.build_filename (eng_dir, ".installed");
            GLib.FileUtils.set_contents (marker, "%s\n".printf (spec.id));
            progress_updated (spec.id, "%s installed in %s.".printf (spec.name, get_sandbox_label ()), 1.0);
            engine_state_changed (spec.id, true);
            return true;
        }

        private async void run_cmd_async (string[] argv, string cwd, Cancellable? cancellable) throws GLib.Error {
            var launcher = new GLib.SubprocessLauncher (
                GLib.SubprocessFlags.STDOUT_PIPE | GLib.SubprocessFlags.STDERR_PIPE
            );
            launcher.set_cwd (cwd);
            var proc = launcher.spawnv (argv);
            string stdout_buf = "";
            string stderr_buf = "";
            yield proc.communicate_utf8_async (null, cancellable, out stdout_buf, out stderr_buf);
            if (!proc.get_successful ()) {
                string err_detail = stderr_buf.strip ();
                if (err_detail.length > 300) {
                    err_detail = err_detail.substring (err_detail.length - 300);
                }
                throw new GLib.IOError.FAILED (
                    "Installer failed (exit %d): %s".printf (proc.get_exit_status (), err_detail)
                );
            }
        }
    }
}
