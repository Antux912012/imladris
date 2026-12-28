// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;

namespace Imladris.UI {

    [CCode (cname = "imladris_pty_spawn", cheader_filename = "pty_native.h")]
    internal extern int imladris_pty_spawn (string shell, string working_dir, int rows, int cols, out int master_fd, out int child_pid);

    [CCode (cname = "imladris_pty_resize", cheader_filename = "pty_native.h")]
    internal extern int imladris_pty_resize (int master_fd, int rows, int cols);

    [CCode (cname = "imladris_pty_write", cheader_filename = "pty_native.h")]
    internal extern ssize_t imladris_pty_write (int master_fd, [CCode (array_length_type = "size_t")] uint8[] data);

    [CCode (cname = "imladris_pty_send_signal", cheader_filename = "pty_native.h")]
    internal extern int imladris_pty_send_signal (int child_pid, int sig);

    [CCode (cname = "imladris_pty_close", cheader_filename = "pty_native.h")]
    internal extern void imladris_pty_close (int master_fd, int child_pid);

    /**
     * Native, non-blocking PTY terminal panel backed by imladris_pty_* C primitives
     * and an ANSI SGR-aware Gtk.TextView with bounded scrollback.
     */
    public class TerminalPanel : Gtk.Box {

        private const int MAX_SCROLLBACK_LINES = 4000;
        private const size_t READ_BUFFER_SIZE = 4096;

        // Top toolbar widgets
        private Gtk.Label shell_badge;
        private Gtk.Label cwd_label;
        private Gtk.Button btn_sync_dir;
        private Gtk.Button btn_copy;
        private Gtk.Button btn_paste;
        private Gtk.Button btn_clear;
        private Gtk.Button btn_restart;

        // Terminal output view
        private Gtk.ScrolledWindow scroller;
        private Gtk.TextView text_view;
        private Gtk.TextBuffer text_buffer;
        private Gtk.TextMark end_mark;

        // PTY state
        private string shell_path = "/bin/bash";
        private string current_cwd = "";

        public override bool grab_focus () {
            if (text_view != null) {
                return text_view.grab_focus ();
            }
            return base.grab_focus ();
        }
        private int master_fd = -1;
        private int child_pid = -1;
        private int term_cols = 80;
        private int term_rows = 24;
        private bool initialized_on_map = false;
        private bool disposed_flag = false;

        private GLib.UnixInputStream? pty_input = null;
        private GLib.Cancellable? read_cancellable = null;

        // ANSI parser state
        private string pending_escape = "";
        private bool ansi_bold = false;
        private string? ansi_fg_tag = null;
        private GLib.HashTable<string, Gtk.TextTag> ansi_tags;
        private bool in_alt_screen = false;
        private string saved_main_buffer = "";
        private Gtk.TextMark cursor_mark;
        private bool cursor_positioned = false;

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

            ansi_tags = new GLib.HashTable<string, Gtk.TextTag> (GLib.str_hash, GLib.str_equal);

            setup_ui ();

            // Lazy-spawn the PTY shell only when the widget is actually mapped
            this.map.connect (() => {
                if (!initialized_on_map && !disposed_flag) {
                    initialized_on_map = true;
                    spawn_shell ();
                }
            });
        }

        private void setup_ui () {
            // Compact 32px flat top action bar
            var toolbar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
                height_request = 32,
                margin_start = 8,
                margin_end = 8,
                margin_top = 4,
                margin_bottom = 4
            };
            toolbar.add_css_class ("flat");

            string shell_name = GLib.Path.get_basename (shell_path);
            shell_badge = new Gtk.Label (shell_name) {
                css_classes = { "caption", "monospace", "accent" }
            };
            toolbar.append (shell_badge);

            cwd_label = new Gtk.Label (format_cwd_pill (current_cwd)) {
                css_classes = { "dim-label", "caption", "monospace" },
                ellipsize = Pango.EllipsizeMode.START,
                hexpand = true,
                xalign = 0,
                tooltip_text = current_cwd
            };
            toolbar.append (cwd_label);

