// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using Adw;
using Imladris.Core;

namespace Imladris.UI {

    public class AiSettingsDialog : Adw.PreferencesDialog {

        private AiConfigManager config_mgr;
        private Imladris.AI.LocalModelManager local_model_manager;
        private Gtk.ProgressBar? local_model_progress;
        private Adw.ActionRow? local_model_status;
        private Gtk.Button? local_model_download_button;
        private Gtk.Button? local_model_cancel_button;
        private Cancellable? local_model_cancellable;
        private ulong copilot_auth_hid = 0;

        public AiSettingsDialog () {
            Object (title: "AI Engine & Model Configuration");
            this.config_mgr = AiConfigManager.get_default ();
            this.local_model_manager = new Imladris.AI.LocalModelManager ();
            this.closed.connect (() => {
                if (local_model_cancellable != null) {
                    local_model_cancellable.cancel ();
                }
                if (copilot_auth_hid != 0) {
                    Imladris.AI.CopilotAuthService.get_default ().disconnect (copilot_auth_hid);
                    copilot_auth_hid = 0;
                }
            });

            setup_pages ();
        }

        private void setup_pages () {
            // ==========================================
            // Page 1: Frontier Cloud AI (Gemini, Claude, OpenAI, Cursor)
            // ==========================================
            var frontier_page = new Adw.PreferencesPage () {
                title = "Frontier AI",
                icon_name = "network-server-symbolic"
            };

            var generation_group = new Adw.PreferencesGroup () {
                title = "Generation Style",
                description = "Shared response detail and sampling settings for cloud and local AI."
            };
            var detail_options = new Gtk.StringList (null);
            detail_options.append ("Concise");
            detail_options.append ("Balanced");
            detail_options.append ("Detailed");
            var detail_row = new Adw.ComboRow () {
                title = "Response Detail",
                subtitle = "Controls how brief or thorough Elrond's answers should be.",
                model = detail_options,
                selected = (uint) config_mgr.response_detail
            };
            detail_row.notify["selected"].connect (() => {
                if (detail_row.selected <= (uint) AiResponseDetail.DETAILED) {
                    config_mgr.response_detail = (AiResponseDetail) detail_row.selected;
                }
            });
            generation_group.add (detail_row);

            var temperature_row = new Adw.ActionRow () {
                title = "Temperature",
                subtitle = "%.2f".printf (config_mgr.temperature)
            };
            var temperature_scale = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0.0, 2.0, 0.05) {
                valign = Gtk.Align.CENTER,
                width_request = 200,
                draw_value = false
            };
            temperature_scale.set_digits (2);
            temperature_scale.set_value (config_mgr.temperature);
            temperature_scale.value_changed.connect (() => {
                config_mgr.temperature = temperature_scale.get_value ();
                temperature_row.subtitle = "%.2f".printf (config_mgr.temperature);
            });
            temperature_row.add_suffix (temperature_scale);
            generation_group.add (temperature_row);
            frontier_page.add (generation_group);

            frontier_page.title = "Cloud & Harnesses";

            // --- OpenAI-Compatible API Group ---
            add_provider_config_group (
                frontier_page, AiProvider.OPENAI_COMPATIBLE,
                "OpenAI-Compatible API",
                "Connect to OpenAI, Google Gemini, DeepSeek, Kimi, Qwen, Groq, OpenRouter, or any /v1/chat/completions endpoint",
                true, true,
                "API Key",
                "Get OpenAI API Key", "Or paste your Gemini / DeepSeek / OpenRouter / custom key",
                "https://platform.openai.com/api-keys", "Get API Key ↗", true
            );

            // --- Claude / Anthropic Group ---
            add_provider_config_group (
                frontier_page, AiProvider.CLAUDE,
                "Claude (Anthropic)",
                "Anthropic Claude models via native /v1/messages API",
                true, true,
                "Anthropic API Key",
                "Get Anthropic API Key", "Manage API keys in the Anthropic Console",
                "https://console.anthropic.com/settings/keys", "Get API Key ↗", true
            );

