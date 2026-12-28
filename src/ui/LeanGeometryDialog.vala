/*
 * SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
 * SPDX-License-Identifier: Apache-2.0
 */

namespace Imladris.UI {

    /**
     * Native GTK4/Libadwaita Lean 4 Theorem Verifier & 2D/3D Geometrical Viewer.
     *
     * Supports:
     *  - Live 2D plotting with asymptote breaks, shaded integral / CI / tail
     *    regions (composite Simpson's rule), and tangent line derivative overlay.
     *  - Interactive 3D surface plotting with pre-sampled 28x28 depth-sorted
     *    quads, height color ramp, labeled X/Y/Z axes, drag-orbit & scroll zoom.
     *  - Lean 4 theorem verification via `lake env lean` / `lean`, with honest
     *    proof integrity badges (Verified / Uses sorry / Unsolved goals / Error).
     *  - Built-in presets across Pure Mathematics, Physics, and Statistics.
     */
    public class LeanGeometryDialog : Adw.Dialog {
        private Adw.ToastOverlay toast_overlay;
        private Gtk.Label status_badge;
        private Gtk.DropDown preset_dropdown;
        private Gtk.Entry expr_entry;
        private Gtk.Entry domain_x_entry;
        private Gtk.Entry domain_y_entry;
        private Gtk.Label expr_error_lbl;
        private Gtk.Stack canvas_stack;
        private Gtk.DrawingArea canvas_2d;
        private Gtk.DrawingArea canvas_3d;
        private Gtk.Label readout_lbl;

        private Gtk.Scale scale_a;
        private Gtk.Scale scale_b;
        private Gtk.Scale scale_c;
        private Gtk.Label lbl_a;
        private Gtk.Label lbl_b;
        private Gtk.Label lbl_c;

        private GtkSource.View lean_view;
        private GtkSource.Buffer lean_buf;
        private Gtk.ListBox diag_list;
        private Gtk.Button btn_verify;
        private Gtk.ToggleButton btn_dim_2d;
        private Gtk.ToggleButton btn_dim_3d;

        private Gee.ArrayList<Core.GeomPreset> presets;
        private Core.GeomPreset? active_preset = null;
        private Core.ShadeMode active_shade_mode = Core.ShadeMode.NONE;
        private double active_shade_lo = 0.0;
        private double active_shade_hi = 1.0;
        private bool active_show_tangent = false;
        private double active_tangent_x = 0.0;
        private Core.MathExprEvaluator? evaluator = null;
        private Core.GeomDimension current_dim = Core.GeomDimension.DIM_2D;

        private double x_min = -1.0;
        private double x_max = 3.5;
        private double y_min = -2.0;
        private double y_max = 2.0;

        // Pre-sampled 3D grid so drag-orbit never re-evaluates the AST
        private const int GRID_N = 28;
        private double[,] grid_z;
        private bool grid_dirty = true;
        private double grid_z_min = -1.0;
        private double grid_z_max = 1.0;

        // 3D camera orbit state
        private double cam_yaw = 0.65;
        private double cam_pitch = 0.48;
        private double cam_zoom = 1.0;
        private double drag_start_yaw = 0.0;
        private double drag_start_pitch = 0.0;

        private uint debounce_id = 0;
        private GLib.Cancellable? verify_cancellable = null;
        private string? project_dir = null;

        public signal void insert_text_requested (string text);

        private delegate double MapCoord (double v);

        public LeanGeometryDialog (string? initial_lean_source = null, string? project_dir = null) {
            Object (
                title: "Lean 4 & Geometry Studio (2D / 3D)",
                content_width: 1080,
                content_height: 700
            );
            this.project_dir = project_dir;
            this.presets = Core.LeanGeometryEngine.get_presets ();
            this.grid_z = new double[GRID_N + 1, GRID_N + 1];

            build_ui ();

            if (initial_lean_source != null && initial_lean_source.strip ().length > 0) {
                lean_buf.set_text (initial_lean_source);
                apply_first_directive (initial_lean_source);
            } else {
                apply_preset (presets[0]);
            }

            this.closed.connect (() => {
                if (debounce_id != 0) {
                    GLib.Source.remove (debounce_id);
                    debounce_id = 0;
                }
                if (verify_cancellable != null) {
                    verify_cancellable.cancel ();
                    verify_cancellable = null;
                }
            });
        }

