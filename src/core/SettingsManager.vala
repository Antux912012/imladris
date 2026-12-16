// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;

namespace Imladris.Core {

    public enum AppTheme {
        SYSTEM,
        LIGHT,
        DARK,
        EYE_FRIENDLY;

        public string to_string_id () {
            switch (this) {
                case SYSTEM: return "system";
                case LIGHT: return "light";
                case DARK: return "dark";
                case EYE_FRIENDLY: return "eye-friendly";
                default: return "system";
            }
        }

        public static AppTheme from_string_id (string id) {
            switch (id) {
                case "system": return SYSTEM;
                case "light": return LIGHT;
                case "dark": return DARK;
                case "eye-friendly":
                case "sepia": return EYE_FRIENDLY;
                default: return SYSTEM;
            }
        }

        public string get_display_name () {
            switch (this) {
                case SYSTEM: return "System Theme";
                case LIGHT: return "Light";
                case DARK: return "Dark";
                case EYE_FRIENDLY: return "Eye Friendly";
                default: return "System Theme";
            }
        }
    }

    public enum AiAssistanceLevel {
        LOW = 0,
        MEDIUM = 1,
        HIGH = 2;

        public int get_context_size () {
            switch (this) {
                case LOW: return 2048;
                case MEDIUM: return 4096;
                case HIGH: return 8192;
                default: return 4096;
            }
        }

        public int get_max_tokens () {
            switch (this) {
                case LOW: return 128;
                case MEDIUM: return 256;
                case HIGH: return 512;
                default: return 256;
            }
        }

        public uint get_debounce_ms () {
            switch (this) {
                case LOW: return 0;      // On-demand only
                case MEDIUM: return 600; // 600ms pause
                case HIGH: return 280;   // 280ms proactive copilot
                default: return 600;
            }
        }

        public string to_string () {
            switch (this) {
                case LOW: return "Low";
                case MEDIUM: return "Medium";
                case HIGH: return "High";
                default: return "Medium";
            }
        }
    }

    public enum ElrondBackend {
        VULKAN = 0,
        CUDA = 1;

        public string to_string_id () {
            switch (this) {
                case CUDA: return "cuda";
                default: return "vulkan";
            }
        }

        public string get_display_name () {
            switch (this) {
                case CUDA: return "NVIDIA CUDA";
                default: return "Vulkan / Universal GPU";
            }
        }
    }

    public enum ElrondComputeMode {
        AUTO = 0,
        VULKAN = 1,
        CPU = 2;

        public string to_string_id () {
            switch (this) {
                case VULKAN: return "vulkan";
                case CPU: return "cpu";
                default: return "auto";
            }
        }

        public static ElrondComputeMode from_string_id (string id) {
            switch (id.down ()) {
                case "vulkan": return VULKAN;
                case "cpu": return CPU;
                default: return AUTO;
            }
        }

        public string get_display_name () {
            switch (this) {
                case VULKAN: return "Vulkan GPU";
                case CPU: return "CPU Only";
                default: return "Auto";
            }
        }
    }

    public enum RuntimeExecutionScope {
        IN_SANDBOX_FIRST = 0,
        PREFER_HOST = 1;

        public string to_string_id () {
            return (this == PREFER_HOST) ? "host" : "sandbox";
        }

        public static RuntimeExecutionScope from_string_id (string id) {
            return (id.down () == "host") ? PREFER_HOST : IN_SANDBOX_FIRST;
        }
    }

    public enum PreviewBackend {
        WEBKIT_HTML = 0,
        NATIVE_GTK_PANGO = 1,
        CAIRO_PDF_PAGES = 2;

        public string get_display_name () {
            switch (this) {
                case NATIVE_GTK_PANGO: return "Native GTK4 / Pango";
                case CAIRO_PDF_PAGES:  return "Native PDF Pages (Cairo)";
                default:               return "WebKitGTK 6.0 (HTML5)";
            }
        }
    }

    /**
     * Hardware Renderer Backend for GTK4 GSK and GtkSourceView 5 Editor Canvas.
     */
    public enum GpuRendererBackend {
        AUTO_GPU = 0,
        OPENGL = 1,
        VULKAN = 2,
        SOFTWARE_CAIRO = 3;

        public string to_gsk_env () {
            switch (this) {
                case VULKAN: return "vulkan";
                case SOFTWARE_CAIRO: return "cairo";
                case OPENGL:
                case AUTO_GPU:
                default:
                    uint minor = Gtk.get_minor_version ();
                    return (minor >= 14 && minor < 18) ? "ngl" : "gl";
            }
        }

        public string get_badge_label (bool hw_enabled) {
            if (!hw_enabled || this == SOFTWARE_CAIRO) {
                return "CPU: Cairo";
            }
            switch (this) {
                case VULKAN: return "GPU: Vulkan";
                case OPENGL: return "GPU: OpenGL";
                case AUTO_GPU:
                default:
                    string? env = GLib.Environment.get_variable ("GSK_RENDERER");
                    if (env != null && env.down () == "vulkan") return "GPU: Vulkan";
                    return "GPU: OpenGL";
            }
        }
    }

    /**
     * Animation and Input Physics Mode inspired by Alacritty and PuTTY terminals.
     */
    public enum AnimationPhysicsMode {
        ALACRITTY_CRISP = 0,
        PUTTY_INSTANT = 1,
        ADWAITA_SMOOTH = 2;

        public uint get_revealer_duration_ms () {
            switch (this) {
                case PUTTY_INSTANT: return 0;
                case ADWAITA_SMOOTH: return 180;
                case ALACRITTY_CRISP:
                default: return 65;
            }
        }

        public uint get_stack_duration_ms () {
            switch (this) {
                case PUTTY_INSTANT: return 0;
                case ADWAITA_SMOOTH: return 150;
                case ALACRITTY_CRISP:
                default: return 50;
            }
        }
    }

    public enum ElrondMode {
        AUTO_DETECT = 0,
        SULIMO = 1,
        LM_STUDIO = 2,
        COLIBRI = 3,
        AIRLLM = 4,
        UNSLOTH = 5,
        HUGGINGFACE = 6,
        ANTIGRAVITY = 7,
        HERMES = 8,
        PI_AGENT = 9,
        CUSTOM = 10;