            // --- NVIDIA NIM Group ---
            add_provider_config_group (
                frontier_page, AiProvider.NVIDIA_NIM,
                "NVIDIA NIM",
                "NVIDIA Inference Microservices with GPU-accelerated Llama 3.3, Nemotron, and DeepSeek R1",
                true, true,
                "NVIDIA API Key (nvapi-...)",
                "Get NVIDIA NIM API Key", "Obtain free inference credits and keys at build.nvidia.com",
                "https://build.nvidia.com", "Get API Key ↗", true
            );

            // --- GitHub (Models & Copilot OAuth) Group ---
            var github_group = new Adw.PreferencesGroup () {
                title = "GitHub (Models &amp; Copilot)",
                description = "Sign in with GitHub Copilot OAuth or use a GitHub PAT for GitHub Models",
                header_suffix = new Gtk.Image.from_icon_name (AiProvider.GITHUB.get_icon_name ()) { pixel_size = 28, valign = Gtk.Align.CENTER }
            };

            var copilot_auth = Imladris.AI.CopilotAuthService.get_default ();
            var github_settings = config_mgr.get_settings_for (AiProvider.GITHUB);

            var copilot_status_row = new Adw.ActionRow () {
                title = "GitHub Copilot Account"
            };
            var copilot_auth_btn = new Gtk.Button () { valign = Gtk.Align.CENTER };
            update_copilot_ui (copilot_auth, copilot_status_row, copilot_auth_btn);
            copilot_auth_hid = copilot_auth.auth_state_changed.connect ((signed_in, uname) => {
                update_copilot_ui (copilot_auth, copilot_status_row, copilot_auth_btn);
            });
            copilot_auth_btn.clicked.connect (() => {
                if (copilot_auth.is_signed_in ()) {
                    copilot_auth.sign_out_async.begin ((obj, res) => {
                        copilot_auth.sign_out_async.end (res);
                        update_copilot_ui (copilot_auth, copilot_status_row, copilot_auth_btn);
                        this.add_toast (new Adw.Toast ("Signed out of GitHub Copilot"));
                    });
                } else {
                    github_settings.auth_type = "oauth_token";
                    github_settings.endpoint = "https://api.githubcopilot.com";
                    config_mgr.save ();
                    start_copilot_device_flow_async.begin ();
                }
            });
            copilot_status_row.add_suffix (copilot_auth_btn);
            github_group.add (copilot_status_row);

            var github_pat_row = new Adw.PasswordEntryRow () {
                title = "GitHub PAT (for GitHub Models)",
                text = github_settings.api_key
            };
            github_pat_row.notify["text"].connect (() => {
                github_settings.api_key = github_pat_row.text;
                if (github_pat_row.text.strip ().length > 0) {
                    github_settings.auth_type = "api_key";
                }
                config_mgr.save ();
            });
            github_group.add (github_pat_row);

            var github_model_row = new Adw.EntryRow () {
                title = "Model Name",
                text = github_settings.model
            };
            github_model_row.notify["text"].connect (() => {
                github_settings.model = github_model_row.text;
                config_mgr.save ();
            });
            github_group.add (github_model_row);
            frontier_page.add (github_group);

            // --- Agent Harnesses (Antigravity, Hermes, Pi Agent) ---
            add_provider_config_group (
                frontier_page, AiProvider.ANTIGRAVITY,
                "Antigravity (agy Harness)",
                "Local agy CLI agent harness (~/.local/bin/agy)",
                false, false, null, "", "", "", "", false
            );
            add_provider_config_group (
                frontier_page, AiProvider.HERMES,
                "Hermes Agent Harness",
                "Hermes autonomous coding &amp; research agent CLI (installable in Local AI tab)",
                false, false, null, "", "", "", "", false
            );
            add_provider_config_group (
                frontier_page, AiProvider.PI_AGENT,
                "Pi Agent Harness",
                "Pi terminal coding agent harness (installable in Local AI tab)",
                false, false, null, "", "", "", "", false
            );

            this.add (frontier_page);

            // ==========================================
            // Page 2: Local AI & Sandboxed Engines
            // ==========================================
            var local_page = new Adw.PreferencesPage () {
                title = "Local AI & Engines",
                icon_name = "computer-symbolic"
            };

