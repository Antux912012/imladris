/*
 * SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
 * SPDX-License-Identifier: Apache-2.0
 */

namespace Imladris.Core {

    public enum GeomDimension {
        DIM_2D,
        DIM_3D
    }

    public enum ShadeMode {
        NONE,
        INTEGRAL_RANGE,
        CENTRAL_CI,
        TWO_TAILED
    }

    public class GeomPreset : GLib.Object {
        public string id { get; set; default = ""; }
        public string category { get; set; default = "Mathematics"; }
        public string title { get; set; default = ""; }
        public string description { get; set; default = ""; }
        public GeomDimension dim { get; set; default = GeomDimension.DIM_2D; }
        public string expr { get; set; default = "sin(x)"; }
        public double x_min { get; set; default = -3.14159; }
        public double x_max { get; set; default = 3.14159; }
        public double y_min { get; set; default = -2.0; }
        public double y_max { get; set; default = 2.0; }
        public double param_a { get; set; default = 1.0; }
        public double param_b { get; set; default = 1.0; }
        public double param_c { get; set; default = 0.0; }
        public string label_a { get; set; default = "a"; }
        public string label_b { get; set; default = "b"; }
        public string label_c { get; set; default = "c"; }
        public ShadeMode shade_mode { get; set; default = ShadeMode.NONE; }
        public double shade_lo { get; set; default = 0.0; }
        public double shade_hi { get; set; default = 1.0; }
        public bool show_tangent { get; set; default = false; }
        public double tangent_x { get; set; default = 0.5; }
        public string lean_template { get; set; default = ""; }
    }

    public class GeomDirective : GLib.Object {
        public GeomDimension dim { get; set; default = GeomDimension.DIM_2D; }
        public string expr { get; set; default = ""; }
        public string title { get; set; default = ""; }
        public double x_min { get; set; default = -4.0; }
        public double x_max { get; set; default = 4.0; }
        public double y_min { get; set; default = -4.0; }
        public double y_max { get; set; default = 4.0; }
        public bool has_shade { get; set; default = false; }
        public double shade_lo { get; set; default = 0.0; }
        public double shade_hi { get; set; default = 1.0; }
        public bool has_tangent { get; set; default = false; }
        public double tangent_x { get; set; default = 0.0; }
    }

    /**
     * Safe recursive-descent math expression parser and evaluator for the
     * Lean 4 2D/3D Geometrical Theorem Viewer.
     *
     * Operator precedence (highest to lowest):
     *   1. Parentheses, numbers, variables, constants (pi, e), functions
     *   2. Power `^` (RIGHT-associative: 2^3^2 = 512)
     *   3. Unary `+` / `-` (LOOSER than `^`, so `-x^2` = `-(x^2)`!)
     *   4. `*`, `/`
     *   5. `+`, `-`
     */
    public class MathExprEvaluator : GLib.Object {
        private string src = "";
        private int pos = 0;
        public string? error_message { get; private set; default = null; }

        private double var_x = 0.0;
        private double var_y = 0.0;
        private double var_a = 1.0;
        private double var_b = 1.0;
        private double var_c = 0.0;

        public MathExprEvaluator (string expression) {
            this.src = expression.strip ();
        }

        public double eval_2d (double x, double a = 1.0, double b = 1.0, double c = 0.0) {
            return eval_3d (x, 0.0, a, b, c);
        }

        public double eval_3d (double x, double y, double a = 1.0, double b = 1.0, double c = 0.0) {
            this.var_x = x;
            this.var_y = y;
            this.var_a = a;
            this.var_b = b;
            this.var_c = c;
            this.pos = 0;
            this.error_message = null;
            if (src.length == 0) {
                error_message = "Empty expression";
                return double.NAN;
            }
            double val = parse_add_sub ();
            skip_ws ();
            if (error_message == null && pos < src.length) {
                error_message = @"Unexpected token near '$(src.substring (pos))'";
                return double.NAN;
            }
            return val;
        }

        public bool validate (out string? err) {
            eval_3d (0.5, 0.5, 1.0, 1.0, 0.0);
            err = error_message;
            return error_message == null;
        }

        private void skip_ws () {
            while (pos < src.length && src[pos].isspace ()) pos++;
        }

        private double parse_add_sub () {
            double left = parse_mul_div ();
            while (error_message == null) {
                skip_ws ();
                if (pos >= src.length) break;
                char ch = src[pos];
                if (ch == '+') {
                    pos++;
                    left += parse_mul_div ();
                } else if (ch == '-') {
                    pos++;
                    left -= parse_mul_div ();
                } else {
                    break;
                }
            }
            return left;
        }

