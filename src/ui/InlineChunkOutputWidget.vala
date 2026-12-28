// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;

namespace Imladris.UI {

    /**
     * Pillar 11: Inline Document Code Chunk Execution & Output Card
     * Rendered directly beneath code chunks in GtkSourceView with runtime duration telemetry.
     */
    public class InlineChunkOutputWidget : Gtk.Box {
        public int chunk_end_line { get; set; default = -1; }
        private Gtk.TextView log_view;
        private Gtk.ScrolledWindow log_scroller;
        private Gtk.Picture plot_picture;
        private Gtk.Expander expander;
        private Gtk.Label timing_label;

        public InlineChunkOutputWidget (int end_line = -1) {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 6);
            this.chunk_end_line = end_line;
            this.add_css_class ("card");
            this.add_css_class ("inline-chunk-card");
            this.margin_top = 4;
            this.margin_bottom = 8;
            this.margin_start = 12;
            this.margin_end = 12;

            expander = new Gtk.Expander ("Chunk Execution Output") {
                expanded = true
            };

            var header_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var title_label = new Gtk.Label ("Chunk Output") {
                hexpand = true,
                xalign = 0.0f
            };
            timing_label = new Gtk.Label ("") {
                css_classes = { "caption", "numeric", "dim-label" }
            };
            header_box.append (title_label);
            header_box.append (timing_label);
            expander.label_widget = header_box;

            var content_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 6);

            log_view = new Gtk.TextView () {
                editable = false,
                monospace = true,
                cursor_visible = false,
                wrap_mode = Gtk.WrapMode.WORD_CHAR
            };
            log_view.add_css_class ("dim-label");

            log_scroller = new Gtk.ScrolledWindow () {
                min_content_height = 60,
                max_content_height = 180,
                child = log_view
            };
            content_box.append (log_scroller);

            plot_picture = new Gtk.Picture () {
                halign = Gtk.Align.CENTER,
                visible = false
            };
            content_box.append (plot_picture);

            expander.set_child (content_box);
            this.append (expander);
        }

        public void set_output (string text_output, string? plot_path, int execution_count = 1, double elapsed_ms = -1.0, bool success = true) {
            var label_box = expander.label_widget as Gtk.Box;
            var title_label = (label_box != null) ? (label_box.get_first_child () as Gtk.Label) : null;
            if (title_label != null) {
                title_label.label = @"Out [$execution_count]:";
            }
            string status_icon = success ? "✔" : "✖";
            if (success) {
                timing_label.remove_css_class ("error");
            } else {
                timing_label.add_css_class ("error");
            }
            if (elapsed_ms >= 0.0) {
                if (elapsed_ms >= 1000.0) {
                    timing_label.label = status_icon + " " + "%.2f".printf (elapsed_ms / 1000.0) + " s";
                } else {
                    timing_label.label = @"$status_icon $( ((int) elapsed_ms).to_string () ) ms";
                }
            } else {
                timing_label.label = success ? "" : status_icon;
            }

            log_view.get_buffer ().set_text (text_output);
            log_scroller.set_visible (text_output.strip ().length > 0);

            if (plot_path != null && GLib.FileUtils.test (plot_path, GLib.FileTest.EXISTS)) {
                plot_picture.paintable = null;
                plot_picture.set_filename (plot_path);
                plot_picture.update_property (Gtk.AccessibleProperty.LABEL, @"Plot output for chunk $execution_count");
                plot_picture.set_visible (true);
            } else {
                plot_picture.paintable = null;
                plot_picture.set_visible (false);
            }
            string state_word = success ? "finished" : "failed";
            string summary = (plot_path != null && GLib.FileUtils.test (plot_path, GLib.FileTest.EXISTS))
                ? @"Chunk $execution_count $state_word with plot output"
                : @"Chunk $execution_count $state_word";
            this.announce (summary, Gtk.AccessibleAnnouncementPriority.MEDIUM);
        }
    }
}