            // --- One-Click Sandboxed Engine Installer Group ---
            var installer_group = new Adw.PreferencesGroup () {
                title = "One-Click Sandboxed Engine Installer",
                description = "Running in %s. Installs local engines into writable app storage (%s).".printf (
                    Imladris.AI.LocalEngineInstaller.get_sandbox_label (),
                    Imladris.AI.LocalEngineInstaller.get_engines_root ()
                )
            };
            var installer = Imladris.AI.LocalEngineInstaller.get_default ();
            foreach (var spec in Imladris.AI.LocalEngineInstaller.get_specs ()) {
                bool installed = Imladris.AI.LocalEngineInstaller.is_installed (spec.id);
                var eng_row = new Adw.ActionRow () {
                    title = spec.name,
                    subtitle = installed
                        ? "%s • Installed".printf (spec.description)
                        : spec.description
                };
                var btn_label = (spec.kind == "builtin") ? "Built-in" : (installed ? "Reinstall" : "Install");
                var eng_btn = new Gtk.Button.with_label (btn_label) {
                    valign = Gtk.Align.CENTER,
                    sensitive = (spec.kind != "builtin")
                };
                if (!installed && spec.kind != "builtin") {
                    eng_btn.add_css_class ("suggested-action");
                }
                eng_btn.clicked.connect (() => {
                    eng_btn.sensitive = false;
                    eng_btn.label = "Installing…";
                    installer.install_engine_async.begin (spec.id, null, (obj, res) => {
                        try {
                            bool ok = installer.install_engine_async.end (res);
                            eng_btn.label = ok ? "Installed" : "Not Found";
                            eng_row.subtitle = ok
                                ? "%s • Installed".printf (spec.description)
                                : "%s • Not found on PATH".printf (spec.description);
                            if (ok) eng_btn.remove_css_class ("suggested-action");
                        } catch (GLib.Error e) {
                            eng_btn.label = "Retry";
                            eng_row.subtitle = "Install failed: %s".printf (e.message);
                        }
                        eng_btn.sensitive = true;
                    });
                });
                eng_row.add_suffix (eng_btn);
                installer_group.add (eng_row);
            }
            local_page.add (installer_group);

            // --- Local AI Provider Endpoints ---
            add_provider_config_group (
                local_page, AiProvider.LM_STUDIO,
                "LM Studio (Local Server)",
                "Connect to LM Studio OpenAI-compatible server (port 1234)",
                false, true, null, "", "", "https://lmstudio.ai", "Visit lmstudio.ai ↗", false
            );
            add_provider_config_group (
                local_page, AiProvider.COLIBRI,
                "Colibrì Local Engine",
                "OpenAI-compatible Colibrì local server (port 11435)",
                false, true, null, "", "", "", "", false
            );
            add_provider_config_group (
                local_page, AiProvider.AIRLLM,
                "AirLLM Local Engine",
                "Layer-wise memory-frugal inference server (port 11436)",
                false, true, null, "", "", "", "", false
            );
            add_provider_config_group (
                local_page, AiProvider.UNSLOTH,
                "Unsloth Local Engine",
                "Unsloth quantized GGUF/LoRA inference server (port 11437)",
                false, true, null, "", "", "", "", false
            );
            add_provider_config_group (
                local_page, AiProvider.HUGGINGFACE,
                "HuggingFace (Local / Inference)",
                "Local Transformers server (port 11438) or HuggingFace Inference API",
                true, true, "HF Token (Optional for local)", "", "", "https://huggingface.co/settings/tokens", "Get HF Token ↗", false
            );