            btn_sync_dir = new Gtk.Button.from_icon_name ("folder-open-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Sync to Project Directory"
            };
            btn_sync_dir.clicked.connect (on_sync_dir_clicked);
            toolbar.append (btn_sync_dir);

            btn_copy = new Gtk.Button.from_icon_name ("edit-copy-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Copy Selection (Ctrl+Shift+C)"
            };
            btn_copy.clicked.connect (copy_selection);
            toolbar.append (btn_copy);

            btn_paste = new Gtk.Button.from_icon_name ("edit-paste-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Paste from Clipboard (Ctrl+Shift+V)"
            };
            btn_paste.clicked.connect (paste_clipboard);
            toolbar.append (btn_paste);

            btn_clear = new Gtk.Button.from_icon_name ("edit-clear-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Clear Terminal"
            };
            btn_clear.clicked.connect (clear_buffer);
            toolbar.append (btn_clear);

            btn_restart = new Gtk.Button.from_icon_name ("view-refresh-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Restart Shell"
            };
            btn_restart.clicked.connect (restart_shell);
            toolbar.append (btn_restart);

            this.append (toolbar);
            this.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            // Terminal TextView inside ScrolledWindow
            text_buffer = new Gtk.TextBuffer (null);
            init_ansi_tags ();

            Gtk.TextIter end_iter;
            text_buffer.get_end_iter (out end_iter);
            end_mark = text_buffer.create_mark ("end_mark", end_iter, false);
            cursor_mark = text_buffer.create_mark ("cursor_mark", end_iter, false);

            text_view = new Gtk.TextView.with_buffer (text_buffer) {
                editable = false,
                cursor_visible = true,
                monospace = true,
                wrap_mode = Gtk.WrapMode.CHAR,
                left_margin = 10,
                right_margin = 10,
                top_margin = 8,
                bottom_margin = 8,
                hexpand = true,
                vexpand = true
            };
            text_view.add_css_class ("terminal-view");

            var key_ctrl = new Gtk.EventControllerKey ();
            key_ctrl.key_pressed.connect (on_key_pressed);
            text_view.add_controller (key_ctrl);

            scroller = new Gtk.ScrolledWindow () {
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                vscrollbar_policy = Gtk.PolicyType.AUTOMATIC,
                hexpand = true,
                vexpand = true
            };
            scroller.set_child (text_view);

            // Track viewport size changes to resize PTY columns & rows
            scroller.hadjustment.notify["page-size"].connect (schedule_pty_resize);
            scroller.vadjustment.notify["page-size"].connect (schedule_pty_resize);

