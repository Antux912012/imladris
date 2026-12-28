// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using Imladris.Core;

namespace Imladris.UI {

    /**
     * Ptyxis-inspired 3-column color palette grid offering Rewaita color schemes.
     * Displays a collapsible grid ("Show All Palettes") with per-palette preview cards,
     * monospace text sample, and 6-color swatch strip.
     */
    public class PaletteSelectorWidget : Gtk.Box {

        private SettingsManager settings;
        private ulong palette_changed_hid = 0;
        private Gtk.FlowBox flow_box;
        private Gee.HashMap<string, Gtk.Button> card_buttons = new Gee.HashMap<string, Gtk.Button> ();
        private Gee.HashMap<string, Gtk.Image> check_badges = new Gee.HashMap<string, Gtk.Image> ();
        private Gee.ArrayList<Gtk.FlowBoxChild> extra_children = new Gee.ArrayList<Gtk.FlowBoxChild> ();
        private bool show_all = false;
        private Gtk.CssProvider? card_css_provider = null;

        public signal void palette_selected (RewaitaPalette palette);

        public override void dispose () {
            if (palette_changed_hid != 0) {
                settings.disconnect (palette_changed_hid);
                palette_changed_hid = 0;
            }
            if (card_css_provider != null) {
                var disp = Gdk.Display.get_default ();
                if (disp != null) {
                    Gtk.StyleContext.remove_provider_for_display (disp, card_css_provider);
                }
                card_css_provider = null;
            }
            base.dispose ();
        }

        public PaletteSelectorWidget () {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 8);
            this.settings = SettingsManager.get_default ();

            flow_box = new Gtk.FlowBox () {
                max_children_per_line = 3,
                min_children_per_line = 2,
                homogeneous = true,
                column_spacing = 10,
                row_spacing = 10,
                selection_mode = Gtk.SelectionMode.NONE
            };

            var css_sb = new GLib.StringBuilder ();
            var catalog = ThemePalettes.get_catalog ();
            for (int i = 0; i < catalog.size; i++) {
                var pal = catalog[i];
                var btn = build_palette_card (pal, css_sb);
                var child = new Gtk.FlowBoxChild () {
                    child = btn,
                    focusable = false
                };
                if (i >= 6) {
                    child.visible = false;
                    extra_children.add (child);
                }
                flow_box.append (child);
            }
            var disp = Gdk.Display.get_default ();
            if (disp != null) {
                card_css_provider = new Gtk.CssProvider ();
                card_css_provider.load_from_string (css_sb.str);
                Core.SettingsManager.add_css_provider_for_display (
                    disp, card_css_provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 20
                );
            }

            this.append (flow_box);
            update_selection (settings.color_palette);

            palette_changed_hid = settings.color_palette_changed.connect ((pid) => {
                update_selection (pid);
            });
        }

        public void set_show_all (bool expanded) {
            this.show_all = expanded;
            foreach (var c in extra_children) {
                c.visible = expanded;
            }
        }

        private Gtk.Button build_palette_card (RewaitaPalette pal, GLib.StringBuilder css_sb) {
            var btn = new Gtk.Button () {
                accessible_role = Gtk.AccessibleRole.RADIO
            };
            string safe_id = pal.id.replace (" ", "-").replace ("_", "-");
            string card_cls = @"palette-card-$safe_id";
            btn.add_css_class ("flat");
            btn.add_css_class ("palette-card");
            btn.add_css_class (card_cls);
            btn.tooltip_text = pal.name;
            btn.update_property (Gtk.AccessibleProperty.LABEL, pal.name);

            css_sb.append_printf (
                "button.%s { background-color: %s; color: %s; border: 1px solid color-mix(in srgb, %s 22%%, transparent); border-radius: 12px; padding: 10px 12px; }\n"
                + "button.%s:hover { border-color: color-mix(in srgb, %s 45%%, transparent); }\n",
                card_cls, pal.view_bg, pal.window_fg, pal.window_fg,
                card_cls, pal.window_fg
            );

            var vbox = new Gtk.Box (Gtk.Orientation.VERTICAL, 8);

            // Header row: Palette title + active checkmark badge
            var hdr = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
            var title_lbl = new Gtk.Label (pal.name) {
                xalign = 0,
                hexpand = true,
                ellipsize = Pango.EllipsizeMode.END,
                css_classes = { "caption", "heading" }
            };
            var check_img = new Gtk.Image.from_icon_name ("object-select-symbolic") {
                pixel_size = 12,
                valign = Gtk.Align.CENTER,
                visible = false
            };
            check_img.add_css_class ("palette-check-badge");

            hdr.append (title_lbl);
            hdr.append (check_img);
            vbox.append (hdr);

            // Monospace preview snippet (Ptyxis style)
            var sample_lbl = new Gtk.Label ("The quick brown\nfox jumps over\nthe lazy dog") {
                xalign = 0,
                css_classes = { "monospace", "caption" }
            };
            vbox.append (sample_lbl);

            // 6-swatch ANSI/syntax color row
            var swatch_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 5);
            int sw_idx = 0;
            foreach (string hex in pal.swatches) {
                var sw = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
                    width_request = 18,
                    height_request = 14
                };
                string sw_cls = @"palette-swatch-$safe_id-$sw_idx";
                sw.add_css_class ("palette-swatch");
                sw.add_css_class (sw_cls);
                css_sb.append_printf (".%s { background-color: %s; border-radius: 4px; }\n", sw_cls, hex);
                swatch_row.append (sw);
                sw_idx++;
            }
            vbox.append (swatch_row);

            btn.set_child (vbox);
            btn.set_data<string> ("palette-id", pal.id);
            card_buttons.set (pal.id, btn);
            check_badges.set (pal.id, check_img);

            unowned PaletteSelectorWidget self_ref = this;
            btn.clicked.connect ((b) => {
                string pid = b.get_data<string> ("palette-id");
                self_ref.settings.color_palette = pid;
                var chosen = ThemePalettes.find_by_id (pid);
                if (chosen != null) {
                    self_ref.palette_selected (chosen);
                }
            });

            return btn;
        }

        private void update_selection (string active_id) {
            foreach (var entry in card_buttons.entries) {
                bool is_active = (entry.key == active_id);
                if (is_active) {
                    entry.value.add_css_class ("is-selected");
                } else {
                    entry.value.remove_css_class ("is-selected");
                }
                entry.value.update_state (Gtk.AccessibleState.CHECKED, is_active ? 1 : 0);
                var badge = check_badges.get (entry.key);
                if (badge != null) {
                    badge.visible = is_active;
                }
            }
        }
    }
}