            var managed_group = new Adw.PreferencesGroup () {
                title = "Imladris-Managed GGUF Models",
                description = "Download curated GGUF models from Hugging Face and run them with Imladris-managed llama.cpp. Compact profiles reduce memory use but are not hard RSS limits; keep swap/zram enabled. Check each repository's model license before use."
            };
            var model_catalog = Imladris.AI.LocalModelManager.get_catalog ();
            var model_names = new Gtk.StringList (null);
            foreach (var preset in model_catalog) {
                model_names.append (preset.name);
            }
            var model_row = new Adw.ComboRow () {
                title = "Local Model",
                subtitle = "Choose a compact model or a larger specialist model.",
                model = model_names
            };
            var model_detail_row = new Adw.ActionRow () {
                title = "Model Details"
            };
            model_row.notify["selected"].connect (() => {
                int selected = (int) model_row.selected;
                if (selected >= 0 && selected < model_catalog.size) {
                    var preset = model_catalog[selected];
                    string memory_profile = preset.fits_2gb_profile
                        ? "2 GB profile: 4096 context/Q8 KV, or 2048 context/Q4 KV for Qwen3.5-2B."
                        : "Low-memory profile: 2048 context, Q8 KV, single CPU sequence.";
                    model_detail_row.subtitle = "%s Estimated footprint: %s %s".printf (
                        preset.strengths, preset.footprint, memory_profile
                    );
                }
            });
            model_row.selected = 0;
            managed_group.add (model_row);
            managed_group.add (model_detail_row);

            var repo_row = new Adw.ActionRow () {
                title = "Hugging Face Repository",
                subtitle = model_catalog[0].repository
            };
            model_row.notify["selected"].connect (() => {
                int selected = (int) model_row.selected;
                if (selected >= 0 && selected < model_catalog.size) {
                    repo_row.subtitle = model_catalog[selected].repository;
                }
            });
            var repo_button = new Gtk.Button.with_label ("Open ↗") { valign = Gtk.Align.CENTER };
            repo_button.clicked.connect (() => {
                int selected = (int) model_row.selected;
                if (selected >= 0 && selected < model_catalog.size) {
                    string repo = model_catalog[selected].repository;
                    string url = repo.has_prefix ("https://") ? repo : ("https://huggingface.co/" + repo);
                    AiConfigManager.open_url (url);
                }
            });
            repo_row.add_suffix (repo_button);
            managed_group.add (repo_row);

            local_model_status = new Adw.ActionRow () {
                title = "Download Status",
                subtitle = "No managed model selected."
            };
            local_model_progress = new Gtk.ProgressBar () {
                valign = Gtk.Align.CENTER,
                width_request = 220,
                show_text = true,
                visible = false
            };
            local_model_status.add_suffix (local_model_progress);
            managed_group.add (local_model_status);

            var download_row = new Adw.ActionRow () {
                title = "Download and Run",
                subtitle = "Downloads the model, installs llama.cpp if needed, and starts the managed local server."
            };
            local_model_download_button = new Gtk.Button.with_label ("Download & Use") {
                valign = Gtk.Align.CENTER
            };
            local_model_download_button.add_css_class ("suggested-action");
            local_model_download_button.clicked.connect (() => {
                int selected = (int) model_row.selected;
                if (selected >= 0 && selected < model_catalog.size) {
                    download_and_run_local_model.begin (model_catalog[selected]);
                }
            });
            local_model_cancel_button = new Gtk.Button.with_label ("Cancel") {
                valign = Gtk.Align.CENTER,
                sensitive = false
            };
            local_model_cancel_button.clicked.connect (() => {
                if (local_model_cancellable != null) {
                    local_model_cancellable.cancel ();
                }
            });
            var btn_use_sulimo = new Gtk.Button.with_label ("Sulimo (In-Process)") {
                valign = Gtk.Align.CENTER,
                tooltip_text = "Use the in-process Sulimo engine with Elrond-mini-test-llm"
            };
            btn_use_sulimo.clicked.connect (() => {
                var settings = SettingsManager.get_default ();
                settings.elrond_mode = ElrondMode.SULIMO;
                settings.elrond_enabled = true;
                if (local_model_status != null) {
                    local_model_status.subtitle = "Switched Elrond AI to Sulimo (In-Process).";
                }
            });
            download_row.add_suffix (btn_use_sulimo);
            download_row.add_suffix (local_model_download_button);
            download_row.add_suffix (local_model_cancel_button);
            managed_group.add (download_row);

            this.local_model_manager.download_progress.connect ((model_id, fraction, status) => {
                if (local_model_progress != null && local_model_status != null) {
                    local_model_progress.fraction = fraction;
                    local_model_progress.text = "%d%%".printf ((int) (fraction * 100.0));
                    local_model_progress.visible = true;
                    local_model_status.subtitle = status;
                }
            });

            local_page.add (managed_group);
            this.add (local_page);
        }

