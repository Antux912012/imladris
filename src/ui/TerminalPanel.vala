// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using Vte;

namespace Imladris.UI {

    /**
     * Native PTY terminal panel backed by Vte.Terminal (vte-2.91-gtk4).
     * Provides full xterm-256color, 24-bit truecolor, alternate screen (vim/htop/tmux),
     * bracketed paste, and proper Ctrl+C PTY signaling over SSH.
     */
    public class TerminalPanel : Gtk.Box {

        private const int MAX_SCROLLBACK_LINES = 4000;

        // Top toolbar widgets
        private Gtk.Label shell_badge;
        private Gtk.Label cwd_label;
        private Gtk.Button btn_sync_dir;
        private Gtk.Button btn_copy;
        private Gtk.Button btn_paste;
        private Gtk.Button btn_clear;
        private Gtk.Button btn_restart;

        // Real VTE4 terminal widget
        private Gtk.ScrolledWindow scroller;
        private Vte.Terminal terminal;

        // PTY state
        private string shell_path = "/bin/bash";
        private string current_cwd = "";
        private GLib.Pid child_pid = -1;
        private bool initialized_on_map = false;
        private bool disposed_flag = false;

        public override bool grab_focus () {
            if (terminal != null) {
                return terminal.grab_focus ();
            }
            return base.grab_focus ();
        }

        public TerminalPanel (string? initial_cwd = null) {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
            this.hexpand = true;
            this.vexpand = true;

            string? env_shell = GLib.Environment.get_variable ("SHELL");
            if (env_shell != null && env_shell.strip () != "") {
                shell_path = env_shell.strip ();
            }

            if (initial_cwd != null && initial_cwd.strip () != "") {
                current_cwd = initial_cwd.strip ();
            } else {
                current_cwd = GLib.Environment.get_home_dir ();
            }

            setup_ui ();

            // Lazy-spawn the PTY shell only when the widget is actually mapped.
            this.map.connect (() => {
                if (!initialized_on_map && !disposed_flag) {
                    initialized_on_map = true;
                    spawn_shell ();
                }
            });
        }

        private void setup_ui () {
            var toolbar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
                margin_start = 8,
                margin_end = 8,
                margin_top = 4,
                margin_bottom = 4,
            };
            toolbar.add_css_class ("toolbar");

            string shell_name = GLib.Path.get_basename (shell_path);
            shell_badge = new Gtk.Label (shell_name) {
                css_classes = { "caption", "dim-label" },
                tooltip_text = "Active shell: %s".printf (shell_path),
            };
            toolbar.append (shell_badge);

            cwd_label = new Gtk.Label (shorten_path (current_cwd)) {
                css_classes = { "caption", "monospace" },
                ellipsize = Pango.EllipsizeMode.START,
                hexpand = true,
                xalign = 0.0f,
                tooltip_text = current_cwd,
            };
            toolbar.append (cwd_label);

            btn_sync_dir = new Gtk.Button.from_icon_name ("folder-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Change terminal directory to current workspace",
            };
            btn_sync_dir.clicked.connect (() => {
                send_cd_command (current_cwd);
            });
            toolbar.append (btn_sync_dir);

            btn_copy = new Gtk.Button.from_icon_name ("edit-copy-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Copy selected terminal text",
            };
            btn_copy.clicked.connect (() => {
                if (terminal.get_has_selection ()) {
                    terminal.copy_clipboard_format (Vte.Format.TEXT);
                }
            });
            toolbar.append (btn_copy);

            btn_paste = new Gtk.Button.from_icon_name ("edit-paste-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Paste clipboard into terminal",
            };
            btn_paste.clicked.connect (() => {
                terminal.paste_clipboard ();
            });
            toolbar.append (btn_paste);

            btn_clear = new Gtk.Button.from_icon_name ("edit-clear-all-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Reset terminal screen and scrollback",
            };
            btn_clear.clicked.connect (() => {
                terminal.reset (true, true);
            });
            toolbar.append (btn_clear);