        public string to_string_id () {
            switch (this) {
                case SULIMO: return "sulimo";
                case LM_STUDIO: return "lm_studio";
                case COLIBRI: return "colibri";
                case AIRLLM: return "airllm";
                case UNSLOTH: return "unsloth";
                case HUGGINGFACE: return "huggingface";
                case ANTIGRAVITY: return "antigravity";
                case HERMES: return "hermes";
                case PI_AGENT: return "pi_agent";
                case CUSTOM: return "custom";
                default: return "auto";
            }
        }

        public static ElrondMode from_string_id (string id) {
            switch (id.down ()) {
                case "sulimo":
                case "managed_llama":
                    return SULIMO;
                case "lm_studio":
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
                case "agy":
                case "antigravity":
                    return ANTIGRAVITY;
                case "hermes":
                    return HERMES;
                case "pi_agent":
                case "piagent":
                case "pi":
                    return PI_AGENT;
                case "custom":
                    return CUSTOM;
                default:
                    return AUTO_DETECT;
            }
        }

        public string get_display_name () {
            switch (this) {
                case AUTO_DETECT: return "Auto-Detect Local AI (Recommended)";
                case SULIMO: return "Sulimo In-Process Engine (Elrond Mini & Standard)";
                case LM_STUDIO: return "LM Studio (localhost:1234)";
                case COLIBRI: return "Colibrì Local Engine (localhost:11435)";
                case AIRLLM: return "AirLLM Local Engine (localhost:11436)";
                case UNSLOTH: return "Unsloth Local Engine (localhost:11437)";
                case HUGGINGFACE: return "HuggingFace Local Engine (localhost:11438)";
                case ANTIGRAVITY: return "Antigravity CLI (agy Agent Harness)";
                case HERMES: return "Hermes Agent Harness";
                case PI_AGENT: return "Pi Agent Harness";
                case CUSTOM: return "Custom Local Server";
                default: return "Auto-Detect Local AI";
            }
        }
    }

    public enum SidePanelPosition {
        RIGHT = 0,
        LEFT = 1;

        public string to_string_id () {
            switch (this) {
                case LEFT: return "left";
                default: return "right";
            }
        }

        public static SidePanelPosition from_string_id (string id) {
            switch (id.down ()) {
                case "left": return LEFT;
                default: return RIGHT;
            }
        }

        public string get_display_name () {
            switch (this) {
                case LEFT: return "Left";
                default: return "Right";
            }
        }
    }

    /**
     * Standard GNOME default system accent colors introduced in GNOME 47 / Libadwaita 1.6.
     */
    public enum GnomeAccent {
        BLUE,
        TEAL,
        GREEN,
        YELLOW,
        ORANGE,
        RED,
        PINK,
        PURPLE,
        SLATE;

        public string to_string_id () {
            switch (this) {
                case BLUE: return "blue";
                case TEAL: return "teal";
                case GREEN: return "green";
                case YELLOW: return "yellow";
                case ORANGE: return "orange";
                case RED: return "red";
                case PINK: return "pink";
                case PURPLE: return "purple";
                case SLATE: return "slate";
                default: return "blue";
            }
        }

        public static GnomeAccent from_string_id (string id) {
            switch (id.down ()) {
                case "blue": return BLUE;
                case "teal": return TEAL;
                case "green": return GREEN;
                case "yellow": return YELLOW;
                case "orange": return ORANGE;
                case "red": return RED;
                case "pink": return PINK;
                case "purple": return PURPLE;
                case "slate": return SLATE;
                default: return BLUE;
            }
        }

        public string get_display_name () {
            switch (this) {
                case BLUE: return "Blue";
                case TEAL: return "Teal";
                case GREEN: return "Green";
                case YELLOW: return "Yellow";
                case ORANGE: return "Orange";
                case RED: return "Red";
                case PINK: return "Pink";
                case PURPLE: return "Purple";
                case SLATE: return "Slate";
                default: return "Blue";
            }
        }

        public string get_hex_color () {
            switch (this) {
                case BLUE: return "#3584e4";
                case TEAL: return "#2190a4";
                case GREEN: return "#3a944a";
                case YELLOW: return "#c88800";
                case ORANGE: return "#ed5b00";
                case RED: return "#e62d42";
                case PINK: return "#d56199";
                case PURPLE: return "#9141ac";
                case SLATE: return "#6f8396";
                default: return "#3584e4";
            }
        }
    }

    /**
     * Persistent user preferences backed by GSettings. If the schema is not
     * installed (e.g. running straight from a build tree), it degrades to an
     * in-memory value instead of aborting the application.
     */
    public class SettingsManager : GLib.Object {
        public const string SCHEMA_ID = "io.github.Antux912012.Imladris";

        private static SettingsManager? _instance = null;
        private GLib.Settings? gsettings = null;
        private GLib.Settings? gnome_interface_settings = null;
        private bool _hw_fallback = true;
        private AppTheme _theme_fallback = AppTheme.SYSTEM;
        private GnomeAccent _accent_fallback = GnomeAccent.BLUE;
        private string _color_palette = "adwaita";
        private bool _review_sidebar_on_left = false;
        private Gtk.CssProvider? accent_css_provider = null;
        private Gtk.CssProvider? palette_css_provider = null;

        public signal void hardware_acceleration_changed (bool enabled);
        public signal void theme_changed (AppTheme theme);
        public signal void accent_color_changed (GnomeAccent accent);
        public signal void color_palette_changed (string palette_id);
        public signal void ai_settings_changed ();
        public signal void physics_changed ();
        public signal void ui_settings_changed ();
        public signal void preview_backend_changed (PreviewBackend backend);

        private PreviewBackend _preview_backend = PreviewBackend.WEBKIT_HTML;