        private async void download_and_run_local_model (Imladris.AI.LocalModelPreset preset) {
            if (local_model_download_button == null || local_model_cancel_button == null ||
                local_model_status == null || local_model_progress == null) {
                return;
            }

            local_model_cancellable = new Cancellable ();
            local_model_download_button.sensitive = false;
            local_model_cancel_button.sensitive = true;
            local_model_progress.visible = true;
            local_model_progress.fraction = 0.0;
            local_model_progress.text = "Preparing";
            bool use_sulimo = (preset.id == "elrond-mini-test-llm" || preset.repository.has_prefix ("https://"));
            local_model_status.subtitle = use_sulimo
                ? "Preparing Sulimo in-process engine..."
                : "Installing or checking the llama.cpp engine...";

            try {
                if (!use_sulimo) {
                    yield Imladris.AI.ElrondEngineController.get_default ().ensure_managed_server_async (
                        local_model_cancellable
                    );
                }
                local_model_status.subtitle = "Downloading %s...".printf (preset.name);
                string model_path = yield local_model_manager.download_model_async (
                    preset, local_model_cancellable
                );
                var settings = SettingsManager.get_default ();
                settings.elrond_enabled = false;
                settings.managed_model_path = model_path;
                settings.elrond_mode = use_sulimo ? ElrondMode.SULIMO : ElrondMode.CUSTOM;
                settings.elrond_enabled = true;
                local_model_status.subtitle = use_sulimo
                    ? "%s downloaded and selected. Starting Sulimo in-process engine...".printf (preset.name)
                    : "%s downloaded and selected. Starting llama-server...".printf (preset.name);
            } catch (GLib.Error e) {
                local_model_status.subtitle = "Model setup failed: %s".printf (e.message);
                local_model_progress.text = "Failed";
            } finally {
                local_model_download_button.sensitive = true;
                local_model_cancel_button.sensitive = false;
                local_model_cancellable = null;
            }
        }

        private void add_provider_config_group (
            Adw.PreferencesPage page,
            AiProvider provider,
            string title,
            string description,
            bool include_key,
            bool include_endpoint,
            string? custom_key_title = null,
            string? custom_help_title = null,
            string? custom_help_subtitle = null,
            string? custom_help_url = null,
            string? custom_btn_label = null,
            bool suggested_btn = false
        ) {
            var group = new Adw.PreferencesGroup () {
                title = title,
                description = description,
                header_suffix = new Gtk.Image.from_icon_name (provider.get_icon_name ()) { pixel_size = 28, valign = Gtk.Align.CENTER }
            };
            var settings = config_mgr.get_settings_for (provider);

            if (include_key) {
                var key_row = new Adw.PasswordEntryRow () {
                    title = custom_key_title ?? @"$(provider.get_short_name ()) API Key",
                    text = settings.api_key
                };
                key_row.notify["text"].connect (() => {
                    settings.api_key = key_row.text;
                    config_mgr.save ();
                });
                group.add (key_row);
            }

            if (include_endpoint) {
                var ep_row = new Adw.EntryRow () {
                    title = "Base Endpoint",
                    text = settings.endpoint
                };
                ep_row.notify["text"].connect (() => {
                    settings.endpoint = ep_row.text;
                    config_mgr.save ();
                });
                group.add (ep_row);
            }

            var model_row = new Adw.EntryRow () {
                title = "Model Name",
                text = settings.model
            };
            model_row.notify["text"].connect (() => {
                settings.model = model_row.text;
                config_mgr.save ();
            });
            group.add (model_row);

            string help_url = custom_help_url != null ? custom_help_url : provider.get_api_key_help_url ();
            if (help_url.length > 0) {
                var action_row = new Adw.ActionRow () {
                    title = (custom_help_title != null && custom_help_title.length > 0)
                        ? custom_help_title
                        : (include_key ? @"Get $(provider.get_short_name ()) API Key" : @"$(provider.get_short_name ()) Documentation"),
                    subtitle = (custom_help_subtitle != null && custom_help_subtitle.length > 0)
                        ? custom_help_subtitle
                        : help_url
                };
                string btn_lbl = (custom_btn_label != null && custom_btn_label.length > 0) ? custom_btn_label : "Open ↗";
                var btn = new Gtk.Button.with_label (btn_lbl) { valign = Gtk.Align.CENTER };
                if (suggested_btn) {
                    btn.add_css_class ("suggested-action");
                }
                btn.clicked.connect (() => {
                    AiConfigManager.open_url (help_url);
                });
                action_row.add_suffix (btn);
                group.add (action_row);
            }

            page.add (group);
        }

