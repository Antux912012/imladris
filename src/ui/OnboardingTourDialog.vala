// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

/**
 * Single Responsibility: GNOME Tour-style first-launch onboarding carousel.
 * Architecture: Adw.Dialog hosting an Adw.Carousel of Adw.StatusPage slides,
 * persisted via SettingsManager.onboarding_tour_completed so it auto-launches once.
 * Concurrency: Executes on the GLib MainContext thread.
 */

using GLib;
using Gtk;

namespace Imladris.UI {

    public class OnboardingTourDialog : Adw.Dialog {

        public signal void tour_finished (bool open_toolchain_setup, bool skipped);

        private Adw.Carousel carousel;
        private Gtk.Button prev_btn;
        private Gtk.Button next_btn;
        private Gtk.Button skip_btn;
        private bool finished_emitted = false;
        public bool skipped { get; private set; default = false; }
        private uint total_slides = 0;

        public OnboardingTourDialog () {
            Object (
                title: "Welcome to Imladris",
                content_width: 620,
                content_height: 580
            );
            build_ui ();
        }

        private void build_ui () {
            var toolbar_view = new Adw.ToolbarView ();
            var header = new Adw.HeaderBar () {
                show_title = false
            };

            skip_btn = new Gtk.Button.with_label ("Skip");
            skip_btn.add_css_class ("flat");
            skip_btn.clicked.connect (() => {
                finish_tour (false, true);
            });
            header.pack_start (skip_btn);
            toolbar_view.add_top_bar (header);

            carousel = new Adw.Carousel () {
                hexpand = true,
                vexpand = true,
                allow_scroll_wheel = true,
                allow_mouse_drag = true,
                allow_long_swipes = true
            };

            add_slide (
                "io.github.Antux912012.Imladris",
                "Welcome to Imladris",
                "A native GTK4 & Libadwaita scientific workbench for R, Python, Bioconductor, Quarto, Jupyter, and LaTeX—under 120 MB RAM with < 0.6s startup."
            );

            add_slide (
                "applications-science-symbolic",
                "Dual-Mode Workbench & Publishing",
                "Write distraction-free in Focus mode, or switch to the 4/6-quadrant RStudio Dock for interactive chunks, Shiny apps, publisher LaTeX templates, and DOI-to-BibTeX lookup."
            );

            add_ai_setup_slide ();

            add_final_slide ();

            total_slides = carousel.get_n_pages ();

            var main_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0);
            main_box.append (carousel);

            var bottom_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 12) {
                margin_top = 8,
                margin_bottom = 16,
                margin_start = 20,
                margin_end = 20
            };

            prev_btn = new Gtk.Button.with_label ("Previous") {
                sensitive = false
            };
            prev_btn.clicked.connect (() => {
                int pos = ((int) GLib.Math.round (carousel.position)).clamp (0, (int) total_slides - 1);
                if (pos > 0) {
                    carousel.scroll_to (carousel.get_nth_page ((uint) (pos - 1)), true);
                }
            });

            var dots = new Adw.CarouselIndicatorDots () {
                carousel = carousel,
                hexpand = true
            };

            next_btn = new Gtk.Button.with_label ("Next");
            next_btn.add_css_class ("suggested-action");
            next_btn.clicked.connect (() => {
                int pos = ((int) GLib.Math.round (carousel.position)).clamp (0, (int) total_slides - 1);
                if (pos + 1 < (int) total_slides) {
                    carousel.scroll_to (carousel.get_nth_page ((uint) (pos + 1)), true);
                } else {
                    finish_tour (false, false);
                }
            });

            bottom_bar.append (prev_btn);
            bottom_bar.append (dots);
            bottom_bar.append (next_btn);
            main_box.append (bottom_bar);

            carousel.page_changed.connect ((idx) => {
                prev_btn.sensitive = (idx > 0);
                bool is_last = (idx + 1 >= total_slides);
                next_btn.label = is_last ? "Start Writing" : "Next";
                if (is_last && skip_btn.has_focus) {
                    next_btn.grab_focus ();
                }
                skip_btn.visible = !is_last;
            });