        private bool _elrond_enabled = false;
        private bool _elrond_auto_optimize = true;
        private ElrondComputeMode _elrond_compute_mode = ElrondComputeMode.AUTO;
        private KernelOption _preferred_kernel = KernelOption.AUTO;
        private string _preferred_env_path = "";
        private RuntimeExecutionScope _runtime_scope = RuntimeExecutionScope.IN_SANDBOX_FIRST;
        private AiAssistanceLevel _elrond_level = AiAssistanceLevel.MEDIUM;
        private ElrondBackend _elrond_backend = ElrondBackend.VULKAN;
        private ElrondMode _elrond_mode = ElrondMode.AUTO_DETECT;
        private string _custom_local_endpoint = "http://127.0.0.1:8080/v1";
        private string _active_model_name = "Qwen2.5-Coder-3B";
        private string _managed_model_path = "";
        private bool _inline_completion_enabled = true;
        private bool _code_intellisense_enabled = true;
        private bool _auto_close_brackets = true;
        private SidePanelPosition _chat_panel_position = SidePanelPosition.RIGHT;
        private string _custom_model_path = "";
        private GpuRendererBackend _gpu_backend = GpuRendererBackend.AUTO_GPU;
        private AnimationPhysicsMode _animation_physics = AnimationPhysicsMode.ALACRITTY_CRISP;
        private bool _steady_cursor = true;
        private bool _show_ribbon_toolbar = true;
        private bool _show_status_bar = true;
        private int _default_zoom_percent = 100;
        private bool _onboarding_tour_completed = false;
        private bool _airgapped_mode = false;
        private bool _phi_data_lock = false;
        private bool _airgapped_policy_locked = false;
        private bool _phi_policy_locked = false;
        private KeyFile config_keyfile = new KeyFile ();
        private string config_ini_path = "";

        public bool airgapped_policy_locked {
            get { return _airgapped_policy_locked; }
        }

        public bool phi_policy_locked {
            get { return _phi_policy_locked; }
        }