        private void build_ui () {
            toast_overlay = new Adw.ToastOverlay ();
            var toolbar_view = new Adw.ToolbarView ();
            var header = new Adw.HeaderBar ();

            status_badge = new Gtk.Label ("Ready") {
                css_classes = { "caption", "pill" },
                valign = Gtk.Align.CENTER
            };
            header.pack_start (status_badge);

            var btn_insert = new Gtk.Button.with_label ("Insert into Editor") {
                tooltip_text = "Insert Lean theorem + @geom directive at cursor"
            };
            btn_insert.clicked.connect (() => {
                Gtk.TextIter s, e;
                lean_buf.get_bounds (out s, out e);
                insert_text_requested (lean_buf.get_text (s, e, true));
                toast_overlay.add_toast (new Adw.Toast ("Inserted Lean theorem into editor"));
            });
            header.pack_end (btn_insert);

            var btn_export = new Gtk.Button.with_label ("Export SVG/PDF") {
                tooltip_text = "Export the current plot as a vector SVG or PDF file"
            };
            btn_export.clicked.connect (() => { export_plot_async.begin (); });
            header.pack_end (btn_export);

            btn_verify = new Gtk.Button.with_label ("Verify Lean 4") {
                css_classes = { "suggested-action" },
                tooltip_text = "Run `lake env lean` or `lean` on the current theorem"
            };
            btn_verify.clicked.connect (() => { run_verify_async.begin (); });
            header.pack_end (btn_verify);

            toolbar_view.add_top_bar (header);

            var split = new Gtk.Paned (Gtk.Orientation.HORIZONTAL) {
                hexpand = true,
                vexpand = true,
                position = 620
            };

            // --- Left: Interactive 2D / 3D Canvas + Controls ---
            var left = new Gtk.Box (Gtk.Orientation.VERTICAL, 8) {
                margin_start = 12,
                margin_end = 8,
                margin_top = 10,
                margin_bottom = 12
            };

            var top_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            var preset_names = new Gtk.StringList (null);
            foreach (var p in presets) {
                preset_names.append (@"$(p.category): $(p.title)");
            }
            preset_dropdown = new Gtk.DropDown (preset_names, null) {
                hexpand = true,
                tooltip_text = "Built-in Mathematics, Physics, and Statistics theorem demos"
            };
            preset_dropdown.notify["selected"].connect (() => {
                uint idx = preset_dropdown.selected;
                if (idx < (uint) presets.size) {
                    apply_preset (presets[(int) idx]);
                }
            });
            top_row.append (preset_dropdown);

            btn_dim_2d = new Gtk.ToggleButton.with_label ("2D") {
                active = true
            };
            btn_dim_3d = new Gtk.ToggleButton.with_label ("3D") {
                group = btn_dim_2d
            };
            var dim_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) {
                css_classes = { "linked" }
            };
            dim_box.append (btn_dim_2d);
            dim_box.append (btn_dim_3d);
            btn_dim_2d.toggled.connect (() => {
                if (btn_dim_2d.active) {
                    current_dim = Core.GeomDimension.DIM_2D;
                    canvas_stack.visible_child_name = "2d";
                    canvas_2d.queue_draw ();
                }
            });
            btn_dim_3d.toggled.connect (() => {
                if (btn_dim_3d.active) {
                    current_dim = Core.GeomDimension.DIM_3D;
                    grid_dirty = true;
                    canvas_stack.visible_child_name = "3d";
                    canvas_3d.queue_draw ();
                }
            });
            top_row.append (dim_box);

            var btn_reset_cam = new Gtk.Button.from_icon_name ("view-refresh-symbolic") {
                tooltip_text = "Reset 3D camera orbit & zoom"
            };
            btn_reset_cam.clicked.connect (() => {
                cam_yaw = 0.65;
                cam_pitch = 0.48;
                cam_zoom = 1.0;
                canvas_3d.queue_draw ();
            });
            top_row.append (btn_reset_cam);
            left.append (top_row);

            var expr_row = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            expr_entry = new Gtk.Entry () {
                placeholder_text = "f(x) or z(x, y), e.g. a * x^2  or  sinc(sqrt(x^2 + y^2))",
                hexpand = true
            };
            expr_entry.add_css_class ("monospace");
            domain_x_entry = new Gtk.Entry () {
                placeholder_text = "x: -4,4",
                width_chars = 9,
                tooltip_text = "X domain (min,max)"
            };
            domain_y_entry = new Gtk.Entry () {
                placeholder_text = "y: -4,4",
                width_chars = 9,
                tooltip_text = "Y domain for 3D surface (min,max)"
            };
            expr_entry.changed.connect (schedule_replot);
            domain_x_entry.changed.connect (schedule_replot);
            domain_y_entry.changed.connect (schedule_replot);
            expr_row.append (expr_entry);
            expr_row.append (domain_x_entry);
            expr_row.append (domain_y_entry);
            left.append (expr_row);

            expr_error_lbl = new Gtk.Label ("") {
                xalign = 0,
                visible = false,
                css_classes = { "caption", "error" }
            };
            left.append (expr_error_lbl);

            // Canvas stack
            canvas_stack = new Gtk.Stack () {
                hexpand = true,
                vexpand = true,
                transition_type = Gtk.StackTransitionType.CROSSFADE
            };
            var canvas_frame = new Gtk.Frame (null) {
                hexpand = true,
                vexpand = true,
                child = canvas_stack
            };

            canvas_2d = new Gtk.DrawingArea () {
                hexpand = true,
                vexpand = true,
                content_height = 360
            };
            canvas_2d.set_draw_func (draw_2d);
            canvas_stack.add_named (canvas_2d, "2d");