        private double parse_mul_div () {
            double left = parse_unary ();
            while (error_message == null) {
                skip_ws ();
                if (pos >= src.length) break;
                char ch = src[pos];
                if (ch == '*') {
                    pos++;
                    left *= parse_unary ();
                } else if (ch == '/') {
                    pos++;
                    double right = parse_unary ();
                    left = (right == 0.0) ? double.NAN : (left / right);
                } else {
                    break;
                }
            }
            return left;
        }

        // Unary minus binds LOOSER than `^`, so `-x^2` evaluates as `-(x^2)`
        private double parse_unary () {
            skip_ws ();
            if (pos < src.length) {
                char ch = src[pos];
                if (ch == '-') {
                    pos++;
                    return -parse_unary ();
                }
                if (ch == '+') {
                    pos++;
                    return parse_unary ();
                }
            }
            return parse_power ();
        }

        // Right-associative exponentiation: 2^3^2 == 2^(3^2)
        private double parse_power () {
            double base_val = parse_primary ();
            skip_ws ();
            if (error_message == null && pos < src.length && src[pos] == '^') {
                pos++;
                double exp_val = parse_unary ();
                return Math.pow (base_val, exp_val);
            }
            return base_val;
        }

        private double parse_primary () {
            skip_ws ();
            if (pos >= src.length) {
                error_message = "Unexpected end of expression";
                return double.NAN;
            }
            char ch = src[pos];
            if (ch == '(') {
                pos++;
                double v = parse_add_sub ();
                skip_ws ();
                if (pos >= src.length || src[pos] != ')') {
                    error_message = "Missing closing ')'";
                    return double.NAN;
                }
                pos++;
                return v;
            }
            if (ch.isdigit () || ch == '.') {
                int start = pos;
                while (pos < src.length && (src[pos].isdigit () || src[pos] == '.')) pos++;
                if (pos < src.length && (src[pos] == 'e' || src[pos] == 'E')) {
                    pos++;
                    if (pos < src.length && (src[pos] == '+' || src[pos] == '-')) pos++;
                    while (pos < src.length && src[pos].isdigit ()) pos++;
                }
                return double.parse (src.substring (start, pos - start));
            }
            if (ch.isalpha () || ch == '_') {
                int start = pos;
                while (pos < src.length && (src[pos].isalnum () || src[pos] == '_')) pos++;
                string ident = src.substring (start, pos - start).down ();
                skip_ws ();
                if (pos < src.length && src[pos] == '(') {
                    pos++;
                    var args = new Gee.ArrayList<double?> ();
                    skip_ws ();
                    if (pos < src.length && src[pos] != ')') {
                        args.add (parse_add_sub ());
                        while (error_message == null) {
                            skip_ws ();
                            if (pos < src.length && src[pos] == ',') {
                                pos++;
                                args.add (parse_add_sub ());
                            } else {
                                break;
                            }
                        }
                    }
                    skip_ws ();
                    if (pos >= src.length || src[pos] != ')') {
                        error_message = @"Missing ')' after function '$ident'";
                        return double.NAN;
                    }
                    pos++;
                    return call_func (ident, args);
                }
                return resolve_var (ident);
            }
            error_message = @"Unexpected character '$ch'";
            return double.NAN;
        }

        private double resolve_var (string name) {
            switch (name) {
            case "x":
            case "t":
                return var_x;
            case "y":
                return var_y;
            case "a":
                return var_a;
            case "b":
                return var_b;
            case "c":
                return var_c;
            case "pi":
                return Math.PI;
            case "e":
                return Math.E;
            default:
                error_message = @"Unknown identifier '$name'";
                return double.NAN;
            }
        }