        private static void update_copilot_ui (
            Imladris.AI.CopilotAuthService copilot_auth,
            Adw.ActionRow copilot_status_row,
            Gtk.Button copilot_auth_btn
        ) {
            if (copilot_auth.is_signed_in ()) {
                string uname = copilot_auth.get_username ();
                copilot_status_row.subtitle = uname.length > 0 ? @"Signed in as @$uname" : "Signed in to GitHub Copilot";
                copilot_auth_btn.label = "Sign Out";
                copilot_auth_btn.remove_css_class ("suggested-action");
                copilot_auth_btn.add_css_class ("destructive-action");
            } else {
                copilot_status_row.subtitle = "Not signed in — Click to authorize via GitHub";
                copilot_auth_btn.label = "Sign in with GitHub";
                copilot_auth_btn.remove_css_class ("destructive-action");
                copilot_auth_btn.add_css_class ("suggested-action");
            }
        }

        private async void start_copilot_device_flow_async () {
            var auth = Imladris.AI.CopilotAuthService.get_default ();
            var poll_cancellable = new Cancellable ();

            try {
                var info = yield auth.request_device_code_async (poll_cancellable);

                var dlg = new Adw.Dialog () {
                    title = "GitHub Copilot Login",
                    content_width = 400,
                    content_height = 290
                };
                var toolbar = new Adw.ToolbarView ();
                toolbar.add_top_bar (new Adw.HeaderBar ());

                var box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12) {
                    margin_top = 16,
                    margin_bottom = 20,
                    margin_start = 20,
                    margin_end = 20,
                    halign = Gtk.Align.CENTER
                };
                box.append (new Gtk.Label ("Enter this one-time code on GitHub to authorize Imladris:") {
                    wrap = true,
                    justify = Gtk.Justification.CENTER
                });

                var code_lbl = new Gtk.Label (info.user_code) {
                    selectable = true
                };
                code_lbl.add_css_class ("title-1");
                code_lbl.add_css_class ("monospace");
                box.append (code_lbl);

                var status_lbl = new Gtk.Label ("Waiting for authorization in browser...") {
                    css_classes = { "dim-label", "caption" }
                };
                box.append (status_lbl);

                var btn_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) {
                    halign = Gtk.Align.CENTER,
                    margin_top = 8
                };
                var copy_open_btn = new Gtk.Button.with_label ("Copy Code & Open GitHub ↗");
                copy_open_btn.add_css_class ("suggested-action");
                copy_open_btn.clicked.connect (() => {
                    var display = Gdk.Display.get_default ();
                    if (display != null) {
                        display.get_clipboard ().set_text (info.user_code);
                    }
                    AiConfigManager.open_url (info.verification_uri);
                    status_lbl.label = "Code copied! Complete login in browser...";
                });
                btn_row.append (copy_open_btn);

                var cancel_btn = new Gtk.Button.with_label ("Cancel");
                cancel_btn.clicked.connect (() => {
                    poll_cancellable.cancel ();
                    dlg.close ();
                });
                btn_row.append (cancel_btn);

                box.append (btn_row);
                toolbar.set_content (box);
                dlg.set_child (toolbar);

                dlg.closed.connect (() => {
                    poll_cancellable.cancel ();
                });
                if (this.get_mapped ()) {
                    dlg.present (this);
                }

                yield auth.poll_device_token_async (info, poll_cancellable);
                string uname = auth.get_username ();
                dlg.close ();
                this.add_toast (new Adw.Toast (uname.length > 0 ? @"Signed in to GitHub Copilot as @$uname" : "Signed in to GitHub Copilot"));
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) {
                    this.add_toast (new Adw.Toast (@"Copilot login failed: $(e.message)"));
                }
            }
        }
    }
}