            canvas_3d = new Gtk.DrawingArea () {
                hexpand = true,
                vexpand = true,
                content_height = 360,
                tooltip_text = "Drag to orbit 3D surface · Scroll to zoom"
            };
            canvas_3d.set_draw_func (draw_3d);

            var drag = new Gtk.GestureDrag ();
            drag.drag_begin.connect ((gx, gy) => {
                drag_start_yaw = cam_yaw;
                drag_start_pitch = cam_pitch;
            });
            drag.drag_update.connect ((dx, dy) => {
                cam_yaw = drag_start_yaw + dx * 0.01;
                cam_pitch = (drag_start_pitch + dy * 0.01).clamp (-1.45, 1.45);
                canvas_3d.queue_draw ();
            });
            canvas_3d.add_controller (drag);

            var scroll = new Gtk.EventControllerScroll (Gtk.EventControllerScrollFlags.VERTICAL);
            scroll.scroll.connect ((sx, sy) => {
                cam_zoom = (cam_zoom * (sy < 0 ? 1.12 : 0.89)).clamp (0.4, 3.0);
                canvas_3d.queue_draw ();
                return true;
            });
            canvas_3d.add_controller (scroll);
            canvas_stack.add_named (canvas_3d, "3d");

            left.append (canvas_frame);

            readout_lbl = new Gtk.Label ("") {
                xalign = 0,
                ellipsize = Pango.EllipsizeMode.END,
                css_classes = { "caption", "numeric", "dim-label" }
            };
            left.append (readout_lbl);