        private double call_func (string name, Gee.ArrayList<double?> args) {
            if (args.size == 1) {
                double u = args[0] ?? double.NAN;
                switch (name) {
                case "sin": return Math.sin (u);
                case "cos": return Math.cos (u);
                case "tan": return Math.tan (u);
                case "asin": return Math.asin (u);
                case "acos": return Math.acos (u);
                case "atan": return Math.atan (u);
                case "sinh": return Math.sinh (u);
                case "cosh": return Math.cosh (u);
                case "tanh": return Math.tanh (u);
                case "exp": return Math.exp (u);
                case "log":
                case "ln":
                    return (u > 0.0) ? Math.log (u) : double.NAN;
                case "sqrt":
                    return (u >= 0.0) ? Math.sqrt (u) : double.NAN;
                case "abs": return u.abs ();
                case "floor": return Math.floor (u);
                case "ceil": return Math.ceil (u);
                case "sinc":
                    // Removable singularity at 0 -> 1.0
                    return (u.abs () < 1e-7) ? 1.0 : (Math.sin (u) / u);
                case "lgamma": return Math.lgamma (u);
                case "gamma": return Math.tgamma (u);
                }
            }
            if (args.size == 2) {
                double u = args[0] ?? double.NAN;
                double v = args[1] ?? double.NAN;
                switch (name) {
                case "pow": return Math.pow (u, v);
                case "min": return double.min (u, v);
                case "max": return double.max (u, v);
                case "atan2": return Math.atan2 (u, v);
                case "tpdf":
                    // Student-t PDF in log-space (no overflow for large nu)
                    if (v <= 0.0) return double.NAN;
                    double lp = Math.lgamma ((v + 1.0) / 2.0) - Math.lgamma (v / 2.0)
                        - 0.5 * Math.log (v * Math.PI)
                        - ((v + 1.0) / 2.0) * Math.log (1.0 + (u * u) / v);
                    return Math.exp (lp);
                case "chi2pdf":
                    // Chi-squared PDF in log-space
                    if (v <= 0.0 || u < 0.0) return double.NAN;
                    if (u == 0.0) {
                        if (v > 2.0) return 0.0;
                        if (v == 2.0) return 0.5;
                        return double.NAN;
                    }
                    double k2 = v / 2.0;
                    double lq = (k2 - 1.0) * Math.log (u) - (u / 2.0) - k2 * Math.log (2.0) - Math.lgamma (k2);
                    return Math.exp (lq);
                }
            }
            if (args.size == 3 && name == "normalpdf") {
                double u = args[0] ?? double.NAN;
                double mu = args[1] ?? double.NAN;
                double sigma = args[2] ?? double.NAN;
                if (sigma <= 0.0) return double.NAN;
                double z = (u - mu) / sigma;
                return (1.0 / (sigma * Math.sqrt (2.0 * Math.PI))) * Math.exp (-0.5 * z * z);
            }
            if (args.size == 3 && name == "bivnorm") {
                double u = args[0] ?? double.NAN;
                double v = args[1] ?? double.NAN;
                double rho_raw = args[2] ?? 0.0;
                double rho = rho_raw.clamp (-0.98, 0.98);
                double denom = 1.0 - rho * rho;
                double q = (u * u - 2.0 * rho * u * v + v * v) / denom;
                return (1.0 / (2.0 * Math.PI * Math.sqrt (denom))) * Math.exp (-0.5 * q);
            }
            error_message = @"Unknown function '$name' with $(args.size) arg(s)";
            return double.NAN;
        }
    }

    public class LeanGeometryEngine : GLib.Object {

        public static double numerical_derivative (MathExprEvaluator ev, double x0, double a, double b, double c) {
            double h = 6e-6 * double.max (1.0, x0.abs ());
            double f1 = ev.eval_2d (x0 + h, a, b, c);
            double f0 = ev.eval_2d (x0 - h, a, b, c);
            if (!f1.is_finite () || !f0.is_finite ()) return double.NAN;
            return (f1 - f0) / (2.0 * h);
        }

        /** Composite Simpson's rule over [lo, hi]. Returns NaN if non-finite samples occur. */
        public static double numerical_integral (MathExprEvaluator ev, double lo, double hi, double a, double b, double c, int steps = 200) {
            if (!lo.is_finite () || !hi.is_finite ()) return double.NAN;
            if (hi <= lo) return 0.0;
            int n = (steps % 2 == 0) ? steps : steps + 1;
            double h = (hi - lo) / n;
            double sum = 0.0;
            for (int i = 0; i <= n; i++) {
                double x = lo + i * h;
                double fx = ev.eval_2d (x, a, b, c);
                if (!fx.is_finite ()) return double.NAN;
                if (i == 0 || i == n) sum += fx;
                else if (i % 2 == 1) sum += 4.0 * fx;
                else sum += 2.0 * fx;
            }
            return sum * h / 3.0;
        }