            btn_restart = new Gtk.Button.from_icon_name ("view-refresh-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Restart terminal shell",
            };
            btn_restart.clicked.connect (() => {
                restart_shell ();
            });
            toolbar.append (btn_restart);

            this.append (toolbar);
            this.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            terminal = new Vte.Terminal () {
                hexpand = true,
                vexpand = true,
                scrollback_lines = MAX_SCROLLBACK_LINES,
                audible_bell = false,
                cursor_blink_mode = Vte.CursorBlinkMode.SYSTEM,
            };
            terminal.child_exited.connect ((status) => {
                child_pid = -1;
                if (!disposed_flag) {
                    string msg = "\r\n[Shell exited with status %d — click Restart to start a new session]\r\n".printf (status);
                    terminal.feed (msg.data);
                }
            });

            var key_ctrl = new Gtk.EventControllerKey ();
            key_ctrl.key_pressed.connect ((keyval, keycode, state) => {
                bool ctrl_shift = (state & (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK))
                    == (Gdk.ModifierType.CONTROL_MASK | Gdk.ModifierType.SHIFT_MASK);
                if (ctrl_shift && (keyval == Gdk.Key.C || keyval == Gdk.Key.c)) {
                    terminal.copy_clipboard_format (Vte.Format.TEXT);
                    return true;
                }
                if (ctrl_shift && (keyval == Gdk.Key.V || keyval == Gdk.Key.v)) {
                    terminal.paste_clipboard ();
                    return true;
                }
                return false;
            });
            terminal.add_controller (key_ctrl);

            scroller = new Gtk.ScrolledWindow () {
                hexpand = true,
                vexpand = true,
                child = terminal,
            };
            this.append (scroller);
        }

        public void set_working_directory (string dir) {
            if (dir.strip () == "") return;
            current_cwd = dir.strip ();
            if (cwd_label != null) {
                cwd_label.label = shorten_path (current_cwd);
                cwd_label.tooltip_text = current_cwd;
            }
        }

        private void send_cd_command (string dir) {
            if (terminal == null || child_pid <= 0 || dir.length == 0) return;
            string escaped = GLib.Shell.quote (dir);
            string cmd = "cd %s\n".printf (escaped);
            terminal.feed_child (cmd.data);
        }

        private void spawn_shell () {
            if (disposed_flag || terminal == null) return;
            string cwd = (current_cwd.length > 0 && GLib.FileUtils.test (current_cwd, GLib.FileTest.IS_DIR))
                ? current_cwd
                : GLib.Environment.get_home_dir ();

            string[] envv = GLib.Environ.get ();
            envv = GLib.Environ.set_variable (envv, "TERM", "xterm-256color");
            envv = GLib.Environ.set_variable (envv, "COLORTERM", "truecolor");

            terminal.spawn_async (
                Vte.PtyFlags.DEFAULT,
                cwd,
                { shell_path },
                envv,
                GLib.SpawnFlags.SEARCH_PATH,
                null,
                -1,
                null,
                (term, pid, err) => {
                    if (err != null) {
                        GLib.warning ("VTE spawn failed: %s", err.message);
                        string msg = "[Failed to start %s: %s]\r\n".printf (shell_path, err.message);
                        terminal.feed (msg.data);
                        return;
                    }
                    child_pid = pid;
                }
            );
        }

        private void restart_shell () {
            if (terminal != null) {
                terminal.reset (true, true);
            }
            spawn_shell ();
        }

        private static string shorten_path (string path) {
            string home = GLib.Environment.get_home_dir ();
            if (home.length > 0 && path.has_prefix (home)) {
                return "~" + path.substring (home.length);
            }
            return path;
        }

        public override void dispose () {
            disposed_flag = true;
            child_pid = -1;
            base.dispose ();
        }
    }
}