            // Live parameter sliders
            var param_grid = new Gtk.Grid () {
                column_spacing = 10,
                row_spacing = 4
            };
            lbl_a = new Gtk.Label ("a") { xalign = 0, width_chars = 11, css_classes = { "caption" } };
            lbl_b = new Gtk.Label ("b") { xalign = 0, width_chars = 11, css_classes = { "caption" } };
            lbl_c = new Gtk.Label ("c") { xalign = 0, width_chars = 11, css_classes = { "caption" } };
            scale_a = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, -5.0, 10.0, 0.05) { hexpand = true, draw_value = true };
            scale_b = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, 0.0, 10.0, 0.05) { hexpand = true, draw_value = true };
            scale_c = new Gtk.Scale.with_range (Gtk.Orientation.HORIZONTAL, -5.0, 10.0, 0.05) { hexpand = true, draw_value = true };
            scale_a.value_changed.connect (on_param_changed);
            scale_b.value_changed.connect (on_param_changed);
            scale_c.value_changed.connect (on_param_changed);

            param_grid.attach (lbl_a, 0, 0, 1, 1);
            param_grid.attach (scale_a, 1, 0, 1, 1);
            param_grid.attach (lbl_b, 0, 1, 1, 1);
            param_grid.attach (scale_b, 1, 1, 1, 1);
            param_grid.attach (lbl_c, 0, 2, 1, 1);
            param_grid.attach (scale_c, 1, 2, 1, 1);
            left.append (param_grid);
            split.set_start_child (left);

            // --- Right: Lean 4 Source & Diagnostics ---
            var right = new Gtk.Box (Gtk.Orientation.VERTICAL, 8) {
                margin_start = 8,
                margin_end = 12,
                margin_top = 10,
                margin_bottom = 12
            };
            right.append (new Gtk.Label ("Lean 4 Theorem & Directive") {
                xalign = 0,
                css_classes = { "heading" }
            });

            lean_buf = new GtkSource.Buffer (null);
            var lm = GtkSource.LanguageManager.get_default ();
            var lang = lm.get_language ("lean");
            if (lang != null) lean_buf.set_language (lang);
            lean_view = new GtkSource.View.with_buffer (lean_buf) {
                monospace = true,
                show_line_numbers = true,
                highlight_current_line = true,
                tab_width = 2,
                insert_spaces_instead_of_tabs = true,
                wrap_mode = Gtk.WrapMode.WORD_CHAR
            };
            var lean_sc = new Gtk.ScrolledWindow () {
                hexpand = true,
                vexpand = true,
                child = lean_view
            };
            right.append (new Gtk.Frame (null) { child = lean_sc, vexpand = true });

            var diag_hdr = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            diag_hdr.append (new Gtk.Label ("Verification Diagnostics") { xalign = 0, hexpand = true, css_classes = { "heading" } });
            var btn_sync_dir = new Gtk.Button.with_label ("Apply @geom") {
                tooltip_text = "Parse -- @geom2d / -- @geom3d directive from the Lean editor"
            };
            btn_sync_dir.clicked.connect (() => {
                Gtk.TextIter s, e;
                lean_buf.get_bounds (out s, out e);
                if (!apply_first_directive (lean_buf.get_text (s, e, true))) {
                    toast_overlay.add_toast (new Adw.Toast ("No -- @geom2d: or -- @geom3d: directive found"));
                }
            });
            diag_hdr.append (btn_sync_dir);
            right.append (diag_hdr);

            diag_list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.NONE,
                css_classes = { "boxed-list" }
            };
            var diag_sc = new Gtk.ScrolledWindow () {
                min_content_height = 140,
                max_content_height = 200,
                propagate_natural_height = true,
                child = diag_list
            };
            right.append (diag_sc);

            split.set_end_child (right);
            toolbar_view.set_content (split);
            toast_overlay.set_child (toolbar_view);
            this.set_child (toast_overlay);
        }

        private void apply_preset (Core.GeomPreset p) {
            active_preset = p;
            active_shade_mode = p.shade_mode;
            active_shade_lo = p.shade_lo;
            active_shade_hi = p.shade_hi;
            active_show_tangent = p.show_tangent;
            active_tangent_x = p.tangent_x;
            current_dim = p.dim;
            x_min = p.x_min;
            x_max = p.x_max;
            y_min = p.y_min;
            y_max = p.y_max;

            expr_entry.text = p.expr;
            domain_x_entry.text = @"$(p.x_min),$(p.x_max)";
            domain_y_entry.text = @"$(p.y_min),$(p.y_max)";

            lbl_a.label = p.label_a;
            lbl_b.label = p.label_b;
            lbl_c.label = p.label_c;
            scale_a.set_value (p.param_a);
            scale_b.set_value (p.param_b);
            scale_c.set_value (p.param_c);

            if (p.dim == Core.GeomDimension.DIM_3D) {
                btn_dim_3d.active = true;
                canvas_stack.visible_child_name = "3d";
            } else {
                btn_dim_2d.active = true;
                canvas_stack.visible_child_name = "2d";
            }

            if (p.lean_template.length > 0) {
                lean_buf.set_text (p.lean_template);
            }
            reparse_and_redraw ();
        }

        private bool apply_first_directive (string source) {
            var dirs = Core.LeanGeometryEngine.parse_directives (source);
            if (dirs.size == 0) return false;
            var d = dirs[0];
            active_preset = null;
            active_shade_mode = d.has_shade ? Core.ShadeMode.INTEGRAL_RANGE : Core.ShadeMode.NONE;
            active_shade_lo = d.shade_lo;
            active_shade_hi = d.shade_hi;
            active_show_tangent = d.has_tangent;
            active_tangent_x = d.tangent_x;
            current_dim = d.dim;
            x_min = d.x_min;
            x_max = d.x_max;
            y_min = d.y_min;
            y_max = d.y_max;
            expr_entry.text = d.expr;
            domain_x_entry.text = @"$(d.x_min),$(d.x_max)";
            domain_y_entry.text = @"$(d.y_min),$(d.y_max)";
            if (d.dim == Core.GeomDimension.DIM_3D) {
                btn_dim_3d.active = true;
                canvas_stack.visible_child_name = "3d";
            } else {
                btn_dim_2d.active = true;
                canvas_stack.visible_child_name = "2d";
            }
            reparse_and_redraw ();
            return true;
        }

        private void schedule_replot () {
            if (debounce_id != 0) GLib.Source.remove (debounce_id);
            debounce_id = GLib.Timeout.add (150, () => {
                debounce_id = 0;
                reparse_and_redraw ();
                return GLib.Source.REMOVE;
            });
        }

        private void on_param_changed () {
            grid_dirty = true;
            if (current_dim == Core.GeomDimension.DIM_3D) {
                canvas_3d.queue_draw ();
            } else {
                canvas_2d.queue_draw ();
            }
        }

        private void reparse_and_redraw () {
            parse_domain (domain_x_entry.text, ref x_min, ref x_max);
            parse_domain (domain_y_entry.text, ref y_min, ref y_max);
            if (x_max <= x_min) x_max = x_min + 1.0;
            if (y_max <= y_min) y_max = y_min + 1.0;

            evaluator = new Core.MathExprEvaluator (expr_entry.text);
            string? err = null;
            if (!evaluator.validate (out err) && err != null) {
                expr_error_lbl.label = err;
                expr_error_lbl.visible = true;
            } else {
                expr_error_lbl.visible = false;
            }
            grid_dirty = true;
            canvas_2d.queue_draw ();
            canvas_3d.queue_draw ();
        }

        private static void parse_domain (string raw, ref double lo, ref double hi) {
            string[] parts = raw.split (",");
            if (parts.length == 2) {
                double a = double.parse (parts[0].strip ());
                double b = double.parse (parts[1].strip ());
                if (a.is_finite () && b.is_finite () && b > a) {
                    lo = a;
                    hi = b;
                }
            }
        }

        private void draw_2d (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
            bool dark = Adw.StyleManager.get_default ().dark;
            cr.set_source_rgb (dark ? 0.11 : 0.99, dark ? 0.12 : 0.99, dark ? 0.14 : 1.0);
            cr.paint ();
            if (evaluator == null || width < 40 || height < 40) return;

            double pad_l = 48.0, pad_r = 20.0, pad_t = 20.0, pad_b = 34.0;
            double pw = width - pad_l - pad_r;
            double ph = height - pad_t - pad_b;
            double a = scale_a.get_value ();
            double b = scale_b.get_value ();
            double c = scale_c.get_value ();

            int samples = 480;
            var xs = new double[samples + 1];
            var ys = new double[samples + 1];
            double ymin = double.INFINITY;
            double ymax = -double.INFINITY;

            for (int i = 0; i <= samples; i++) {
                double x = x_min + (x_max - x_min) * ((double) i / samples);
                double y = evaluator.eval_2d (x, a, b, c);
                xs[i] = x;
                if (y.is_finite ()) {
                    ys[i] = y;
                    if (y < ymin) ymin = y;
                    if (y > ymax) ymax = y;
                } else {
                    ys[i] = double.NAN;
                }
            }
            if (!ymin.is_finite () || !ymax.is_finite ()) {
                ymin = -1.0;
                ymax = 1.0;
            }
            if ((ymax - ymin).abs () < 1e-6) {
                ymin -= 1.0;
                ymax += 1.0;
            }
            double ypad = (ymax - ymin) * 0.12;
            ymin -= ypad;
            ymax += ypad;
            if (active_shade_mode != Core.ShadeMode.NONE && ymin > 0.0) ymin = 0.0;

            MapCoord to_px = (x) => pad_l + (x - x_min) / (x_max - x_min) * pw;
            MapCoord to_py = (y) => pad_t + ph - (y - ymin) / (ymax - ymin) * ph;

            // Grid
            cr.set_line_width (1.0);
            cr.set_source_rgba (dark ? 1 : 0, dark ? 1 : 0, dark ? 1 : 0, 0.08);
            for (int g = 0; g <= 4; g++) {
                double gx = pad_l + pw * g / 4.0;
                double gy = pad_t + ph * g / 4.0;
                cr.move_to (gx, pad_t);
                cr.line_to (gx, pad_t + ph);
                cr.move_to (pad_l, gy);
                cr.line_to (pad_l + pw, gy);
            }
            cr.stroke ();

            // Axes
            cr.set_source_rgba (dark ? 0.8 : 0.25, dark ? 0.82 : 0.28, dark ? 0.86 : 0.32, 0.55);
            if (ymin <= 0.0 && ymax >= 0.0) {
                double y0 = to_py (0.0);
                cr.move_to (pad_l, y0);
                cr.line_to (pad_l + pw, y0);
            }
            if (x_min <= 0.0 && x_max >= 0.0) {
                double x0 = to_px (0.0);
                cr.move_to (x0, pad_t);
                cr.line_to (x0, pad_t + ph);
            }
            cr.stroke ();

            // Shaded integral / CI / tail region
            double shade_area = double.NAN;
            if (active_shade_mode != Core.ShadeMode.NONE) {
                double s_lo = active_shade_lo;
                double s_hi = active_shade_hi;
                if (active_preset != null) {
                    if (active_preset.id == "math_ftc") s_hi = b;
                    else if (active_preset.id == "stat_normal") { s_lo = a - c * b; s_hi = a + c * b; }
                    else if (active_preset.id == "stat_t") { s_lo = -c.abs (); s_hi = c.abs (); }
                    else if (active_preset.id == "stat_chi2") { s_hi = b; }
                }

                double y_base = to_py (0.0.clamp (ymin, ymax));
                cr.set_source_rgba (0.21, 0.52, 0.89, 0.25);
                if (active_shade_mode == Core.ShadeMode.TWO_TAILED) {
                    fill_band (cr, xs, ys, samples, x_min, s_lo, y_base, pad_l, pw, pad_t, ph, ymin, ymax);
                    fill_band (cr, xs, ys, samples, s_hi, x_max, y_base, pad_l, pw, pad_t, ph, ymin, ymax);
                    shade_area = Core.LeanGeometryEngine.numerical_integral (evaluator, x_min, s_lo, a, b, c)
                        + Core.LeanGeometryEngine.numerical_integral (evaluator, s_hi, x_max, a, b, c);
                } else {
                    fill_band (cr, xs, ys, samples, s_lo, s_hi, y_base, pad_l, pw, pad_t, ph, ymin, ymax);
                    shade_area = Core.LeanGeometryEngine.numerical_integral (evaluator, s_lo, s_hi, a, b, c);
                }
            }

            // Function curve (breaking path across non-finite / asymptote points)
            cr.set_source_rgb (0.21, 0.52, 0.89);
            cr.set_line_width (2.4);
            bool pen_down = false;
            for (int i = 0; i <= samples; i++) {
                if (!ys[i].is_finite ()) {
                    pen_down = false;
                    continue;
                }
                double px = to_px (xs[i]);
                double py = to_py (ys[i]);
                if (!pen_down) {
                    cr.move_to (px, py);
                    pen_down = true;
                } else {
                    cr.line_to (px, py);
                }
            }
            cr.stroke ();

            // Tangent line overlay
            string readout = "x ∈ [%.4f, %.4f]   y ∈ [%.4f, %.4f]".printf (x_min, x_max, ymin, ymax);
            if (active_show_tangent) {
                double tx = ((active_preset != null) ? c : active_tangent_x).clamp (x_min, x_max);
                double ty = evaluator.eval_2d (tx, a, b, c);
                double slope = Core.LeanGeometryEngine.numerical_derivative (evaluator, tx, a, b, c);
                if (ty.is_finite () && slope.is_finite ()) {
                    double dx = (x_max - x_min) * 0.22;
                    cr.set_source_rgb (0.90, 0.38, 0.14);
                    cr.set_line_width (1.8);
                    cr.set_dash (new double[] { 6.0, 4.0 }, 0.0);
                    cr.move_to (to_px (tx - dx), to_py (ty - slope * dx));
                    cr.line_to (to_px (tx + dx), to_py (ty + slope * dx));
                    cr.stroke ();
                    cr.set_dash (new double[] {}, 0.0);
                    cr.arc (to_px (tx), to_py (ty), 4.5, 0, 2 * Math.PI);
                    cr.fill ();
                    readout = "x₀ = %.4f   f(x₀) = %.4f   f'(x₀) = %.4f".printf (tx, ty, slope);
                }
            }
            if (shade_area.is_finite ()) {
                readout += "   Shaded Area ≈ %.4f".printf (shade_area);
            }
            readout_lbl.label = readout;

            // Tick labels
            cr.set_source_rgba (dark ? 0.78 : 0.32, dark ? 0.80 : 0.34, dark ? 0.85 : 0.38, 0.9);
            cr.set_font_size (10.5);
            for (int g = 0; g <= 4; g++) {
                double xv = x_min + (x_max - x_min) * g / 4.0;
                string xl = "%.2f".printf (xv);
                cr.move_to (pad_l + pw * g / 4.0 - 12, pad_t + ph + 18);
                cr.show_text (xl);

                double yv = ymax - (ymax - ymin) * g / 4.0;
                string yl = "%.2f".printf (yv);
                cr.move_to (6, pad_t + ph * g / 4.0 + 4);
                cr.show_text (yl);
            }
        }

        private void fill_band (
            Cairo.Context cr, double[] xs, double[] ys, int samples,
            double lo, double hi, double y_base,
            double pad_l, double pw, double pad_t, double ph, double ymin, double ymax
        ) {
            bool started = false;
            double first_px = pad_l;
            double last_px = pad_l;
            for (int i = 0; i <= samples; i++) {
                if (xs[i] < lo || xs[i] > hi) continue;
                if (!ys[i].is_finite ()) {
                    if (started) {
                        cr.line_to (last_px, y_base);
                        cr.line_to (first_px, y_base);
                        cr.close_path ();
                        cr.fill ();
                        started = false;
                    }
                    continue;
                }
                double px = pad_l + (xs[i] - x_min) / (x_max - x_min) * pw;
                double py = pad_t + ph - (ys[i] - ymin) / (ymax - ymin) * ph;
                if (!started) {
                    cr.move_to (px, y_base);
                    cr.line_to (px, py);
                    first_px = px;
                    started = true;
                } else {
                    cr.line_to (px, py);
                }
                last_px = px;
            }
            if (started) {
                cr.line_to (last_px, y_base);
                cr.line_to (first_px, y_base);
                cr.close_path ();
                cr.fill ();
            }
        }

        private void sample_grid () {
            if (evaluator == null) return;
            double a = scale_a.get_value ();
            double b = scale_b.get_value ();
            double c = scale_c.get_value ();
            double zmin = double.INFINITY;
            double zmax = -double.INFINITY;

            for (int i = 0; i <= GRID_N; i++) {
                double x = x_min + (x_max - x_min) * ((double) i / GRID_N);
                for (int j = 0; j <= GRID_N; j++) {
                    double y = y_min + (y_max - y_min) * ((double) j / GRID_N);
                    double z = evaluator.eval_3d (x, y, a, b, c);
                    if (z.is_finite ()) {
                        grid_z[i, j] = z;
                        if (z < zmin) zmin = z;
                        if (z > zmax) zmax = z;
                    } else {
                        grid_z[i, j] = double.NAN;
                    }
                }
            }
            if (!zmin.is_finite () || !zmax.is_finite () || (zmax - zmin).abs () < 1e-6) {
                grid_z_min = -1.0;
                grid_z_max = 1.0;
            } else {
                grid_z_min = zmin;
                grid_z_max = zmax;
            }
            grid_dirty = false;
        }

        private struct Quad {
            double depth;
            double x0; double y0;
            double x1; double y1;
            double x2; double y2;
            double x3; double y3;
            double t; // normalized height [0, 1]
        }

        private void project_3d (
            double nx, double ny, double nz, double cx, double cy, double scale,
            out double sx, out double sy, out double depth
        ) {
            double cyaw = Math.cos (cam_yaw), syaw = Math.sin (cam_yaw);
            double cp = Math.cos (cam_pitch), sp = Math.sin (cam_pitch);
            double rx = nx * cyaw - ny * syaw;
            double ry = nx * syaw + ny * cyaw;
            double rz = nz;
            double y2 = ry * cp - rz * sp;
            double z2 = ry * sp + rz * cp;
            double persp = 4.2 / (4.2 + y2 * 0.65);
            sx = cx + rx * scale * persp;
            sy = cy - z2 * scale * persp;
            depth = y2;
        }

        private void draw_3d (Gtk.DrawingArea area, Cairo.Context cr, int width, int height) {
            bool dark = Adw.StyleManager.get_default ().dark;
            cr.set_source_rgb (dark ? 0.10 : 0.97, dark ? 0.11 : 0.98, dark ? 0.13 : 0.99);
            cr.paint ();
            if (evaluator == null || width < 40 || height < 40) return;
            if (grid_dirty) sample_grid ();

            double cx = width / 2.0;
            double cy = height / 2.0 + 10.0;
            double scale = double.min (width, height) * 0.28 * cam_zoom;

            var quads = new Gee.ArrayList<Quad?> ();
            double zspan = grid_z_max - grid_z_min;

            for (int i = 0; i < GRID_N; i++) {
                double nx0 = -1.0 + 2.0 * i / GRID_N;
                double nx1 = -1.0 + 2.0 * (i + 1) / GRID_N;
                for (int j = 0; j < GRID_N; j++) {
                    double z00 = grid_z[i, j];
                    double z10 = grid_z[i + 1, j];
                    double z11 = grid_z[i + 1, j + 1];
                    double z01 = grid_z[i, j + 1];
                    if (!z00.is_finite () || !z10.is_finite () || !z11.is_finite () || !z01.is_finite ()) continue;

                    double ny0 = -1.0 + 2.0 * j / GRID_N;
                    double ny1 = -1.0 + 2.0 * (j + 1) / GRID_N;
                    double t00 = (z00 - grid_z_min) / zspan;
                    double t10 = (z10 - grid_z_min) / zspan;
                    double t11 = (z11 - grid_z_min) / zspan;
                    double t01 = (z01 - grid_z_min) / zspan;

                    double sx0, sy0, d0, sx1, sy1, d1, sx2, sy2, d2, sx3, sy3, d3;
                    project_3d (nx0, ny0, t00 * 1.4 - 0.7, cx, cy, scale, out sx0, out sy0, out d0);
                    project_3d (nx1, ny0, t10 * 1.4 - 0.7, cx, cy, scale, out sx1, out sy1, out d1);
                    project_3d (nx1, ny1, t11 * 1.4 - 0.7, cx, cy, scale, out sx2, out sy2, out d2);
                    project_3d (nx0, ny1, t01 * 1.4 - 0.7, cx, cy, scale, out sx3, out sy3, out d3);

                    Quad q = Quad () {
                        depth = (d0 + d1 + d2 + d3) * 0.25,
                        x0 = sx0, y0 = sy0, x1 = sx1, y1 = sy1,
                        x2 = sx2, y2 = sy2, x3 = sx3, y3 = sy3,
                        t = (t00 + t10 + t11 + t01) * 0.25
                    };
                    quads.add (q);
                }
            }

            // Back-to-front painter's sort
            quads.sort ((a, b) => (a.depth > b.depth) ? -1 : ((a.depth < b.depth) ? 1 : 0));

            cr.set_line_width (0.6);
            foreach (var q in quads) {
                double t = q.t.clamp (0.0, 1.0);
                // Smooth scientific blue -> teal -> amber ramp
                double r = 0.16 + 0.78 * t;
                double g = 0.38 + 0.42 * (1.0 - (t - 0.5).abs () * 1.4);
                double b = 0.82 * (1.0 - t * 0.8);
                cr.set_source_rgba (r, g, b, 0.88);
                cr.move_to (q.x0, q.y0);
                cr.line_to (q.x1, q.y1);
                cr.line_to (q.x2, q.y2);
                cr.line_to (q.x3, q.y3);
                cr.close_path ();
                cr.fill_preserve ();
                cr.set_source_rgba (dark ? 0.05 : 0.15, dark ? 0.06 : 0.18, dark ? 0.08 : 0.22, 0.35);
                cr.stroke ();
            }

            // Draw labeled X / Y / Z axes
            draw_3d_axis (cr, -1, -1, -0.7, 1.15, -1, -0.7, cx, cy, scale, @"X [$(x_min),$(x_max)]", 0.9, 0.35, 0.35);
            draw_3d_axis (cr, -1, -1, -0.7, -1, 1.15, -0.7, cx, cy, scale, @"Y [$(y_min),$(y_max)]", 0.35, 0.78, 0.45);
            draw_3d_axis (cr, -1, -1, -0.7, -1, -1, 0.95, cx, cy, scale, "Z", 0.35, 0.62, 0.95);

            readout_lbl.label = "z ∈ [%.4f, %.4f] · Drag to rotate · Scroll to zoom".printf (grid_z_min, grid_z_max);
        }

        private async void export_plot_async () {
            var dialog = new Gtk.FileDialog () {
                title = "Export Plot (SVG or PDF)",
                initial_name = "plot.svg"
            };
            var filters = new GLib.ListStore (typeof (Gtk.FileFilter));
            var svg_filter = new Gtk.FileFilter () { name = "SVG Vector Graphics (*.svg)" };
            svg_filter.add_pattern ("*.svg");
            var pdf_filter = new Gtk.FileFilter () { name = "PDF Document (*.pdf)" };
            pdf_filter.add_pattern ("*.pdf");
            filters.append (svg_filter);
            filters.append (pdf_filter);
            dialog.set_filters (filters);

            try {
                var parent_win = this.get_root () as Gtk.Window;
                var file = yield dialog.save (parent_win, null);
                if (file == null) return;
                string? path = file.get_path ();
                if (path == null || path.length == 0) return;

                const int W = 800;
                const int H = 560;
                Cairo.Surface surface;
                if (path.down ().has_suffix (".pdf")) {
                    surface = new Cairo.PdfSurface (path, W, H);
                } else {
                    if (!path.down ().has_suffix (".svg")) path += ".svg";
                    surface = new Cairo.SvgSurface (path, W, H);
                }
                var cr = new Cairo.Context (surface);
                if (current_dim == Core.GeomDimension.DIM_3D) {
                    draw_3d (canvas_3d, cr, W, H);
                } else {
                    draw_2d (canvas_2d, cr, W, H);
                }
                surface.flush ();
                surface.finish ();
                toast_overlay.add_toast (new Adw.Toast (@"Exported plot to $(GLib.Path.get_basename (path))"));
            } catch (GLib.Error e) {
                if (!(e is Gtk.DialogError.DISMISSED)) {
                    toast_overlay.add_toast (new Adw.Toast (@"Export failed: $(e.message)"));
                }
            }
        }

        private void draw_3d_axis (
            Cairo.Context cr, double x0, double y0, double z0, double x1, double y1, double z1,
            double cx, double cy, double scale, string label, double r, double g, double b
        ) {
            double sx0, sy0, d0, sx1, sy1, d1;
            project_3d (x0, y0, z0, cx, cy, scale, out sx0, out sy0, out d0);
            project_3d (x1, y1, z1, cx, cy, scale, out sx1, out sy1, out d1);
            cr.set_source_rgba (r, g, b, 0.85);
            cr.set_line_width (1.6);
            cr.move_to (sx0, sy0);
            cr.line_to (sx1, sy1);
            cr.stroke ();
            cr.set_font_size (10.5);
            cr.move_to (sx1 + 4, sy1 + 3);
            cr.show_text (label);
        }

        private async void run_verify_async () {
            if (verify_cancellable != null) {
                verify_cancellable.cancel ();
            }
            verify_cancellable = new GLib.Cancellable ();
            btn_verify.sensitive = false;
            status_badge.label = "Verifying…";

            Gtk.TextIter s, e;
            lean_buf.get_bounds (out s, out e);
            string code = lean_buf.get_text (s, e, true);
            apply_first_directive (code);

            var res = yield Runners.LeanRunner.check_code_async (code, project_dir, verify_cancellable);
            btn_verify.sensitive = true;

            // Clear diagnostic rows
            Gtk.Widget? child = diag_list.get_first_child ();
            while (child != null) {
                Gtk.Widget? next = child.get_next_sibling ();
                diag_list.remove (child);
                child = next;
            }

            if (!res.lean_available) {
                status_badge.label = "Lean not installed";
                add_diag_row ("information", "Lean 4 Missing", res.stderr_text);
            } else if (res.proof_complete) {
                status_badge.label = @"Verified ($(res.duration_ms) ms)";
                add_diag_row ("information", "Proof Complete", @"Checked with $(res.runtime_used) — 0 errors, no sorry, no unsolved goals.");
            } else if (res.has_unsolved_goals) {
                status_badge.label = @"$(res.unsolved_goals_count) unsolved goal(s)";
            } else if (res.has_sorry && res.error_count == 0) {
                status_badge.label = @"Incomplete ($(res.sorry_count) sorry)";
            } else if (res.timed_out) {
                status_badge.label = "Timed out";
                add_diag_row ("error", "Verification Timeout", res.stderr_text);
            } else {
                status_badge.label = @"$(res.error_count) error(s)";
            }

            foreach (var d in res.diagnostics) {
                add_diag_row (d.severity, @"Line $(d.line):$(d.column) · $(d.severity)", d.message);
            }
            if (res.diagnostics.size == 0 && !res.proof_complete && res.lean_available && res.stderr_text.strip ().length > 0) {
                add_diag_row ("error", "Lean Output", res.stderr_text.strip ());
            }
        }

        private void add_diag_row (string severity, string title, string message) {
            var row = new Adw.ActionRow () {
                use_markup = false,
                title = title,
                subtitle = message
            };
            string icon = (severity == "error") ? "dialog-error-symbolic"
                : (severity == "warning") ? "dialog-warning-symbolic"
                : "emblem-ok-symbolic";
            row.add_prefix (new Gtk.Image.from_icon_name (icon));
            diag_list.append (row);
        }
    }
}