            this.append (scroller);
        }

        private void init_ansi_tags () {
            var bold_tag = text_buffer.create_tag ("bold", "weight", Pango.Weight.BOLD);
            ansi_tags.insert ("bold", bold_tag);

            // Standard 30-37 SGR colors
            register_fg_tag ("30", "#2e3436");
            register_fg_tag ("31", "#cc0000");
            register_fg_tag ("32", "#4e9a06");
            register_fg_tag ("33", "#c4a000");
            register_fg_tag ("34", "#3465a4");
            register_fg_tag ("35", "#75507b");
            register_fg_tag ("36", "#06989a");
            register_fg_tag ("37", "#d3d7cf");

            // Bright 90-97 SGR colors
            register_fg_tag ("90", "#555753");
            register_fg_tag ("91", "#ef2929");
            register_fg_tag ("92", "#8ae234");
            register_fg_tag ("93", "#fce94f");
            register_fg_tag ("94", "#729fcf");
            register_fg_tag ("95", "#ad7fa8");
            register_fg_tag ("96", "#34e2e2");
            register_fg_tag ("97", "#eeeeec");
        }

        private void register_fg_tag (string code, string hex_color) {
            var tag = text_buffer.create_tag ("fg-" + code, "foreground", hex_color);
            ansi_tags.insert (code, tag);
        }

        public void set_working_directory (string dir) {
            if (dir.strip () == "") return;
            current_cwd = dir.strip ();
            cwd_label.label = format_cwd_pill (current_cwd);
            cwd_label.tooltip_text = current_cwd;
        }

        private string format_cwd_pill (string path) {
            string home = GLib.Environment.get_home_dir ();
            if (path.has_prefix (home)) {
                string rest = path.substring (home.length);
                return rest == "" ? "~" : "~" + rest;
            }
            return path;
        }

        private void on_sync_dir_clicked () {
            if (master_fd < 0) {
                spawn_shell ();
                return;
            }
            string escaped = current_cwd.replace ("'", "'\\''");
            write_to_pty (@"cd '$escaped'\n");
            text_view.grab_focus ();
        }

        private void spawn_shell () {
            close_pty ();

            update_grid_dimensions ();

            int fd = -1;
            int pid = -1;
            string dir = GLib.FileUtils.test (current_cwd, GLib.FileTest.IS_DIR)
                ? current_cwd
                : GLib.Environment.get_home_dir ();

            int rc = imladris_pty_spawn (shell_path, dir, term_rows, term_cols, out fd, out pid);
            if (rc != 0 || pid <= 0 || fd < 0) {
                append_system_message ("[Failed to spawn shell PTY]\n");
                return;
            }

            child_pid = pid;
            master_fd = fd;
            read_cancellable = new GLib.Cancellable ();
            pty_input = new GLib.UnixInputStream (master_fd, false);

            start_async_read_loop.begin ();
        }

        private void restart_shell () {
            clear_buffer ();
            spawn_shell ();
            text_view.grab_focus ();
        }

        private void close_pty () {
            if (read_cancellable != null) {
                read_cancellable.cancel ();
                read_cancellable = null;
            }
            if (pty_input != null) {
                try {
                    pty_input.close (null);
                } catch (GLib.Error e) {}
                pty_input = null;
            }
            if (master_fd >= 0 || child_pid > 0) {
                imladris_pty_close (master_fd, child_pid);
                master_fd = -1;
                child_pid = -1;
            }
            pending_escape = "";
        }

        private async void start_async_read_loop () {
            var buf = new uint8[READ_BUFFER_SIZE];
            uint8[] leftover = new uint8[0];
            var input = pty_input;
            var cancellable = read_cancellable;

            while (input != null && cancellable != null && !cancellable.is_cancelled () && !disposed_flag) {
                try {
                    ssize_t n = yield input.read_async (buf, GLib.Priority.DEFAULT, cancellable);
                    if (n <= 0) {
                        break;
                    }

                    // Prepend any trailing incomplete UTF-8 bytes from the previous chunk
                    int total = leftover.length + (int) n;
                    var combined = new uint8[total];
                    for (int i = 0; i < leftover.length; i++) {
                        combined[i] = leftover[i];
                    }
                    for (int i = 0; i < (int) n; i++) {
                        combined[leftover.length + i] = buf[i];
                    }

                    // Detect trailing incomplete UTF-8 sequence (0-3 bytes)
                    int trailing = 0;
                    int max_check = int.min (total, 3);
                    for (int back = 1; back <= max_check; back++) {
                        uint8 b = combined[total - back];
                        if ((b & 0x80) == 0) {
                            break;
                        }
                        if ((b & 0xC0) != 0x80) {
                            int expected = 0;
                            if ((b & 0xE0) == 0xC0) expected = 2;
                            else if ((b & 0xF0) == 0xE0) expected = 3;
                            else if ((b & 0xF8) == 0xF0) expected = 4;
                            if (expected > back) {
                                trailing = back;
                            }
                            break;
                        }
                    }

                    int emit_len = total - trailing;
                    leftover = new uint8[trailing];
                    for (int i = 0; i < trailing; i++) {
                        leftover[i] = combined[emit_len + i];
                    }

                    if (emit_len <= 0) {
                        continue;
                    }

                    // Copy complete bytes into a null-terminated UTF-8 safe string (skipping NUL bytes)
                    var sb = new GLib.StringBuilder.sized ((size_t) emit_len);
                    for (int i = 0; i < emit_len; i++) {
                        if (combined[i] != 0) {
                            sb.append_c ((char) combined[i]);
                        }
                    }
                    string chunk = sb.str.make_valid ();

                    GLib.Idle.add (() => {
                        if (!disposed_flag) {
                            process_ansi_chunk (chunk);
                        }
                        return GLib.Source.REMOVE;
                    });
                } catch (GLib.Error e) {
                    if (!(e is GLib.IOError.CANCELLED)) {
                        GLib.Idle.add (() => {
                            if (!disposed_flag) {
                                append_system_message ("\n[Shell process exited]\n");
                            }
                            return GLib.Source.REMOVE;
                        });
                    }
                    break;
                }
            }
        }

        private void process_ansi_chunk (string raw_chunk) {
            string data = pending_escape + raw_chunk;
            pending_escape = "";

            int i = 0;
            int len = data.length;
            var text_run = new GLib.StringBuilder ();

            while (i < len) {
                char c = data[i];

                if (c == '\x1b') {
                    // Flush any accumulated plain text first
                    if (text_run.len > 0) {
                        insert_styled_text (text_run.str);
                        text_run.erase ();
                    }

                    if (i + 1 >= len) {
                        pending_escape = data.substring (i);
                        break;
                    }

                    char next = data[i + 1];
                    if (next == '[') {
                        // CSI sequence: \x1b[ ... <final byte 0x40..0x7E>
                        int j = i + 2;
                        while (j < len && !(data[j] >= '@' && data[j] <= '~')) {
                            j++;
                        }
                        if (j >= len) {
                            pending_escape = data.substring (i);
                            break;
                        }
                        string params_str = data.substring (i + 2, j - (i + 2));
                        char final_ch = data[j];
                        handle_csi_sequence (params_str, final_ch);
                        i = j + 1;
                        continue;
                    } else if (next == ']') {
                        // OSC sequence: \x1b] ... (\x07 or \x1b\\)
                        int j = i + 2;
                        bool found = false;
                        while (j < len) {
                            if (data[j] == '\x07') {
                                j++;
                                found = true;
                                break;
                            }
                            if (data[j] == '\x1b' && j + 1 < len && data[j + 1] == '\\') {
                                j += 2;
                                found = true;
                                break;
                            }
                            j++;
                        }
                        if (!found) {
                            pending_escape = data.substring (i);
                            break;
                        }
                        i = j;
                        continue;
                    } else {
                        // Two-byte escape sequence
                        i += 2;
                        continue;
                    }
                } else if (c == '\r') {
                    if (text_run.len > 0) {
                        insert_styled_text (text_run.str);
                        text_run.erase ();
                    }
                    if (i + 1 < len && data[i + 1] == '\n') {
                        insert_styled_text ("\n");
                        i += 2;
                    } else {
                        // Carriage return: clear current line back to line start
                        erase_current_line ();
                        i++;
                    }
                    continue;
                } else if (c == '\b') {
                    if (text_run.len > 0) {
                        insert_styled_text (text_run.str);
                        text_run.erase ();
                    }
                    backspace_one_char ();
                    i++;
                    continue;
                } else if (c == '\x07') {
                    // Bell: ignore silently
                    i++;
                    continue;
                }

                text_run.append_c (c);
                i++;
            }

            if (text_run.len > 0) {
                insert_styled_text (text_run.str);
            }

            trim_scrollback ();
            scroll_to_bottom ();
        }

        private void handle_csi_sequence (string params_str, char final_ch) {
            if (final_ch == 'm') {
                if (params_str == "" || params_str == "0") {
                    ansi_bold = false;
                    ansi_fg_tag = null;
                    return;
                }
                string[] parts = params_str.split (";");
                foreach (string p in parts) {
                    if (p == "0" || p == "") {
                        ansi_bold = false;
                        ansi_fg_tag = null;
                    } else if (p == "1") {
                        ansi_bold = true;
                    } else if (p == "22") {
                        ansi_bold = false;
                    } else if (p == "39") {
                        ansi_fg_tag = null;
                    } else if (ansi_tags.contains (p)) {
                        ansi_fg_tag = p;
                    }
                }
            } else if (final_ch == 'h' && params_str == "?1049") {
                if (!in_alt_screen) {
                    Gtk.TextIter start_iter, end_iter;
                    text_buffer.get_bounds (out start_iter, out end_iter);
                    saved_main_buffer = text_buffer.get_text (start_iter, end_iter, false);
                    in_alt_screen = true;
                    clear_buffer ();
                }
            } else if (final_ch == 'l' && params_str == "?1049") {
                if (in_alt_screen) {
                    in_alt_screen = false;
                    cursor_positioned = false;
                    text_buffer.set_text (saved_main_buffer, -1);
                    saved_main_buffer = "";
                    scroll_to_bottom ();
                }
            } else if (final_ch == 'H' || final_ch == 'f') {
                int row = 1;
                int col = 1;
                if (params_str != "") {
                    string[] parts = params_str.split (";");
                    if (parts.length >= 1 && parts[0] != "") {
                        row = int.max (1, int.parse (parts[0]));
                    }
                    if (parts.length >= 2 && parts[1] != "") {
                        col = int.max (1, int.parse (parts[1]));
                    }
                }
                move_cursor_to (row - 1, col - 1);
            } else if (final_ch == 'K') {
                // Erase in line
                if (params_str == "2") {
                    erase_current_line ();
                } else if (params_str == "" || params_str == "0") {
                    erase_to_end_of_line ();
                }
            } else if (final_ch == 'J') {
                if (params_str == "2" || params_str == "3") {
                    clear_buffer ();
                }
            }
        }

        private void move_cursor_to (int target_row, int target_col) {
            int line_count = text_buffer.get_line_count ();
            while (line_count <= target_row) {
                Gtk.TextIter end_iter;
                text_buffer.get_end_iter (out end_iter);
                text_buffer.insert (ref end_iter, "\n", 1);
                line_count++;
            }

            Gtk.TextIter line_iter;
            text_buffer.get_iter_at_line (out line_iter, target_row);
            Gtk.TextIter line_end = line_iter;
            if (!line_end.ends_line ()) {
                line_end.forward_to_line_end ();
            }
            int current_cols = line_end.get_line_offset ();
            if (current_cols < target_col) {
                string pad = string.nfill (target_col - current_cols, ' ');
                text_buffer.insert (ref line_end, pad, -1);
                text_buffer.get_iter_at_line (out line_iter, target_row);
            }
            line_iter.set_line_offset (target_col);
            text_buffer.move_mark (cursor_mark, line_iter);
            cursor_positioned = true;
        }

        private void erase_to_end_of_line () {
            if (!cursor_positioned) {
                erase_current_line ();
                return;
            }
            Gtk.TextIter cur_iter, line_end;
            text_buffer.get_iter_at_mark (out cur_iter, cursor_mark);
            line_end = cur_iter;
            if (!line_end.ends_line ()) {
                line_end.forward_to_line_end ();
            }
            if (!cur_iter.equal (line_end)) {
                text_buffer.delete (ref cur_iter, ref line_end);
            }
        }

        private void insert_styled_text (string text) {
            Gtk.TextIter insert_iter;
            if (cursor_positioned) {
                text_buffer.get_iter_at_mark (out insert_iter, cursor_mark);
                if (text.contains ("\n")) {
                    cursor_positioned = false;
                } else {
                    Gtk.TextIter line_end = insert_iter;
                    if (!line_end.ends_line ()) {
                        line_end.forward_to_line_end ();
                    }
                    int avail = line_end.get_line_offset () - insert_iter.get_line_offset ();
                    int n_chars = text.char_count ();
                    int overwrite = int.min (avail, n_chars);
                    if (overwrite > 0) {
                        Gtk.TextIter del_end = insert_iter;
                        del_end.forward_chars (overwrite);
                        text_buffer.delete (ref insert_iter, ref del_end);
                    }
                }
            } else {
                text_buffer.get_end_iter (out insert_iter);
            }

            int start_offset = insert_iter.get_offset ();
            text_buffer.insert (ref insert_iter, text, -1);

            if (cursor_positioned) {
                text_buffer.move_mark (cursor_mark, insert_iter);
            }

            if (ansi_bold || ansi_fg_tag != null) {
                Gtk.TextIter tag_start, tag_end;
                text_buffer.get_iter_at_offset (out tag_start, start_offset);
                text_buffer.get_iter_at_offset (out tag_end, start_offset + text.char_count ());

                if (ansi_bold) {
                    var btag = ansi_tags.lookup ("bold");
                    if (btag != null) text_buffer.apply_tag (btag, tag_start, tag_end);
                }
                if (ansi_fg_tag != null) {
                    var ctag = ansi_tags.lookup (ansi_fg_tag);
                    if (ctag != null) text_buffer.apply_tag (ctag, tag_start, tag_end);
                }
            }
        }

        private void erase_current_line () {
            Gtk.TextIter end_iter, line_start;
            text_buffer.get_end_iter (out end_iter);
            line_start = end_iter;
            line_start.set_line_offset (0);
            if (!line_start.equal (end_iter)) {
                text_buffer.delete (ref line_start, ref end_iter);
            }
        }

        private void backspace_one_char () {
            Gtk.TextIter end_iter, prev_iter;
            text_buffer.get_end_iter (out end_iter);
            if (end_iter.get_line_offset () > 0) {
                prev_iter = end_iter;
                prev_iter.backward_char ();
                text_buffer.delete (ref prev_iter, ref end_iter);
            }
        }

        private void trim_scrollback () {
            int lines = text_buffer.get_line_count ();
            if (lines > MAX_SCROLLBACK_LINES) {
                Gtk.TextIter start_iter, cut_iter;
                text_buffer.get_start_iter (out start_iter);
                text_buffer.get_iter_at_line (out cut_iter, lines - MAX_SCROLLBACK_LINES);
                text_buffer.delete (ref start_iter, ref cut_iter);
            }
        }

        private void scroll_to_bottom () {
            Gtk.TextIter end_iter;
            text_buffer.get_end_iter (out end_iter);
            text_buffer.move_mark (end_mark, end_iter);
            text_view.scroll_mark_onscreen (end_mark);
        }

        private void append_system_message (string msg) {
            Gtk.TextIter end_iter;
            text_buffer.get_end_iter (out end_iter);
            text_buffer.insert (ref end_iter, msg, -1);
            scroll_to_bottom ();
        }

        private void clear_buffer () {
            cursor_positioned = false;
            text_buffer.set_text ("", 0);
        }

        private void copy_selection () {
            Gtk.TextIter start_iter, end_iter;
            if (text_buffer.get_selection_bounds (out start_iter, out end_iter)) {
                string sel = text_buffer.get_text (start_iter, end_iter, false);
                this.get_clipboard ().set_text (sel);
            }
        }

        private void paste_clipboard () {
            this.get_clipboard ().read_text_async.begin (read_cancellable, (obj, res) => {
                try {
                    string? txt = this.get_clipboard ().read_text_async.end (res);
                    if (txt != null && txt.length > 0) {
                        write_to_pty (txt);
                    }
                } catch (GLib.Error e) {}
            });
        }

        private bool on_key_pressed (uint keyval, uint keycode, Gdk.ModifierType state) {
            bool ctrl = (state & Gdk.ModifierType.CONTROL_MASK) != 0;
            bool shift = (state & Gdk.ModifierType.SHIFT_MASK) != 0;
            bool alt = (state & Gdk.ModifierType.ALT_MASK) != 0;

            // Allow pane-cycling shortcuts to escape the terminal without trapping focus
            if (keyval == Gdk.Key.F6 || (ctrl && (keyval == Gdk.Key.Tab || keyval == Gdk.Key.ISO_Left_Tab))) {
                return false;
            }

            if (ctrl && shift) {
                if (keyval == Gdk.Key.C || keyval == Gdk.Key.c) {
                    copy_selection ();
                    return true;
                }
                if (keyval == Gdk.Key.V || keyval == Gdk.Key.v) {
                    paste_clipboard ();
                    return true;
                }
            }

            if (ctrl && !shift) {
                if (keyval == Gdk.Key.c || keyval == Gdk.Key.C) {
                    if (child_pid > 0) {
                        imladris_pty_send_signal (child_pid, 2); // SIGINT
                    } else {
                        write_to_pty ("\x03");
                    }
                    return true;
                }
                if (keyval == Gdk.Key.d || keyval == Gdk.Key.D) {
                    write_to_pty ("\x04");
                    return true;
                }
                if (keyval >= Gdk.Key.a && keyval <= Gdk.Key.z) {
                    uint8 ctrl_byte = (uint8) (keyval - Gdk.Key.a + 1);
                    write_bytes_to_pty ({ ctrl_byte });
                    return true;
                }
            }

            switch (keyval) {
                case Gdk.Key.Return:
                case Gdk.Key.KP_Enter:
                    write_to_pty ("\r");
                    return true;
                case Gdk.Key.BackSpace:
                    write_to_pty ("\x7f");
                    return true;
                case Gdk.Key.Tab:
                    write_to_pty ("\t");
                    return true;
                case Gdk.Key.Escape:
                    write_to_pty ("\x1b");
                    return true;
                case Gdk.Key.Up:
                    write_to_pty ("\x1b[A");
                    return true;
                case Gdk.Key.Down:
                    write_to_pty ("\x1b[B");
                    return true;
                case Gdk.Key.Right:
                    write_to_pty ("\x1b[C");
                    return true;
                case Gdk.Key.Left:
                    write_to_pty ("\x1b[D");
                    return true;
                case Gdk.Key.Home:
                    write_to_pty ("\x1b[H");
                    return true;
                case Gdk.Key.End:
                    write_to_pty ("\x1b[F");
                    return true;
                case Gdk.Key.Delete:
                    write_to_pty ("\x1b[3~");
                    return true;
                case Gdk.Key.Page_Up:
                    write_to_pty ("\x1b[5~");
                    return true;
                case Gdk.Key.Page_Down:
                    write_to_pty ("\x1b[6~");
                    return true;
                default:
                    break;
            }

            unichar uc = Gdk.keyval_to_unicode (keyval);
            if (uc != 0 && !ctrl && !alt) {
                write_to_pty (uc.to_string ());
                return true;
            }

            return false;
        }

        private void write_to_pty (string text) {
            if (master_fd < 0 || text.length == 0) return;
            write_bytes_to_pty (text.data);
        }

        private void write_bytes_to_pty (uint8[] bytes) {
            if (master_fd < 0 || bytes.length == 0) return;
            imladris_pty_write (master_fd, bytes);
        }

        private void schedule_pty_resize () {
            if (master_fd < 0) return;
            int prev_cols = term_cols;
            int prev_rows = term_rows;
            update_grid_dimensions ();
            if (term_cols != prev_cols || term_rows != prev_rows) {
                imladris_pty_resize (master_fd, term_rows, term_cols);
            }
        }

        private void update_grid_dimensions () {
            int w = text_view.get_width ();
            int h = text_view.get_height ();
            if (w <= 20 || h <= 20) return;

            var layout = text_view.create_pango_layout ("M");
            int cw = 0, ch = 0;
            layout.get_pixel_size (out cw, out ch);
            if (cw > 0 && ch > 0) {
                term_cols = int.max (20, (w - 20) / cw);
                term_rows = int.max (5, (h - 16) / ch);
            }
        }

        public override void dispose () {
            disposed_flag = true;
            close_pty ();
            base.dispose ();
        }
    }
}