        public bool airgapped_mode {
            get { return _airgapped_policy_locked ? true : _airgapped_mode; }
            set {
                if (_airgapped_policy_locked) {
                    return;
                }
                if (_airgapped_mode != value) {
                    _airgapped_mode = value;
                    GLib.Environment.set_variable ("IMLADRIS_AIRGAPPED", value ? "1" : "0", true);
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public bool phi_data_lock {
            get { return _phi_policy_locked ? true : _phi_data_lock; }
            set {
                if (_phi_policy_locked) {
                    return;
                }
                if (_phi_data_lock != value) {
                    _phi_data_lock = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public bool elrond_enabled {
            get { return _elrond_enabled; }
            set {
                if (_elrond_enabled != value) {
                    _elrond_enabled = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public bool elrond_auto_optimize {
            get {
                if (gsettings != null && gsettings.settings_schema.has_key ("elrond-auto-optimize")) {
                    return gsettings.get_boolean ("elrond-auto-optimize");
                }
                return _elrond_auto_optimize;
            }
            set {
                bool current = elrond_auto_optimize;
                _elrond_auto_optimize = value;
                if (gsettings != null && gsettings.settings_schema.has_key ("elrond-auto-optimize")) {
                    gsettings.set_boolean ("elrond-auto-optimize", value);
                }
                if (current != value) {
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public ElrondComputeMode elrond_compute_mode {
            get {
                if (gsettings != null && gsettings.settings_schema.has_key ("elrond-compute-mode")) {
                    return ElrondComputeMode.from_string_id (gsettings.get_string ("elrond-compute-mode"));
                }
                return _elrond_compute_mode;
            }
            set {
                ElrondComputeMode current = elrond_compute_mode;
                _elrond_compute_mode = value;
                if (gsettings != null && gsettings.settings_schema.has_key ("elrond-compute-mode")) {
                    gsettings.set_string ("elrond-compute-mode", value.to_string_id ());
                }
                if (current != value) {
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public KernelOption preferred_kernel {
            get { return _preferred_kernel; }
            set {
                if (_preferred_kernel != value) {
                    _preferred_kernel = value;
                    save_ini ();
                    ui_settings_changed ();
                }
            }
        }

        public string preferred_env_path {
            get { return _preferred_env_path; }
            set {
                if (_preferred_env_path != value) {
                    _preferred_env_path = value;
                    save_ini ();
                    ui_settings_changed ();
                }
            }
        }

        public RuntimeExecutionScope runtime_scope {
            get { return _runtime_scope; }
            set {
                if (_runtime_scope != value) {
                    _runtime_scope = value;
                    HostBridge.prefer_host_runtimes = !HostBridge.is_flatpak () && (value == RuntimeExecutionScope.PREFER_HOST);
                    PlatformUtils.clear_caches ();
                    save_ini ();
                    ui_settings_changed ();
                }
            }
        }

        public ElrondBackend elrond_backend {
            get { return _elrond_backend; }
            set {
                if (_elrond_backend != value) {
                    _elrond_backend = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public ElrondMode elrond_mode {
            get { return _elrond_mode; }
            set {
                if (_elrond_mode != value) {
                    _elrond_mode = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public string custom_local_endpoint {
            get { return _custom_local_endpoint; }
            set {
                if (_custom_local_endpoint != value) {
                    _custom_local_endpoint = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public AiAssistanceLevel elrond_level {
            get { return _elrond_level; }
            set {
                if (_elrond_level != value) {
                    _elrond_level = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public string active_model_name {
            get { return _active_model_name; }
            set {
                if (_active_model_name != value) {
                    _active_model_name = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public string managed_model_path {
            get { return _managed_model_path; }
            set {
                if (_managed_model_path != value) {
                    _managed_model_path = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public bool inline_completion_enabled {
            get { return _inline_completion_enabled; }
            set {
                if (_inline_completion_enabled != value) {
                    _inline_completion_enabled = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public bool code_intellisense_enabled {
            get { return _code_intellisense_enabled; }
            set {
                if (_code_intellisense_enabled != value) {
                    _code_intellisense_enabled = value;
                    save_ini ();
                }
            }
        }

        public bool auto_close_brackets {
            get { return _auto_close_brackets; }
            set {
                if (_auto_close_brackets != value) {
                    _auto_close_brackets = value;
                    save_ini ();
                }
            }
        }

        public SidePanelPosition chat_panel_position {
            get { return _chat_panel_position; }
            set {
                if (_chat_panel_position != value) {
                    _chat_panel_position = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public string custom_model_path {
            get { return _custom_model_path; }
            set {
                if (_custom_model_path != value) {
                    _custom_model_path = value;
                    save_ini ();
                    ai_settings_changed ();
                }
            }
        }

        public bool show_ribbon_toolbar {
            get { return _show_ribbon_toolbar; }
            set {
                if (_show_ribbon_toolbar != value) {
                    _show_ribbon_toolbar = value;
                    save_ini ();
                    ui_settings_changed ();
                }
            }
        }

        public bool show_status_bar {
            get { return _show_status_bar; }
            set {
                if (_show_status_bar != value) {
                    _show_status_bar = value;
                    save_ini ();
                    ui_settings_changed ();
                }
            }
        }

        public int default_zoom_percent {
            get { return _default_zoom_percent; }
            set {
                int clamped = value.clamp (50, 200);
                if (_default_zoom_percent != clamped) {
                    _default_zoom_percent = clamped;
                    save_ini ();
                    ui_settings_changed ();
                }
            }
        }

        public bool onboarding_tour_completed {
            get { return _onboarding_tour_completed; }
            set {
                if (_onboarding_tour_completed != value) {
                    _onboarding_tour_completed = value;
                    save_ini ();
                }
            }
        }

        public bool hardware_acceleration_enabled {
            get { return gsettings != null ? gsettings.get_boolean ("hw-acceleration") : _hw_fallback; }
            set {
                _hw_fallback = value;
                if (gsettings != null) {
                    gsettings.set_boolean ("hw-acceleration", value);
                }
                save_ini ();
                apply_physics ();
                hardware_acceleration_changed (value);
                physics_changed ();
            }
        }

        public GpuRendererBackend gpu_backend {
            get { return _gpu_backend; }
            set {
                if (_gpu_backend != value) {
                    _gpu_backend = value;
                    save_ini ();
                    apply_physics ();
                    physics_changed ();
                }
            }
        }

        public AnimationPhysicsMode animation_physics {
            get { return _animation_physics; }
            set {
                if (_animation_physics != value) {
                    _animation_physics = value;
                    save_ini ();
                    apply_physics ();
                    physics_changed ();
                }
            }
        }

        public bool steady_cursor {
            get { return _steady_cursor; }
            set {
                if (_steady_cursor != value) {
                    _steady_cursor = value;
                    save_ini ();
                    apply_physics ();
                    physics_changed ();
                }
            }
        }

        public PreviewBackend preview_backend {
            get { return _preview_backend; }
            set {
                if (_preview_backend != value) {
                    _preview_backend = value;
                    save_ini ();
                    preview_backend_changed (value);
                }
            }
        }

        public AppTheme app_theme {
            get {
                if (gsettings != null) {
                    return AppTheme.from_string_id (gsettings.get_string ("theme"));
                }
                return _theme_fallback;
            }
            set {
                if (gsettings != null) {
                    gsettings.set_string ("theme", value.to_string_id ());
                } else if (_theme_fallback != value) {
                    _theme_fallback = value;
                    theme_changed (value);
                }
                apply_theme (value);
            }
        }

        public GnomeAccent accent_color {
            get {
                if (gsettings != null && gsettings.settings_schema.has_key ("accent-color")) {
                    string val = gsettings.get_string ("accent-color");
                    if (val.length > 0) {
                        return GnomeAccent.from_string_id (val);
                    }
                }
                if (gnome_interface_settings != null && gnome_interface_settings.settings_schema.has_key ("accent-color")) {
                    string sys_val = gnome_interface_settings.get_string ("accent-color");
                    if (sys_val.length > 0) {
                        return GnomeAccent.from_string_id (sys_val);
                    }
                }
                return _accent_fallback;
            }
            set {
                if (gsettings != null && gsettings.settings_schema.has_key ("accent-color")) {
                    gsettings.set_string ("accent-color", value.to_string_id ());
                }
                if (gnome_interface_settings != null
                    && gnome_interface_settings.settings_schema.has_key ("accent-color")
                    && gnome_interface_settings.is_writable ("accent-color")) {
                    gnome_interface_settings.set_string ("accent-color", value.to_string_id ());
                }
                if (_accent_fallback != value) {
                    _accent_fallback = value;
                }
                apply_accent_color (value);
            }
        }

        public string color_palette {
            get { return _color_palette; }
            set {
                string normalized = (value != null && value.length > 0) ? value : "adwaita";
                if (_color_palette != normalized) {
                    _color_palette = normalized;
                    apply_palette (normalized);
                    color_palette_changed (normalized);
                    save_ini ();
                }
            }
        }

        public bool review_sidebar_on_left {
            get { return _review_sidebar_on_left; }
            set { _review_sidebar_on_left = value; }
        }

        private SettingsManager () {
            var source = GLib.SettingsSchemaSource.get_default ();
            if (source != null) {
                if (source.lookup (SCHEMA_ID, true) != null) {
                    gsettings = new GLib.Settings (SCHEMA_ID);
                    gsettings.changed["hw-acceleration"].connect (() => {
                        hardware_acceleration_changed (hardware_acceleration_enabled);
                    });
                    gsettings.changed["theme"].connect (() => {
                        apply_theme (app_theme);
                    });
                    if (gsettings.settings_schema.has_key ("accent-color")) {
                        gsettings.changed["accent-color"].connect (() => {
                            apply_accent_color (accent_color);
                        });
                    }
                    if (gsettings.settings_schema.has_key ("elrond-auto-optimize")) {
                        gsettings.changed["elrond-auto-optimize"].connect (() => {
                            ai_settings_changed ();
                        });
                    }
                    if (gsettings.settings_schema.has_key ("elrond-compute-mode")) {
                        gsettings.changed["elrond-compute-mode"].connect (() => {
                            ai_settings_changed ();
                        });
                    }
                } else {
                    GLib.debug ("GSettings schema %s not installed; preferences will not persist.", SCHEMA_ID);
                }

                if (source.lookup ("org.gnome.desktop.interface", true) != null) {
                    gnome_interface_settings = new GLib.Settings ("org.gnome.desktop.interface");
                    if (gnome_interface_settings.settings_schema.has_key ("accent-color")) {
                        string sys_accent = gnome_interface_settings.get_string ("accent-color");
                        if (sys_accent.length > 0) {
                            _accent_fallback = GnomeAccent.from_string_id (sys_accent);
                        }
                        gnome_interface_settings.changed["accent-color"].connect (() => {
                            var new_accent = GnomeAccent.from_string_id (gnome_interface_settings.get_string ("accent-color"));
                            if (_accent_fallback != new_accent) {
                                _accent_fallback = new_accent;
                                apply_accent_color (new_accent);
                            }
                        });
                    }
                }
            }

            load_ini ();
            load_enterprise_policy ();
        }

        public void reload_policy () {
            load_enterprise_policy ();
        }

        public bool is_airgapped () {
            return airgapped_mode || GLib.Environment.get_variable ("IMLADRIS_AIRGAPPED") == "1";
        }

        private string? resolve_policy_file_path () {
            if (HostBridge.is_flatpak ()) {
                string host_path = "/run/host/etc/imladris/policy.json";
                if (GLib.FileUtils.test (host_path, GLib.FileTest.EXISTS)) {
                    return host_path;
                }
            }
            string sys_path = "/etc/imladris/policy.json";
            if (GLib.FileUtils.test (sys_path, GLib.FileTest.EXISTS)) {
                return sys_path;
            }
            string? env_path = GLib.Environment.get_variable ("IMLADRIS_POLICY_FILE");
            if (env_path != null && env_path.strip () != "") {
                return env_path.strip ();
            }
            return null;
        }

        private void load_enterprise_policy () {
            _airgapped_policy_locked = false;
            _phi_policy_locked = false;
            string? path = resolve_policy_file_path ();
            if (path == null || !GLib.FileUtils.test (path, GLib.FileTest.EXISTS)) {
                return;
            }
            try {
                var parser = new Json.Parser ();
                parser.load_from_file (path);
                var root = parser.get_root ();
                if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                    return;
                }
                var obj = root.get_object ();
                if (obj.has_member ("airgapped_mode") && obj.get_boolean_member ("airgapped_mode")) {
                    _airgapped_mode = true;
                    _airgapped_policy_locked = true;
                    GLib.Environment.set_variable ("IMLADRIS_AIRGAPPED", "1", true);
                }
                if (obj.has_member ("phi_data_lock") && obj.get_boolean_member ("phi_data_lock")) {
                    _phi_data_lock = true;
                    _phi_policy_locked = true;
                }
            } catch (GLib.Error e) {
                GLib.warning ("Failed to parse enterprise policy %s: %s", path, e.message);
            }
            if (airgapped_mode) {
                GLib.Environment.set_variable ("IMLADRIS_AIRGAPPED", "1", true);
            }
        }

        /**
         * Strictly checks whether a URL targets localhost / loopback (no userinfo bypass).
         */
        public static bool is_local_url (string url) {
            try {
                var uri = GLib.Uri.parse (url.strip (), GLib.UriFlags.NONE);
                string? userinfo = uri.get_userinfo ();
                if (userinfo != null && userinfo.length > 0) {
                    return false;
                }
                string? host = uri.get_host ();
                if (host == null || host.length == 0) {
                    return false;
                }
                string h = host.down ();
                return h == "localhost" || h == "127.0.0.1" || h == "::1";
            } catch (GLib.Error e) {
                return false;
            }
        }

        private void load_ini () {
            string conf_dir = Path.build_filename (Environment.get_user_config_dir (), "imladris");
            DirUtils.create_with_parents (conf_dir, 0755);
            config_ini_path = Path.build_filename (conf_dir, "settings.ini");

            if (FileUtils.test (config_ini_path, FileTest.EXISTS)) {
                try {
                    config_keyfile.load_from_file (config_ini_path, KeyFileFlags.NONE);
                    if (config_keyfile.has_key ("ElrondAI", "enabled")) {
                        _elrond_enabled = config_keyfile.get_boolean ("ElrondAI", "enabled");
                    }
                    if (config_keyfile.has_key ("ElrondAI", "auto_optimize")) {
                        _elrond_auto_optimize = config_keyfile.get_boolean ("ElrondAI", "auto_optimize");
                    }
                    if (config_keyfile.has_key ("ElrondAI", "compute_mode")) {
                        _elrond_compute_mode = ElrondComputeMode.from_string_id (
                            config_keyfile.get_string ("ElrondAI", "compute_mode")
                        );
                    }
                    if (config_keyfile.has_key ("ElrondAI", "level")) {
                        _elrond_level = (AiAssistanceLevel) config_keyfile.get_integer ("ElrondAI", "level");
                    }
                    if (config_keyfile.has_key ("ElrondAI", "backend")) {
                        _elrond_backend = (ElrondBackend) config_keyfile.get_integer ("ElrondAI", "backend");
                    }
                    if (config_keyfile.has_key ("ElrondAI", "mode")) {
                        _elrond_mode = (ElrondMode) config_keyfile.get_integer ("ElrondAI", "mode");
                    }
                    if (config_keyfile.has_key ("ElrondAI", "custom_local_endpoint")) {
                        _custom_local_endpoint = config_keyfile.get_string ("ElrondAI", "custom_local_endpoint");
                    }
                    if (config_keyfile.has_key ("ElrondAI", "model_name")) {
                        _active_model_name = config_keyfile.get_string ("ElrondAI", "model_name");
                    }
                    if (config_keyfile.has_key ("ElrondAI", "managed_model_path")) {
                        _managed_model_path = config_keyfile.get_string ("ElrondAI", "managed_model_path");
                    }
                    if (config_keyfile.has_key ("ElrondAI", "inline_completion")) {
                        _inline_completion_enabled = config_keyfile.get_boolean ("ElrondAI", "inline_completion");
                    }
                    if (config_keyfile.has_key ("Editor", "code_intellisense")) {
                        _code_intellisense_enabled = config_keyfile.get_boolean ("Editor", "code_intellisense");
                    }
                    if (config_keyfile.has_key ("Editor", "auto_close_brackets")) {
                        _auto_close_brackets = config_keyfile.get_boolean ("Editor", "auto_close_brackets");
                    }
                    if (config_keyfile.has_key ("ElrondAI", "chat_panel_position")) {
                        string pos_str = config_keyfile.get_string ("ElrondAI", "chat_panel_position");
                        _chat_panel_position = SidePanelPosition.from_string_id (pos_str);
                    }
                    if (config_keyfile.has_key ("ElrondAI", "custom_model_path")) {
                        _custom_model_path = config_keyfile.get_string ("ElrondAI", "custom_model_path");
                    }
                    if (config_keyfile.has_key ("Hardware", "hw_acceleration")) {
                        _hw_fallback = config_keyfile.get_boolean ("Hardware", "hw_acceleration");
                    }
                    if (config_keyfile.has_key ("Hardware", "gpu_backend")) {
                        _gpu_backend = (GpuRendererBackend) config_keyfile.get_integer ("Hardware", "gpu_backend");
                    }
                    if (config_keyfile.has_key ("Hardware", "animation_physics")) {
                        _animation_physics = (AnimationPhysicsMode) config_keyfile.get_integer ("Hardware", "animation_physics");
                    }
                    if (config_keyfile.has_key ("Workspace", "show_ribbon_toolbar")) {
                        _show_ribbon_toolbar = config_keyfile.get_boolean ("Workspace", "show_ribbon_toolbar");
                    }
                    if (config_keyfile.has_key ("Workspace", "show_status_bar")) {
                        _show_status_bar = config_keyfile.get_boolean ("Workspace", "show_status_bar");
                    }
                    if (config_keyfile.has_key ("Workspace", "default_zoom_percent")) {
                        _default_zoom_percent = config_keyfile.get_integer ("Workspace", "default_zoom_percent").clamp (50, 200);
                    }
                    if (config_keyfile.has_key ("Workspace", "onboarding_tour_completed")) {
                        _onboarding_tour_completed = config_keyfile.get_boolean ("Workspace", "onboarding_tour_completed");
                    }
                    if (config_keyfile.has_key ("Workspace", "preview_backend")) {
                        int pb = config_keyfile.get_integer ("Workspace", "preview_backend").clamp (0, 2);
                        _preview_backend = (PreviewBackend) pb;
                    }
                    if (config_keyfile.has_key ("Hardware", "steady_cursor")) {
                        _steady_cursor = config_keyfile.get_boolean ("Hardware", "steady_cursor");
                    }
                    if (config_keyfile.has_key ("Security", "airgapped_mode")) {
                        _airgapped_mode = config_keyfile.get_boolean ("Security", "airgapped_mode");
                        if (_airgapped_mode) {
                            GLib.Environment.set_variable ("IMLADRIS_AIRGAPPED", "1", true);
                        }
                    }
                    if (config_keyfile.has_key ("Security", "phi_data_lock")) {
                        _phi_data_lock = config_keyfile.get_boolean ("Security", "phi_data_lock");
                    }
                    if (config_keyfile.has_key ("Appearance", "color_palette")) {
                        _color_palette = config_keyfile.get_string ("Appearance", "color_palette").strip ().down ();
                    }
                    if (config_keyfile.has_key ("Environment", "preferred_kernel")) {
                        _preferred_kernel = KernelOption.from_string_id (
                            config_keyfile.get_string ("Environment", "preferred_kernel")
                        );
                    }
                    if (config_keyfile.has_key ("Environment", "preferred_env_path")) {
                        _preferred_env_path = config_keyfile.get_string ("Environment", "preferred_env_path");
                    }
                    if (config_keyfile.has_key ("Environment", "runtime_scope")) {
                        _runtime_scope = RuntimeExecutionScope.from_string_id (
                            config_keyfile.get_string ("Environment", "runtime_scope")
                        );
                        HostBridge.prefer_host_runtimes = !HostBridge.is_flatpak () && (_runtime_scope == RuntimeExecutionScope.PREFER_HOST);
                    }
                } catch (Error e) {}
            }
        }

        private void save_ini () {
            if (config_ini_path == "") {
                string conf_dir = Path.build_filename (Environment.get_user_config_dir (), "imladris");
                DirUtils.create_with_parents (conf_dir, 0755);
                config_ini_path = Path.build_filename (conf_dir, "settings.ini");
            }
            try {
                config_keyfile.set_boolean ("ElrondAI", "enabled", _elrond_enabled);
                config_keyfile.set_boolean ("ElrondAI", "auto_optimize", _elrond_auto_optimize);
                config_keyfile.set_string ("ElrondAI", "compute_mode", _elrond_compute_mode.to_string_id ());
                config_keyfile.set_integer ("ElrondAI", "level", (int) _elrond_level);
                config_keyfile.set_integer ("ElrondAI", "backend", (int) _elrond_backend);
                config_keyfile.set_integer ("ElrondAI", "mode", (int) _elrond_mode);
                config_keyfile.set_string ("ElrondAI", "custom_local_endpoint", _custom_local_endpoint);
                config_keyfile.set_string ("ElrondAI", "model_name", _active_model_name);
                config_keyfile.set_string ("ElrondAI", "managed_model_path", _managed_model_path);
                config_keyfile.set_boolean ("ElrondAI", "inline_completion", _inline_completion_enabled);
                config_keyfile.set_boolean ("Editor", "code_intellisense", _code_intellisense_enabled);
                config_keyfile.set_boolean ("Editor", "auto_close_brackets", _auto_close_brackets);
                config_keyfile.set_string ("ElrondAI", "chat_panel_position", _chat_panel_position.to_string_id ());
                config_keyfile.set_string ("ElrondAI", "custom_model_path", _custom_model_path);
                config_keyfile.set_boolean ("Hardware", "hw_acceleration", hardware_acceleration_enabled);
                config_keyfile.set_integer ("Hardware", "gpu_backend", (int) _gpu_backend);
                config_keyfile.set_integer ("Hardware", "animation_physics", (int) _animation_physics);
                config_keyfile.set_boolean ("Hardware", "steady_cursor", _steady_cursor);
                config_keyfile.set_boolean ("Workspace", "show_ribbon_toolbar", _show_ribbon_toolbar);
                config_keyfile.set_boolean ("Workspace", "show_status_bar", _show_status_bar);
                config_keyfile.set_integer ("Workspace", "default_zoom_percent", _default_zoom_percent);
                config_keyfile.set_boolean ("Workspace", "onboarding_tour_completed", _onboarding_tour_completed);
                config_keyfile.set_integer ("Workspace", "preview_backend", (int) _preview_backend);
                config_keyfile.set_boolean ("Security", "airgapped_mode", _airgapped_mode);
                config_keyfile.set_boolean ("Security", "phi_data_lock", _phi_data_lock);
                config_keyfile.set_string ("Appearance", "color_palette", _color_palette);
                config_keyfile.set_string ("Environment", "preferred_kernel", _preferred_kernel.to_string_id ());
                config_keyfile.set_string ("Environment", "preferred_env_path", _preferred_env_path);
                config_keyfile.set_string ("Environment", "runtime_scope", _runtime_scope.to_string_id ());
                FileUtils.set_contents (config_ini_path, config_keyfile.to_data ());
            } catch (Error e) {}
        }

        /**
         * Applies Alacritty / PuTTY / Libadwaita animation physics, steady cursor settings,
         * and GPU-acceleration CSS classes to all open application windows.
         */
        public void apply_physics () {
            if (!Gtk.is_initialized ()) return;

            var gtk_settings = Gtk.Settings.get_default ();
            if (gtk_settings != null) {
                gtk_settings.gtk_cursor_blink = !_steady_cursor;
                gtk_settings.gtk_enable_animations = (_animation_physics != AnimationPhysicsMode.PUTTY_INSTANT);
            }

            var app = GLib.Application.get_default () as Gtk.Application;
            if (app != null) {
                bool hw_on = hardware_acceleration_enabled && (_gpu_backend != GpuRendererBackend.SOFTWARE_CAIRO);
                foreach (var win in app.get_windows ()) {
                    win.remove_css_class ("physics-alacritty");
                    win.remove_css_class ("physics-putty");
                    win.remove_css_class ("physics-adwaita");
                    win.remove_css_class ("gpu-accelerated");

                    if (hw_on) {
                        win.add_css_class ("gpu-accelerated");
                    }

                    switch (_animation_physics) {
                        case AnimationPhysicsMode.PUTTY_INSTANT:
                            win.add_css_class ("physics-putty");
                            break;
                        case AnimationPhysicsMode.ADWAITA_SMOOTH:
                            win.add_css_class ("physics-adwaita");
                            break;
                        case AnimationPhysicsMode.ALACRITTY_CRISP:
                        default:
                            win.add_css_class ("physics-alacritty");
                            break;
                    }
                }
            }
        }

        public string get_active_gpu_renderer_summary () {
            bool hw_on = hardware_acceleration_enabled && (_gpu_backend != GpuRendererBackend.SOFTWARE_CAIRO);
            string badge = _gpu_backend.get_badge_label (hw_on);
            string physics_name = "Alacritty Crisp (65ms)";
            if (_animation_physics == AnimationPhysicsMode.PUTTY_INSTANT) {
                physics_name = "PuTTY Instant (0ms)";
            } else if (_animation_physics == AnimationPhysicsMode.ADWAITA_SMOOTH) {
                physics_name = "Libadwaita Smooth (180ms)";
            }
            return @"$badge • $physics_name";
        }

        public void apply_theme (AppTheme theme) {
            if (Gtk.is_initialized ()) {
                if (palette_css_provider != null) {
                    palette_css_provider.load_from_string ("");
                }
                if (_color_palette != "adwaita") {
                    _color_palette = "adwaita";
                    color_palette_changed ("adwaita");
                }
                var style_mgr = Adw.StyleManager.get_default ();
                switch (theme) {
                    case AppTheme.SYSTEM:
                        style_mgr.color_scheme = Adw.ColorScheme.DEFAULT;
                        break;
                    case AppTheme.LIGHT:
                        style_mgr.color_scheme = Adw.ColorScheme.FORCE_LIGHT;
                        break;
                    case AppTheme.DARK:
                        style_mgr.color_scheme = Adw.ColorScheme.FORCE_DARK;
                        break;
                    case AppTheme.EYE_FRIENDLY:
                        style_mgr.color_scheme = Adw.ColorScheme.FORCE_LIGHT;
                        break;
                }

                var app = GLib.Application.get_default () as Gtk.Application;
                if (app != null) {
                    foreach (var win in app.get_windows ()) {
                        if (theme == AppTheme.EYE_FRIENDLY) {
                            win.add_css_class ("eye-friendly");
                        } else {
                            win.remove_css_class ("eye-friendly");
                        }
                    }
                }
            }
            theme_changed (theme);
        }

        public void apply_accent_color (GnomeAccent accent) {
            if (Gtk.is_initialized ()) {
                string hex = accent.get_hex_color ();
                string fg = (accent == GnomeAccent.YELLOW) ? "#1e1e1e" : "#ffffff";
                string css = """
                    :root {
                        --accent-color: %s;
                        --accent-bg-color: %s;
                        --accent-fg-color: %s;
                    }
                """.printf (hex, hex, fg);

                if (accent_css_provider == null) {
                    accent_css_provider = new Gtk.CssProvider ();
                    var display = Gdk.Display.get_default ();
                    if (display != null) {
                        add_css_provider_for_display (
                            display,
                            accent_css_provider,
                            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 10
                        );
                    }
                }

                accent_css_provider.load_from_string (css);
            }
            accent_color_changed (accent);
        }

        private static bool is_valid_hex_color (string raw) {
            string s = raw.strip ();
            if (!s.has_prefix ("#") || (s.length != 7 && s.length != 4)) return false;
            for (int i = 1; i < s.length; i++) {
                char c = s[i];
                if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) {
                    return false;
                }
            }
            return true;
        }

        public void apply_custom_theme_override (
            string accent_hex,
            bool is_dark,
            string window_bg,
            string view_bg,
            string header_bg,
            string fg
        ) {
            if (!Gtk.is_initialized ()) return;
            string safe_accent = accent_hex.strip ();
            if (!is_valid_hex_color (safe_accent)) return;
            string safe_wbg = is_valid_hex_color (window_bg) ? window_bg.strip () : (is_dark ? "#1e1e1e" : "#fafafa");
            string safe_vbg = is_valid_hex_color (view_bg) ? view_bg.strip () : (is_dark ? "#242424" : "#ffffff");
            string safe_hbg = is_valid_hex_color (header_bg) ? header_bg.strip () : (is_dark ? "#2a2a2a" : "#ebebeb");
            string safe_fg = is_valid_hex_color (fg) ? fg.strip () : (is_dark ? "#eeeeee" : "#2e3436");

            if (accent_css_provider == null) {
                accent_css_provider = new Gtk.CssProvider ();
                var display = Gdk.Display.get_default ();
                if (display != null) {
                    add_css_provider_for_display (
                        display,
                        accent_css_provider,
                        Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 10
                    );
                }
            }
            string accent_css = """
                @define-color accent_color %s;
                @define-color accent_bg_color %s;
                @define-color accent_fg_color #ffffff;
            """.printf (safe_accent, safe_accent);
            accent_css_provider.load_from_string (accent_css);

            if (palette_css_provider == null) {
                palette_css_provider = new Gtk.CssProvider ();
                var display = Gdk.Display.get_default ();
                if (display != null) {
                    add_css_provider_for_display (
                        display,
                        palette_css_provider,
                        Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 5
                    );
                }
            }

            Adw.StyleManager.get_default ().color_scheme = is_dark
                ? Adw.ColorScheme.FORCE_DARK
                : Adw.ColorScheme.FORCE_LIGHT;

            string css = """
                :root, window {
                    --window-bg-color: %s;
                    --window-fg-color: %s;
                    --view-bg-color: %s;
                    --view-fg-color: %s;
                    --headerbar-bg-color: %s;
                    --headerbar-fg-color: %s;
                    --card-bg-color: %s;
                    --card-fg-color: %s;
                    --popover-bg-color: %s;
                    --popover-fg-color: %s;
                    --dialog-bg-color: %s;
                    --dialog-fg-color: %s;
                    --sidebar-bg-color: %s;
                    --sidebar-fg-color: %s;
                }
                @define-color window_bg_color %s;
                @define-color window_fg_color %s;
                @define-color view_bg_color %s;
                @define-color view_fg_color %s;
                @define-color headerbar_bg_color %s;
                @define-color headerbar_fg_color %s;
                @define-color card_bg_color %s;
                @define-color popover_bg_color %s;
            """.printf (
                safe_wbg, safe_fg, safe_vbg, safe_fg, safe_hbg, safe_fg,
                safe_vbg, safe_fg, safe_vbg, safe_fg, safe_wbg, safe_fg, safe_hbg, safe_fg,
                safe_wbg, safe_fg, safe_vbg, safe_fg, safe_hbg, safe_fg, safe_vbg, safe_vbg
            );
            palette_css_provider.load_from_string (css);
        }

        public void apply_palette (string palette_id) {
            var pal = ThemePalettes.find_by_id (palette_id);
            if (Gtk.is_initialized ()) {
                if (palette_css_provider == null) {
                    palette_css_provider = new Gtk.CssProvider ();
                    var display = Gdk.Display.get_default ();
                    if (display != null) {
                        add_css_provider_for_display (
                            display,
                            palette_css_provider,
                            Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 5
                        );
                    }
                }

                if (pal == null || pal.is_default) {
                    palette_css_provider.load_from_string ("");
                    apply_theme (app_theme);
                } else {
                    var app = GLib.Application.get_default () as Gtk.Application;
                    if (app != null) {
                        foreach (var win in app.get_windows ()) {
                            win.remove_css_class ("eye-friendly");
                        }
                    }
                    Adw.StyleManager.get_default ().color_scheme = pal.is_dark
                        ? Adw.ColorScheme.FORCE_DARK
                        : Adw.ColorScheme.FORCE_LIGHT;
                    string css = """
                        :root, window {
                            --window-bg-color: %s;
                            --window-fg-color: %s;
                            --view-bg-color: %s;
                            --view-fg-color: %s;
                            --headerbar-bg-color: %s;
                            --headerbar-fg-color: %s;
                            --card-bg-color: %s;
                            --card-fg-color: %s;
                            --popover-bg-color: %s;
                            --popover-fg-color: %s;
                            --dialog-bg-color: %s;
                            --dialog-fg-color: %s;
                            --sidebar-bg-color: %s;
                            --sidebar-fg-color: %s;
                        }
                        @define-color window_bg_color %s;
                        @define-color window_fg_color %s;
                        @define-color view_bg_color %s;
                        @define-color view_fg_color %s;
                        @define-color headerbar_bg_color %s;
                        @define-color headerbar_fg_color %s;
                        @define-color card_bg_color %s;
                        @define-color popover_bg_color %s;
                    """.printf (
                        pal.window_bg, pal.window_fg,
                        pal.view_bg, pal.window_fg,
                        pal.header_bg, pal.window_fg,
                        pal.card_bg, pal.window_fg,
                        pal.card_bg, pal.window_fg,
                        pal.window_bg, pal.window_fg,
                        pal.header_bg, pal.window_fg,
                        pal.window_bg, pal.window_fg,
                        pal.view_bg, pal.window_fg,
                        pal.header_bg, pal.window_fg,
                        pal.card_bg, pal.card_bg
                    );
                    palette_css_provider.load_from_string (css);
                }
            }
            color_palette_changed (palette_id);
        }

        [CCode (cname = "gtk_style_context_add_provider_for_display", cheader_filename = "gtk/gtk.h")]
        public static extern void add_css_provider_for_display (Gdk.Display display, Gtk.StyleProvider provider, uint priority);

        public static SettingsManager get_default () {
            if (_instance == null) {
                _instance = new SettingsManager ();
            }
            return _instance;
        }
    }
}