        /** Parse `-- @geom2d: key=val; ...` or `-- @geom3d: ...` directives from Lean source. */
        public static Gee.ArrayList<GeomDirective> parse_directives (string lean_source) {
            var out_list = new Gee.ArrayList<GeomDirective> ();
            foreach (string raw_line in lean_source.split ("\n")) {
                string trimmed = raw_line.strip ();
                GeomDimension dim;
                string payload;
                if (trimmed.has_prefix ("-- @geom2d:")) {
                    dim = GeomDimension.DIM_2D;
                    payload = trimmed.substring ("-- @geom2d:".length).strip ();
                } else if (trimmed.has_prefix ("-- @geom3d:")) {
                    dim = GeomDimension.DIM_3D;
                    payload = trimmed.substring ("-- @geom3d:".length).strip ();
                } else {
                    continue;
                }
                var d = new GeomDirective ();
                d.dim = dim;
                foreach (string part in payload.split (";")) {
                    string p = part.strip ();
                    int eq = p.index_of_char ('=');
                    if (eq <= 0) continue;
                    string k = p.substring (0, eq).strip ().down ();
                    string v = p.substring (eq + 1).strip ();
                    if (k == "expr") d.expr = v;
                    else if (k == "title" || k == "label") d.title = v;
                    else if (k == "domain" || k == "x") {
                        string[] rng = v.split (",");
                        if (rng.length == 2) {
                            double lo = double.parse (rng[0].strip ());
                            double hi = double.parse (rng[1].strip ());
                            if (lo.is_finite () && hi.is_finite () && hi > lo) {
                                d.x_min = lo;
                                d.x_max = hi;
                            }
                        }
                    } else if (k == "y") {
                        string[] rng = v.split (",");
                        if (rng.length == 2) {
                            double lo = double.parse (rng[0].strip ());
                            double hi = double.parse (rng[1].strip ());
                            if (lo.is_finite () && hi.is_finite () && hi > lo) {
                                d.y_min = lo;
                                d.y_max = hi;
                            }
                        }
                    } else if (k == "shade") {
                        string[] rng = v.split (",");
                        if (rng.length == 2) {
                            double lo = double.parse (rng[0].strip ());
                            double hi = double.parse (rng[1].strip ());
                            if (lo.is_finite () && hi.is_finite () && hi > lo) {
                                d.has_shade = true;
                                d.shade_lo = lo;
                                d.shade_hi = hi;
                            }
                        }
                    } else if (k == "tangent") {
                        double tx = double.parse (v);
                        if (tx.is_finite ()) {
                            d.has_tangent = true;
                            d.tangent_x = tx;
                        }
                    }
                }
                if (d.expr.length > 0) out_list.add (d);
            }
            return out_list;
        }