            this.closed.connect (() => {
                if (!finished_emitted) {
                    finished_emitted = true;
                    this.skipped = true;
                    Core.SettingsManager.get_default ().onboarding_tour_completed = true;
                    tour_finished (false, true);
                }
            });

            toolbar_view.set_content (main_box);
            this.set_child (toolbar_view);
        }

        private void add_slide (string icon_name, string heading, string body) {
            var status = new Adw.StatusPage () {
                icon_name = icon_name,
                title = heading,
                description = GLib.Markup.escape_text (body),
                hexpand = true,
                vexpand = true
            };
            carousel.append (status);
        }

        private void add_ai_setup_slide () {
            var status = new Adw.StatusPage () {
                icon_name = "system-run-symbolic",
                title = "Toolchains & Elrond AI",
                description = "Verify your isolated R, Bioconductor, Python, and Quarto toolchains, and optionally enable local or cloud AI.",
                hexpand = true,
                vexpand = true
            };

            var clamp = new Adw.Clamp () {
                maximum_size = 480
            };
            var group = new Adw.PreferencesGroup ();
            var sm = Core.SettingsManager.get_default ();
            bool tc_ready = Core.ToolchainManager.get_default ().is_base_environment_installed ();

            var tc_row = new Adw.ActionRow () {
                title = "Scientific Toolchains (R / Bioconductor / Python)",
                subtitle = tc_ready
                    ? "Base scientific environment is installed and ready"
                    : "Not installed yet — recommended before running code chunks"
            };
            var tc_btn = new Gtk.Button.with_label (tc_ready ? "Manage…" : "Set Up Toolchains…") {
                valign = Gtk.Align.CENTER
            };
            if (!tc_ready) {
                tc_btn.add_css_class ("suggested-action");
            }
            tc_btn.clicked.connect (() => {
                finish_tour (true, false);
            });
            tc_row.add_suffix (tc_btn);
            group.add (tc_row);

            var ai_switch = new Adw.SwitchRow () {
                title = "Enable Elrond AI Assistance",
                subtitle = "Allow AI copilot, inline completions, and diagnostic triage",
                active = sm.elrond_enabled
            };
            ai_switch.notify["active"].connect (() => {
                sm.elrond_enabled = ai_switch.active;
            });
            group.add (ai_switch);

            var detected = Imladris.AI.ElrondEngineController.detect_installed_harnesses ();
            string harness_summary = (detected.size > 0)
                ? string.joinv (", ", detected.to_array ())
                : "None detected yet (use local OpenAI-compatible servers or Cloud APIs)";
            var harness_row = new Adw.ActionRow () {
                title = "Detected AI Harnesses",
                subtitle = GLib.Markup.escape_text (harness_summary)
            };
            var config_btn = new Gtk.Button.with_label ("Configure AI…") {
                valign = Gtk.Align.CENTER
            };
            config_btn.clicked.connect (() => {
                new UI.AiSettingsDialog ().present (this);
            });
            harness_row.add_suffix (config_btn);
            group.add (harness_row);

            clamp.set_child (group);
            status.set_child (clamp);
            carousel.append (status);
        }

        private void add_final_slide () {
            var status = new Adw.StatusPage () {
                icon_name = "emblem-ok-symbolic",
                title = "You’re Ready to Explore",
                description = "Create a new document or Bioconductor project from the Welcome Dashboard, or configure your isolated R, Python, LaTeX, and Quarto toolchains.",
                hexpand = true,
                vexpand = true
            };

            if (!Core.ToolchainManager.get_default ().is_base_environment_installed ()) {
                var setup_btn = new Gtk.Button.with_label ("Set Up Scientific Toolchains…") {
                    halign = Gtk.Align.CENTER
                };
                setup_btn.add_css_class ("pill");
                setup_btn.add_css_class ("suggested-action");
                setup_btn.clicked.connect (() => {
                    finish_tour (true, false);
                });
                status.set_child (setup_btn);
            }

            carousel.append (status);
        }

        private void finish_tour (bool open_toolchain_setup, bool skipped) {
            if (finished_emitted) return;
            finished_emitted = true;
            this.skipped = skipped;
            Core.SettingsManager.get_default ().onboarding_tour_completed = true;
            this.close ();
            tour_finished (open_toolchain_setup, skipped);
        }
    }
}
