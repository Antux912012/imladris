// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using Adw;
using Soup;
using Json;

namespace Imladris.Bridges.Taniquetil {

    /**
     * Self-contained, zero-CDN 3D C-alpha backbone + pLDDT ribbon viewer
     * for AlphaFold Protein Structure Database (AFDB) PDB models.
     */
    public class Structure3DWindow : Adw.Window {

        private string entry_id;
        private string pdb_url;

        private Soup.Session http_session;
        private GLib.Cancellable? cancellable = null;

        private Adw.WindowTitle window_title;
        private Gtk.Stack content_stack;
        private Adw.StatusPage error_page;
        private WebKit.WebView web_view;
        private Gtk.ToggleButton btn_spin;
        private Gtk.Button btn_reset;

        public Structure3DWindow (Gtk.Window? parent, string entry_id, string pdb_url) {
            GLib.Object (
                transient_for: parent,
                modal: false,
                title: "Taniquetil 3D Structure Viewer",
                default_width: 760,
                default_height: 580
            );

            this.entry_id = entry_id;
            this.pdb_url = pdb_url;
            this.http_session = new Soup.Session () {
                timeout = 25,
                user_agent = "Imladris-Workbench/1.0 (Taniquetil 3D Viewer; Linux)"
            };

            setup_ui ();

            this.close_request.connect (() => {
                if (cancellable != null) {
                    cancellable.cancel ();
                    cancellable = null;
                }
                return false;
            });

            fetch_and_render.begin ();
        }

        private void setup_ui () {
            var toolbar_view = new Adw.ToolbarView ();

            var header = new Adw.HeaderBar ();
            window_title = new Adw.WindowTitle (
                "Taniquetil 3D Structure Viewer",
                entry_id != "" ? entry_id : "AlphaFold DB"
            );
            header.set_title_widget (window_title);

            btn_reset = new Gtk.Button.from_icon_name ("view-restore-symbolic") {
                tooltip_text = "Reset View",
                sensitive = false
            };
            btn_reset.clicked.connect (() => {
                web_view.evaluate_javascript.begin ("window.resetView && window.resetView();", -1, null, null, null);
            });
            header.pack_start (btn_reset);

            btn_spin = new Gtk.ToggleButton () {
                icon_name = "object-rotate-right-symbolic",
                tooltip_text = "Toggle Auto-Spin",
                active = true,
                sensitive = false
            };
            btn_spin.toggled.connect (() => {
                string js = btn_spin.active
                    ? "window.setSpin && window.setSpin(true);"
                    : "window.setSpin && window.setSpin(false);";
                web_view.evaluate_javascript.begin (js, -1, null, null, null);
            });
            header.pack_start (btn_spin);

            toolbar_view.add_top_bar (header);

            content_stack = new Gtk.Stack () {
                transition_type = Gtk.StackTransitionType.CROSSFADE,
                hexpand = true,
                vexpand = true
            };

            // Loading state
            var loading_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12) {
                valign = Gtk.Align.CENTER,
                halign = Gtk.Align.CENTER
            };
            var spinner = new Gtk.Spinner () {
                spinning = true,
                width_request = 32,
                height_request = 32
            };
            loading_box.append (spinner);
            loading_box.append (new Gtk.Label (@"Fetching AlphaFold coordinates for $(entry_id)…") {
                css_classes = { "dim-label" }
            });
            content_stack.add_named (loading_box, "loading");

            // Error state
            error_page = new Adw.StatusPage () {
                icon_name = "dialog-error-symbolic",
                title = "Unable to Load 3D Structure",
                description = ""
            };
            content_stack.add_named (error_page, "error");

            // WebKit Canvas viewer (uses hardened WebViewFactory.create())
            web_view = Imladris.UI.WebViewFactory.create ();
            content_stack.add_named (web_view, "viewer");

            content_stack.visible_child_name = "loading";
            toolbar_view.set_content (content_stack);
            this.set_content (toolbar_view);
        }

        private static bool is_allowed_structural_host (string url) {
            try {
                var uri = GLib.Uri.parse (url, GLib.UriFlags.NONE);
                string? scheme = uri.get_scheme ();
                if (scheme == null || scheme.down () != "https") return false;
                string? userinfo = uri.get_userinfo ();
                if (userinfo != null && userinfo.length > 0) return false;
                string? host = uri.get_host ();
                if (host == null) return false;
                string h = host.down ();
                return h == "alphafold.ebi.ac.uk" || h == "files.rcsb.org" || h == "www.ebi.ac.uk" || h == "models.rcsb.org";
            } catch (GLib.Error e) {
                return false;
            }
        }