        public static Gee.ArrayList<GeomPreset> get_presets () {
            var list = new Gee.ArrayList<GeomPreset> ();

            // --- Pure Mathematics (2D) ---
            list.add (new GeomPreset () {
                id = "math_ftc", category = "Mathematics", title = "2D · FTC / Riemann Area (a·x²)",
                description = "Demonstrates the Fundamental Theorem of Calculus with shaded integral [0, b] and tangent slope.",
                dim = GeomDimension.DIM_2D, expr = "a * x^2", x_min = -1.0, x_max = 3.5,
                param_a = 1.0, param_b = 2.0, param_c = 1.0, label_a = "Scale (a)", label_b = "Upper b", label_c = "Tangent x₀",
                shade_mode = ShadeMode.INTEGRAL_RANGE, shade_lo = 0.0, shade_hi = 2.0, show_tangent = true, tangent_x = 1.0,
                lean_template = "-- @geom2d: expr=a * x^2; domain=-1,3.5; shade=0,2; tangent=1; label=FTC Area\ntheorem square_nonneg (x : Int) : x * x ≥ 0 := by\n  omega\n"
            });
            list.add (new GeomPreset () {
                id = "math_mvt", category = "Mathematics", title = "2D · Cubic Curve & Tangent (x³ - a·x)",
                description = "Mean Value Theorem visualization showing critical points and instantaneous derivative f'(x₀).",
                dim = GeomDimension.DIM_2D, expr = "x^3 - a * x", x_min = -2.5, x_max = 2.5,
                param_a = 3.0, param_b = 0.0, param_c = 1.0, label_a = "Linear (a)", label_b = "Unused", label_c = "Tangent x₀",
                show_tangent = true, tangent_x = 1.0,
                lean_template = "-- @geom2d: expr=x^3 - 3 * x; domain=-2.5,2.5; tangent=1; label=MVT Cubic\ntheorem add_comm_nat (m n : Nat) : m + n = n + m := by\n  exact Nat.add_comm m n\n"
            });
            // --- Pure Mathematics (3D) ---
            list.add (new GeomPreset () {
                id = "math_saddle", category = "Mathematics", title = "3D · Hyperbolic Paraboloid (Saddle)",
                description = "z = a·x² - b·y² demonstrating a critical point at (0,0) with indefinite Hessian (det H < 0).",
                dim = GeomDimension.DIM_3D, expr = "a * x^2 - b * y^2", x_min = -2.0, x_max = 2.0, y_min = -2.0, y_max = 2.0,
                param_a = 1.0, param_b = 1.0, param_c = 0.0, label_a = "X Curv (a)", label_b = "Y Curv (b)", label_c = "Unused",
                lean_template = "-- @geom3d: expr=x^2 - y^2; x=-2,2; y=-2,2; title=Saddle Point\ntheorem diff_squares (a b : Int) : a*a - b*b = (a - b) * (a + b) := by\n  omega\n"
            });
            list.add (new GeomPreset () {
                id = "math_monkey", category = "Mathematics", title = "3D · Monkey Saddle (x³ - 3xy²)",
                description = "Classic differential geometry degenerate critical point with three downward valleys.",
                dim = GeomDimension.DIM_3D, expr = "a * (x^3 - 3 * x * y^2)", x_min = -1.5, x_max = 1.5, y_min = -1.5, y_max = 1.5,
                param_a = 0.5, param_b = 1.0, param_c = 0.0, label_a = "Scale (a)", label_b = "Unused", label_c = "Unused",
                lean_template = "-- @geom3d: expr=0.5 * (x^3 - 3 * x * y^2); x=-1.5,1.5; y=-1.5,1.5; title=Monkey Saddle\nexample (n : Nat) : n + 0 = n := rfl\n"
            });

            // --- Physics (2D & 3D) ---
            list.add (new GeomPreset () {
                id = "phys_osc", category = "Physics", title = "2D · Damped Harmonic Oscillator",
                description = "x(t) = a · exp(-b·t) · cos(c·t) showing underdamped exponential decay.",
                dim = GeomDimension.DIM_2D, expr = "a * exp(-b * x) * cos(c * x)", x_min = 0.0, x_max = 10.0,
                param_a = 1.0, param_b = 0.35, param_c = 3.0, label_a = "Amp (a)", label_b = "Damp (b)", label_c = "Freq (c)",
                lean_template = "-- @geom2d: expr=exp(-0.35 * x) * cos(3 * x); domain=0,10; label=Damped Oscillator\ntheorem energy_pos (n : Nat) : n + 1 > 0 := by\n  omega\n"
            });
            list.add (new GeomPreset () {
                id = "phys_qbox", category = "Physics", title = "2D · Quantum Particle-in-a-Box |ψₙ|²",
                description = "Probability density (2/L)·sin²(nπx/L) displaying standing-wave nodes.",
                dim = GeomDimension.DIM_2D, expr = "(2 / a) * sin(b * pi * x / a)^2", x_min = 0.0, x_max = 1.0,
                param_a = 1.0, param_b = 2.0, param_c = 0.0, label_a = "Width (a)", label_b = "Mode n (b)", label_c = "Unused",
                shade_mode = ShadeMode.INTEGRAL_RANGE, shade_lo = 0.0, shade_hi = 1.0,
                lean_template = "-- @geom2d: expr=2 * sin(2 * pi * x)^2; domain=0,1; shade=0,1; label=Quantum Box\nexample : (1 : Nat) + 1 = 2 := by decide\n"
            });
            list.add (new GeomPreset () {
                id = "phys_sinc3d", category = "Physics", title = "3D · Radial Sinc Diffraction Wave",
                description = "z = sinc(a · √(x²+y²)) with removable singularity safely resolved to 1 at origin.",
                dim = GeomDimension.DIM_3D, expr = "sinc(a * sqrt(x^2 + y^2))", x_min = -10.0, x_max = 10.0, y_min = -10.0, y_max = 10.0,
                param_a = 1.0, param_b = 1.0, param_c = 0.0, label_a = "Wave k (a)", label_b = "Unused", label_c = "Unused",
                lean_template = "-- @geom3d: expr=sinc(sqrt(x^2 + y^2)); x=-10,10; y=-10,10; title=Radial Sinc\nexample (p q : Prop) (hp : p) (hq : q) : p ∧ q := ⟨hp, hq⟩\n"
            });
            list.add (new GeomPreset () {
                id = "phys_packet", category = "Physics", title = "3D · Gaussian Wave Packet",
                description = "z = exp(-(x²+y²)/(2σ²)) · cos(k·x) localized wavepacket interference.",
                dim = GeomDimension.DIM_3D, expr = "exp(-(x^2 + y^2) / (2 * a^2)) * cos(b * x)", x_min = -4.0, x_max = 4.0, y_min = -4.0, y_max = 4.0,
                param_a = 1.5, param_b = 3.0, param_c = 0.0, label_a = "Width σ (a)", label_b = "Wave k (b)", label_c = "Unused",
                lean_template = "-- @geom3d: expr=exp(-(x^2 + y^2) / 4.5) * cos(3 * x); x=-4,4; y=-4,4; title=Gaussian Packet\nexample (p : Prop) : p → p := fun h => h\n"
            });

            // --- Statistics (2D & 3D) ---
            list.add (new GeomPreset () {
                id = "stat_normal", category = "Statistics", title = "2D · Normal PDF & 95% CI",
                description = "Normalized Gaussian density with shaded central confidence interval [μ - 1.96σ, μ + 1.96σ].",
                dim = GeomDimension.DIM_2D, expr = "normalpdf(x, a, b)", x_min = -4.0, x_max = 4.0,
                param_a = 0.0, param_b = 1.0, param_c = 1.96, label_a = "Mean μ (a)", label_b = "SD σ (b)", label_c = "z crit (c)",
                shade_mode = ShadeMode.CENTRAL_CI, shade_lo = -1.96, shade_hi = 1.96,
                lean_template = "-- @geom2d: expr=normalpdf(x, 0, 1); domain=-4,4; shade=-1.96,1.96; label=Normal 95% CI\nexample (n : Nat) : n ≤ n := Nat.le_refl n\n"
            });
            list.add (new GeomPreset () {
                id = "stat_t", category = "Statistics", title = "2D · Student-t PDF (Log-Space Stable)",
                description = "Heavy-tailed t-distribution computed via lgamma to prevent overflow at large degrees of freedom.",
                dim = GeomDimension.DIM_2D, expr = "tpdf(x, a)", x_min = -5.0, x_max = 5.0,
                param_a = 3.0, param_b = 1.0, param_c = 2.0, label_a = "df ν (a)", label_b = "Unused", label_c = "Tail |t| (c)",
                shade_mode = ShadeMode.TWO_TAILED, shade_lo = -2.0, shade_hi = 2.0,
                lean_template = "-- @geom2d: expr=tpdf(x, 3); domain=-5,5; label=Student-t (df=3)\nexample (a b : Nat) (h : a = b) : b = a := h.symm\n"
            });
            list.add (new GeomPreset () {
                id = "stat_chi2", category = "Statistics", title = "2D · Chi-Squared PDF (χ²ₖ)",
                description = "Chi-squared density for hypothesis testing & goodness-of-fit computed stably with lgamma.",
                dim = GeomDimension.DIM_2D, expr = "chi2pdf(x, a)", x_min = 0.0, x_max = 18.0,
                param_a = 4.0, param_b = 9.49, param_c = 0.0, label_a = "df k (a)", label_b = "Crit (b)", label_c = "Unused",
                shade_mode = ShadeMode.INTEGRAL_RANGE, shade_lo = 0.0, shade_hi = 9.49,
                lean_template = "-- @geom2d: expr=chi2pdf(x, 4); domain=0,18; shade=0,9.49; label=Chi-Squared df=4\nexample : 4 > 0 := by decide\n"
            });
            list.add (new GeomPreset () {
                id = "stat_bivnorm", category = "Statistics", title = "3D · Bivariate Normal Density",
                description = "Joint density of correlated standard normals with adjustable correlation ρ ∈ [-0.98, 0.98].",
                dim = GeomDimension.DIM_3D, expr = "bivnorm(x, y, a)", x_min = -3.0, x_max = 3.0, y_min = -3.0, y_max = 3.0,
                param_a = 0.6, param_b = 0.0, param_c = 0.0, label_a = "Corr ρ (a)", label_b = "Unused", label_c = "Unused",
                lean_template = "-- @geom3d: expr=bivnorm(x, y, 0.6); x=-3,3; y=-3,3; title=Bivariate Normal\nexample (p q : Prop) : p ∧ q → q ∧ p := fun ⟨hp, hq⟩ => ⟨hq, hp⟩\n"
            });

            return list;
        }
    }
}