        private async void fetch_and_render () {
            string clean_url = pdb_url.strip ();
            if (clean_url == "" || !clean_url.has_prefix ("https://")) {
                show_error ("Only HTTPS AlphaFold/PDB URLs are permitted.");
                return;
            }
            string? egress_err = null;
            if (!Core.EgressGuard.validate_url (clean_url, "Taniquetil 3D Structure Viewer", out egress_err)) {
                show_error (egress_err ?? "Outbound structure request blocked by policy.");
                return;
            }
            if (!is_allowed_structural_host (clean_url)) {
                show_error ("Structure URL host is not in the allowlist (alphafold.ebi.ac.uk, files.rcsb.org, www.ebi.ac.uk, models.rcsb.org).");
                return;
            }

            cancellable = new GLib.Cancellable ();
            try {
                var msg = new Soup.Message ("GET", clean_url);
                var bytes = yield http_session.send_and_read_async (msg, GLib.Priority.DEFAULT, cancellable);
                if (msg.status_code < 200 || msg.status_code >= 300 || bytes == null) {
                    show_error (@"HTTP $(msg.status_code) while downloading PDB coordinates.");
                    return;
                }

                string pdb_text = Core.PlatformUtils.bytes_to_string (bytes);
                int residue_count = 0;
                string ca_json = parse_pdb_ca_json (pdb_text, out residue_count);

                if (residue_count == 0) {
                    show_error ("No C-alpha (CA) backbone atoms found in PDB file.");
                    return;
                }

                window_title.subtitle = @"$entry_id · $residue_count residues";
                string html = build_canvas_html (ca_json);
                web_view.load_html (html, null);
                content_stack.visible_child_name = "viewer";
                btn_reset.sensitive = true;
                btn_spin.sensitive = true;
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) {
                    show_error (e.message);
                }
            }
        }

        private void show_error (string message) {
            error_page.description = message;
            content_stack.visible_child_name = "error";
        }

        private string parse_pdb_ca_json (string pdb_text, out int count) {
            var builder = new Json.Builder ();
            builder.begin_array ();
            count = 0;

            bool seen_model = false;
            string[] lines = pdb_text.split ("\n");
            foreach (string line in lines) {
                if (line.has_prefix ("MODEL ")) {
                    if (seen_model) {
                        break;
                    }
                    seen_model = true;
                    continue;
                }
                if (line.has_prefix ("ENDMDL")) {
                    if (count > 0 || seen_model) {
                        break;
                    }
                    continue;
                }
                if (!line.has_prefix ("ATOM  ") || line.length < 66) {
                    continue;
                }
                string atom_name = line.substring (12, 4).strip ();
                if (atom_name != "CA") {
                    continue;
                }
                // Respect altLoc (col 16): keep blank or primary conformer 'A'
                char alt_loc = line[16];
                if (alt_loc != ' ' && alt_loc != 'A') {
                    continue;
                }

                string res_name = line.substring (17, 3).strip ();
                string chain_id = line.substring (21, 1);
                int res_seq = int.parse (line.substring (22, 4).strip ());
                double x = double.parse (line.substring (30, 8).strip ());
                double y = double.parse (line.substring (38, 8).strip ());
                double z = double.parse (line.substring (46, 8).strip ());
                double plddt = double.parse (line.substring (60, 6).strip ());

                builder.begin_array ();
                builder.add_double_value (x);
                builder.add_double_value (y);
                builder.add_double_value (z);
                builder.add_double_value (plddt);
                builder.add_string_value (res_name);
                builder.add_int_value (res_seq);
                builder.add_string_value (chain_id);
                builder.end_array ();
                count++;
            }

            builder.end_array ();
            var gen = new Json.Generator ();
            gen.set_root (builder.get_root ());
            return gen.to_data (null);
        }

        private string build_canvas_html (string ca_json) {
            return """<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html, body {
    width: 100%; height: 100%; overflow: hidden;
    background: radial-gradient(circle at 50% 45%, #18202c 0%, #0d1117 100%);
    font-family: -apple-system, BlinkMacSystemFont, "Inter", "Cantarell", sans-serif;
    user-select: none;
  }
  canvas { display: block; width: 100%; height: 100%; cursor: grab; }
  canvas:active { cursor: grabbing; }
  #hover-badge {
    position: fixed; top: 14px; left: 14px;
    padding: 6px 11px; border-radius: 8px;
    background: rgba(15, 20, 28, 0.86);
    border: 1px solid rgba(255, 255, 255, 0.14);
    color: #f0f6fc; font-size: 12px; font-weight: 500;
    font-variant-numeric: tabular-nums;
    pointer-events: none; opacity: 0; transition: opacity 0.12s ease;
  }
  #legend {
    position: fixed; bottom: 14px; left: 14px;
    display: flex; gap: 12px; align-items: center;
    padding: 6px 12px; border-radius: 8px;
    background: rgba(15, 20, 28, 0.78);
    border: 1px solid rgba(255, 255, 255, 0.1);
    color: #c9d1d9; font-size: 11px;
    pointer-events: none;
  }
  .swatch { display: inline-block; width: 9px; height: 9px; border-radius: 2px; margin-right: 4px; }
  #hint {
    position: fixed; bottom: 14px; right: 14px;
    color: rgba(201, 209, 217, 0.55); font-size: 11px; pointer-events: none;
  }
</style>
</head>
<body>
<canvas id="c"></canvas>
<div id="hover-badge"></div>
<div id="legend">
  <span><i class="swatch" style="background:#0053d6"></i>&gt;90</span>
  <span><i class="swatch" style="background:#65cbf3"></i>70–90</span>
  <span><i class="swatch" style="background:#ffdb13"></i>50–70</span>
  <span><i class="swatch" style="background:#ff7d45"></i>&lt;50 pLDDT</span>
</div>
<div id="hint">Drag to orbit · Scroll to zoom</div>
<script>
(function() {
  const atoms = """ + ca_json + """;
  const canvas = document.getElementById("c");
  const ctx = canvas.getContext("2d");
  const badge = document.getElementById("hover-badge");

  // Center coordinates & compute bounding radius
  let cx = 0, cy = 0, cz = 0;
  for (let i = 0; i < atoms.length; i++) {
    cx += atoms[i][0]; cy += atoms[i][1]; cz += atoms[i][2];
  }
  const n = atoms.length || 1;
  cx /= n; cy /= n; cz /= n;

  let maxR = 1;
  const pts = atoms.map(a => {
    const x = a[0] - cx, y = a[1] - cy, z = a[2] - cz;
    const r = Math.hypot(x, y, z);
    if (r > maxR) maxR = r;
    return { x, y, z, plddt: a[3], resName: a[4], resSeq: a[5], chain: a[6] || "A", color: plddtColor(a[3]) };
  });

  function plddtColor(p) {
    if (p > 90) return "#0053d6";
    if (p >= 70) return "#65cbf3";
    if (p >= 50) return "#ffdb13";
    return "#ff7d45";
  }

  const prefersReducedMotion = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  let rotX = 0.25, rotY = 0.4, zoom = 1.0, autoSpin = !prefersReducedMotion;
  let dragging = false, lastX = 0, lastY = 0;
  let mouseX = -1, mouseY = -1, dpr = 1;
  let projected = new Array(pts.length);
  let rafId = null;

  function scheduleRender() {
    if (rafId === null) {
      rafId = requestAnimationFrame(render);
    }
  }

  window.resetView = function() { rotX = 0.25; rotY = 0.4; zoom = 1.0; scheduleRender(); };
  window.setSpin = function(v) { autoSpin = !!v; if (autoSpin) scheduleRender(); };
  window.toggleSpin = function() { autoSpin = !autoSpin; if (autoSpin) scheduleRender(); return autoSpin; };

  function resize() {
    dpr = window.devicePixelRatio || 1;
    canvas.width = Math.floor(window.innerWidth * dpr);
    canvas.height = Math.floor(window.innerHeight * dpr);
    scheduleRender();
  }
  window.addEventListener("resize", resize);
  resize();

  canvas.addEventListener("pointerdown", e => {
    dragging = true; lastX = e.clientX; lastY = e.clientY;
    canvas.setPointerCapture(e.pointerId);
    scheduleRender();
  });
  canvas.addEventListener("pointermove", e => {
    mouseX = e.clientX; mouseY = e.clientY;
    if (dragging) {
      rotY += (e.clientX - lastX) * 0.008;
      rotX += (e.clientY - lastY) * 0.008;
      lastX = e.clientX; lastY = e.clientY;
    }
    scheduleRender();
  });
  canvas.addEventListener("pointerup", e => { dragging = false; scheduleRender(); });
  canvas.addEventListener("pointerleave", () => { mouseX = -1; mouseY = -1; badge.style.opacity = 0; scheduleRender(); });
  canvas.addEventListener("wheel", e => {
    e.preventDefault();
    const factor = e.deltaY > 0 ? 0.92 : 1.08;
    zoom = Math.max(0.25, Math.min(6.0, zoom * factor));
    scheduleRender();
  }, { passive: false });

  function render() {
    rafId = null;
    if (autoSpin && !dragging) rotY += 0.0055;

    const w = canvas.width, h = canvas.height;
    ctx.clearRect(0, 0, w, h);

    const cosY = Math.cos(rotY), sinY = Math.sin(rotY);
    const cosX = Math.cos(rotX), sinX = Math.sin(rotX);
    const scale = (Math.min(w, h) * 0.38 * zoom) / maxR;
    const camDist = maxR * 3.2;

    for (let i = 0; i < pts.length; i++) {
      const p = pts[i];
      const x1 = p.x * cosY - p.z * sinY;
      const z1 = p.x * sinY + p.z * cosY;
      const y2 = p.y * cosX - z1 * sinX;
      const z2 = p.y * sinX + z1 * cosX;
      const persp = camDist / (camDist - z2);
      projected[i] = {
        sx: w * 0.5 + x1 * scale * persp,
        sy: h * 0.5 + y2 * scale * persp,
        z: z2,
        persp: persp,
        idx: i
      };
    }

    // Build segments for painter's algorithm depth sort (break between chains)
    const segs = [];
    for (let i = 0; i < pts.length - 1; i++) {
      if (pts[i].chain !== pts[i + 1].chain) continue;
      const a = projected[i], b = projected[i + 1];
      segs.push({ a, b, z: (a.z + b.z) * 0.5, color: pts[i].color, idx: i });
    }
    segs.sort((u, v) => u.z - v.z);

    ctx.lineCap = "round";
    ctx.lineJoin = "round";

    for (let i = 0; i < segs.length; i++) {
      const s = segs[i];
      const depthAlpha = Math.max(0.32, Math.min(1.0, 0.68 + (s.z / (maxR * 1.4)) * 0.32));
      ctx.globalAlpha = depthAlpha;
      ctx.strokeStyle = s.color;
      ctx.lineWidth = Math.max(2.2 * dpr, 4.4 * dpr * s.a.persp * Math.min(zoom, 1.8));
      ctx.beginPath();
      ctx.moveTo(s.a.sx, s.a.sy);
      ctx.lineTo(s.b.sx, s.b.sy);
      ctx.stroke();
    }
    ctx.globalAlpha = 1.0;

    // Hover residue detection
    if (mouseX >= 0 && !dragging) {
      const mx = mouseX * dpr, my = mouseY * dpr;
      let bestIdx = -1, bestDist = 14 * dpr;
      for (let i = 0; i < projected.length; i++) {
        const d = Math.hypot(projected[i].sx - mx, projected[i].sy - my);
        if (d < bestDist) { bestDist = d; bestIdx = i; }
      }
      if (bestIdx >= 0) {
        const hit = pts[bestIdx];
        const hp = projected[bestIdx];
        ctx.fillStyle = "#ffffff";
        ctx.beginPath();
        ctx.arc(hp.sx, hp.sy, 5.5 * dpr, 0, Math.PI * 2);
        ctx.fill();
        badge.textContent = hit.chain + ":" + hit.resName + " " + hit.resSeq + " · pLDDT " + hit.plddt.toFixed(1);
        badge.style.opacity = 1;
      } else {
        badge.style.opacity = 0;
      }
    }

    if (autoSpin) {
      scheduleRender();
    }
  }
  scheduleRender();
})();
</script>
</body>
</html>""";
        }
    }
}
