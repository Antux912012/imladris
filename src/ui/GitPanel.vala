// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using Adw;
using Imladris.Services;

namespace Imladris.UI {

    /**
     * Native Git source-control panel with branch switcher, staged/unstaged
     * change lists, inline discard confirmation, and GtkSource.View diff preview.
     */
    public class GitPanel : Gtk.Box {

        public signal void open_file_requested (string abs_path);
        private string current_dir = "";
        private bool initialized_on_map = false;
        private bool disposed_flag = false;
        private GLib.Cancellable? status_cancellable = null;
        private GLib.Cancellable? mutating_cancellable = null;

        private Gtk.Stack root_stack;

        // Empty / non-repo state
        private Adw.StatusPage empty_status;

        // Top compact bar
        private Gtk.MenuButton branch_btn;
        private Gtk.Label branch_label;
        private Gtk.Popover branch_popover;
        private Gtk.ListBox branch_list;
        private Gtk.Label sync_label;
        private Gtk.Button btn_pull;
        private Gtk.Button btn_push;
        private Gtk.Button btn_refresh;
        private Gtk.Spinner busy_spinner;

        // Commit bar
        private Gtk.Entry commit_entry;
        private Gtk.Button btn_commit;

        // Feedback label
        private Gtk.Label status_banner;

        // Staged & Unstaged sections
        private Gtk.Label staged_count_label;
        private Gtk.ListBox staged_list;
        private Gtk.Label unstaged_count_label;
        private Gtk.ListBox unstaged_list;

        // Unified Diff Viewer
        private Gtk.Box diff_container;
        private Gtk.Label diff_title_label;
        private GtkSource.Buffer diff_buffer;
        private GtkSource.View diff_view;

        public GitPanel (string? initial_dir = null) {
            Object (orientation: Gtk.Orientation.VERTICAL, spacing: 0);
            this.hexpand = true;
            this.vexpand = true;

            if (initial_dir != null && initial_dir.strip () != "") {
                current_dir = initial_dir.strip ();
            } else {
                current_dir = GLib.Environment.get_home_dir ();
            }

            setup_ui ();

            // Lazy-refresh on first map to keep cold startup fast
            this.map.connect (() => {
                if (!initialized_on_map && !disposed_flag) {
                    initialized_on_map = true;
                    refresh_async.begin ();
                }
            });
        }

        private void setup_ui () {
            root_stack = new Gtk.Stack () {
                transition_type = Gtk.StackTransitionType.CROSSFADE,
                hexpand = true,
                vexpand = true
            };

            // 1. Empty / Non-Repo State
            empty_status = new Adw.StatusPage () {
                icon_name = "folder-symbolic",
                title = "Not a Git Repository",
                description = "Initialize a Git repository in this directory to track changes."
            };
            var empty_btn_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) {
                halign = Gtk.Align.CENTER
            };
            var init_btn = new Gtk.Button.with_label ("Initialize Repository") {
                css_classes = { "suggested-action", "pill" }
            };
            init_btn.clicked.connect (() => {
                run_init_repo.begin ();
            });
            var gh_pub_empty_btn = new Gtk.Button.with_label ("Publish to GitHub") {
                css_classes = { "pill" }
            };
            gh_pub_empty_btn.clicked.connect (() => {
                var dlg = new GitHubPublishDialog (current_dir, null, "");
                dlg.present (this.get_root () as Gtk.Window);
            });
            empty_btn_box.append (init_btn);
            empty_btn_box.append (gh_pub_empty_btn);
            empty_status.set_child (empty_btn_box);
            root_stack.add_named (empty_status, "empty");

            // 2. Repository View
            var repo_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
                hexpand = true,
                vexpand = true
            };

            // Top compact toolbar
            var top_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
                margin_start = 8,
                margin_end = 8,
                margin_top = 6,
                margin_bottom = 6
            };
            top_bar.add_css_class ("flat");

            var branch_btn_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 4);
            var branch_icon = new Gtk.Image.from_icon_name ("git-branch-symbolic");
            branch_label = new Gtk.Label ("main") {
                css_classes = { "caption", "monospace" },
                ellipsize = Pango.EllipsizeMode.END,
                max_width_chars = 18
            };
            branch_btn_box.append (branch_icon);
            branch_btn_box.append (branch_label);

            branch_popover = new Gtk.Popover ();
            var pop_scroll = new Gtk.ScrolledWindow () {
                min_content_width = 200,
                max_content_height = 240,
                propagate_natural_height = true
            };
            branch_list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.NONE,
                css_classes = { "navigation-sidebar" }
            };
            branch_list.row_activated.connect (on_branch_row_activated);
            pop_scroll.set_child (branch_list);
            branch_popover.set_child (pop_scroll);

            branch_btn = new Gtk.MenuButton () {
                child = branch_btn_box,
                popover = branch_popover,
                css_classes = { "flat" },
                tooltip_text = "Switch Branch"
            };
            top_bar.append (branch_btn);

            sync_label = new Gtk.Label ("") {
                css_classes = { "caption", "dim-label", "monospace" },
                hexpand = true,
                xalign = 0,
                visible = false
            };
            top_bar.append (sync_label);

            // Spacer if sync_label is hidden
            var spacer = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) { hexpand = true };
            top_bar.append (spacer);

            busy_spinner = new Gtk.Spinner () {
                spinning = false,
                visible = false
            };
            top_bar.append (busy_spinner);

            var btn_gh_publish = new Gtk.Button.from_icon_name ("network-server-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Publish to GitHub / Pages / Wiki"
            };
            btn_gh_publish.clicked.connect (() => {
                var dlg = new GitHubPublishDialog (current_dir, null, "");
                dlg.present (this.get_root () as Gtk.Window);
            });
            top_bar.append (btn_gh_publish);

            btn_pull = new Gtk.Button.from_icon_name ("go-down-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Pull from Remote"
            };
            btn_pull.clicked.connect (() => { run_pull.begin (); });
            top_bar.append (btn_pull);

            btn_push = new Gtk.Button.from_icon_name ("go-up-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Push to Remote"
            };
            btn_push.clicked.connect (() => { run_push.begin (); });
            top_bar.append (btn_push);

            btn_refresh = new Gtk.Button.from_icon_name ("view-refresh-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Refresh Status"
            };
            btn_refresh.clicked.connect (() => { refresh_async.begin (); });
            top_bar.append (btn_refresh);

            repo_box.append (top_bar);
            repo_box.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            // Commit area
            var commit_box = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
                margin_start = 12,
                margin_end = 12,
                margin_top = 8,
                margin_bottom = 8
            };
            commit_entry = new Gtk.Entry () {
                placeholder_text = "Commit message…",
                hexpand = true
            };
            var commit_key_ctrl = new Gtk.EventControllerKey ();
            commit_key_ctrl.key_pressed.connect ((keyval, keycode, state) => {
                if ((state & Gdk.ModifierType.CONTROL_MASK) != 0 &&
                    (keyval == Gdk.Key.Return || keyval == Gdk.Key.KP_Enter)) {
                    on_commit_clicked ();
                    return true;
                }
                return false;
            });
            commit_entry.add_controller (commit_key_ctrl);

            btn_commit = new Gtk.Button.with_label ("Commit") {
                css_classes = { "suggested-action" },
                tooltip_text = "Commit Staged Changes (Ctrl+Enter)"
            };
            btn_commit.clicked.connect (on_commit_clicked);

            commit_box.append (commit_entry);
            commit_box.append (btn_commit);
            repo_box.append (commit_box);

            status_banner = new Gtk.Label ("") {
                css_classes = { "caption" },
                margin_start = 12,
                margin_end = 12,
                margin_bottom = 6,
                xalign = 0,
                wrap = true,
                visible = false
            };
            repo_box.append (status_banner);

            // Scrollable changes list
            var changes_scroll = new Gtk.ScrolledWindow () {
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                vscrollbar_policy = Gtk.PolicyType.AUTOMATIC,
                hexpand = true,
                vexpand = true
            };

            var changes_inner = new Gtk.Box (Gtk.Orientation.VERTICAL, 12) {
                margin_start = 12,
                margin_end = 12,
                margin_top = 4,
                margin_bottom = 12
            };

            // Staged Changes Section
            var staged_header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            staged_header.append (new Gtk.Label ("Staged Changes") {
                css_classes = { "heading", "caption" },
                xalign = 0,
                hexpand = true
            });
            staged_count_label = new Gtk.Label ("0") {
                css_classes = { "caption", "dim-label", "monospace" }
            };
            staged_header.append (staged_count_label);
            changes_inner.append (staged_header);

            staged_list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.NONE,
                css_classes = { "boxed-list" }
            };
            changes_inner.append (staged_list);

            // Unstaged Changes Section
            var unstaged_header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6);
            unstaged_header.append (new Gtk.Label ("Changes") {
                css_classes = { "heading", "caption" },
                xalign = 0,
                hexpand = true
            });
            unstaged_count_label = new Gtk.Label ("0") {
                css_classes = { "caption", "dim-label", "monospace" }
            };
            unstaged_header.append (unstaged_count_label);
            changes_inner.append (unstaged_header);

            unstaged_list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.NONE,
                css_classes = { "boxed-list" }
            };
            changes_inner.append (unstaged_list);

            changes_scroll.set_child (changes_inner);
            repo_box.append (changes_scroll);

            // Bottom Unified Diff Viewer
            diff_container = new Gtk.Box (Gtk.Orientation.VERTICAL, 0) {
                visible = false,
                vexpand = true
            };
            diff_container.append (new Gtk.Separator (Gtk.Orientation.HORIZONTAL));

            var diff_header = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 6) {
                margin_start = 10,
                margin_end = 6,
                margin_top = 4,
                margin_bottom = 4
            };
            diff_title_label = new Gtk.Label ("Diff") {
                css_classes = { "caption", "monospace" },
                ellipsize = Pango.EllipsizeMode.START,
                hexpand = true,
                xalign = 0
            };
            var diff_close_btn = new Gtk.Button.from_icon_name ("window-close-symbolic") {
                css_classes = { "flat" },
                tooltip_text = "Close Diff Viewer"
            };
            diff_close_btn.clicked.connect (() => {
                diff_container.visible = false;
            });
            diff_header.append (diff_title_label);
            diff_header.append (diff_close_btn);
            diff_container.append (diff_header);

            diff_buffer = new GtkSource.Buffer (null);
            diff_buffer.highlight_syntax = true;
            var lang_mgr = GtkSource.LanguageManager.get_default ();
            var diff_lang = lang_mgr.get_language ("diff");
            if (diff_lang != null) {
                diff_buffer.language = diff_lang;
            }
            apply_diff_scheme ();
            Adw.StyleManager.get_default ().notify["dark"].connect (() => {
                apply_diff_scheme ();
            });

            diff_view = new GtkSource.View.with_buffer (diff_buffer) {
                editable = false,
                cursor_visible = false,
                monospace = true,
                show_line_numbers = false,
                wrap_mode = Gtk.WrapMode.NONE,
                top_margin = 6,
                bottom_margin = 6,
                left_margin = 8,
                right_margin = 8
            };

            var diff_scroll = new Gtk.ScrolledWindow () {
                hscrollbar_policy = Gtk.PolicyType.AUTOMATIC,
                vscrollbar_policy = Gtk.PolicyType.AUTOMATIC,
                min_content_height = 150,
                hexpand = true,
                vexpand = true
            };
            diff_scroll.set_child (diff_view);
            diff_container.append (diff_scroll);

            repo_box.append (diff_container);

            root_stack.add_named (repo_box, "repo");
            this.append (root_stack);
        }

        private void apply_diff_scheme () {
            var style_mgr = Adw.StyleManager.get_default ();
            var scheme_mgr = GtkSource.StyleSchemeManager.get_default ();
            string scheme_id = style_mgr.dark ? "Adwaita-dark" : "Adwaita";
            var scheme = scheme_mgr.get_scheme (scheme_id);
            if (scheme != null) {
                diff_buffer.style_scheme = scheme;
            }
        }

        public void set_directory (string dir) {
            if (dir.strip () == "") return;
            current_dir = dir.strip ();
            diff_container.visible = false;
            if (this.get_mapped ()) {
                refresh_async.begin ();
            } else {
                initialized_on_map = false;
            }
        }

        private GLib.Cancellable reset_status_cancellable () {
            if (status_cancellable != null) {
                status_cancellable.cancel ();
            }
            status_cancellable = new GLib.Cancellable ();
            return status_cancellable;
        }

        private GLib.Cancellable reset_mutating_cancellable () {
            if (mutating_cancellable != null) {
                mutating_cancellable.cancel ();
            }
            mutating_cancellable = new GLib.Cancellable ();
            return mutating_cancellable;
        }

        private void set_busy (bool busy) {
            busy_spinner.visible = busy;
            busy_spinner.spinning = busy;
            btn_pull.sensitive = !busy;
            btn_push.sensitive = !busy;
            btn_refresh.sensitive = !busy;
            btn_commit.sensitive = !busy;
        }

        private void show_feedback (string msg, bool is_error = false) {
            status_banner.label = msg;
            if (is_error) {
                status_banner.add_css_class ("error");
                status_banner.remove_css_class ("dim-label");
            } else {
                status_banner.remove_css_class ("error");
                status_banner.add_css_class ("dim-label");
            }
            status_banner.visible = msg.length > 0;
        }

        public async void refresh_async () {
            if (disposed_flag || current_dir == "") return;
            var cancellable = reset_status_cancellable ();
            set_busy (true);
            show_feedback ("");

            try {
                var git = GitService.get_default ();
                var status = yield git.get_status_async (current_dir, cancellable);
                if (disposed_flag || cancellable.is_cancelled ()) return;

                if (!status.is_repo) {
                    root_stack.visible_child_name = "empty";
                    return;
                }

                root_stack.visible_child_name = "repo";
                branch_label.label = status.branch != "" ? status.branch : "HEAD";

                if (status.ahead > 0 || status.behind > 0) {
                    sync_label.label = @"↑$(status.ahead) ↓$(status.behind)";
                    sync_label.visible = true;
                } else {
                    sync_label.visible = false;
                }

                populate_file_list (staged_list, status.staged, true);
                staged_count_label.label = status.staged.size.to_string ();

                populate_file_list (unstaged_list, status.unstaged, false);
                unstaged_count_label.label = status.unstaged.size.to_string ();

                yield populate_branches_async (cancellable);
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) {
                    show_feedback (e.message, true);
                }
            } finally {
                set_busy (false);
            }
        }

        private async void populate_branches_async (GLib.Cancellable cancellable) {
            clear_listbox (branch_list);
            try {
                var branches = yield GitService.get_default ().list_branches_async (current_dir, cancellable);
                foreach (string b in branches) {
                    var row = new Gtk.ListBoxRow ();
                    var lbl = new Gtk.Label (b) {
                        xalign = 0,
                        margin_start = 8,
                        margin_end = 8,
                        margin_top = 6,
                        margin_bottom = 6,
                        css_classes = { "caption", "monospace" }
                    };
                    row.set_child (lbl);
                    row.set_data<string> ("branch_name", b);
                    branch_list.append (row);
                }
            } catch (GLib.Error e) {}
        }

        private void on_branch_row_activated (Gtk.ListBoxRow row) {
            string? b = row.get_data<string> ("branch_name");
            branch_popover.popdown ();
            if (b != null && b != "") {
                switch_branch_async.begin (b);
            }
        }

        private async void switch_branch_async (string branch_name) {
            var cancellable = reset_mutating_cancellable ();
            set_busy (true);
            try {
                yield GitService.get_default ().checkout_branch_async (current_dir, branch_name, false, cancellable);
                yield refresh_async ();
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) show_feedback (e.message, true);
                set_busy (false);
            }
        }

        private void populate_file_list (Gtk.ListBox list_box, Gee.ArrayList<GitFileStatus> files, bool is_staged) {
            clear_listbox (list_box);

            if (files.size == 0) {
                var empty_row = new Gtk.ListBoxRow () { activatable = false };
                empty_row.set_child (new Gtk.Label (is_staged ? "No staged changes" : "Working tree clean") {
                    css_classes = { "dim-label", "caption" },
                    margin_top = 8,
                    margin_bottom = 8,
                    xalign = 0.5f
                });
                list_box.append (empty_row);
                return;
            }

            foreach (var item in files) {
                var row = new Gtk.ListBoxRow () { activatable = false };
                var hbox = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) {
                    margin_start = 10,
                    margin_end = 6,
                    margin_top = 6,
                    margin_bottom = 6
                };

                var badge = new Gtk.Label (item.status_code) {
                    css_classes = { "caption", "monospace", status_css_class (item.status_code) },
                    width_chars = 2,
                    xalign = 0.5f
                };
                hbox.append (badge);

                var path_lbl = new Gtk.Label (item.path) {
                    css_classes = { "caption" },
                    ellipsize = Pango.EllipsizeMode.START,
                    hexpand = true,
                    xalign = 0,
                    tooltip_text = item.path
                };
                hbox.append (path_lbl);

                string file_path = item.path;
                if (item.is_conflicted) {
                    var btn_ours = new Gtk.Button.with_label ("Ours") {
                        css_classes = { "flat", "caption" },
                        tooltip_text = "Resolve conflict using our version (--ours)"
                    };
                    btn_ours.clicked.connect (() => {
                        resolve_conflict_file_async.begin (file_path, "ours");
                    });
                    hbox.append (btn_ours);

                    var btn_theirs = new Gtk.Button.with_label ("Theirs") {
                        css_classes = { "flat", "caption" },
                        tooltip_text = "Resolve conflict using their version (--theirs)"
                    };
                    btn_theirs.clicked.connect (() => {
                        resolve_conflict_file_async.begin (file_path, "theirs");
                    });
                    hbox.append (btn_theirs);
                }

                var btn_diff = new Gtk.Button.from_icon_name ("document-properties-symbolic") {
                    css_classes = { "flat" },
                    tooltip_text = "Preview Diff"
                };
                btn_diff.clicked.connect (() => {
                    load_diff_async.begin (file_path, is_staged);
                });
                hbox.append (btn_diff);

                if (is_staged) {
                    var btn_unstage = new Gtk.Button.from_icon_name ("list-remove-symbolic") {
                        css_classes = { "flat" },
                        tooltip_text = "Unstage File"
                    };
                    btn_unstage.clicked.connect (() => {
                        unstage_file_async.begin (file_path);
                    });
                    hbox.append (btn_unstage);
                } else {
                    var btn_discard = new Gtk.Button.from_icon_name ("user-trash-symbolic") {
                        css_classes = { "flat" },
                        tooltip_text = "Discard Changes"
                    };
                    btn_discard.clicked.connect (() => {
                        confirm_discard (file_path);
                    });
                    hbox.append (btn_discard);

                    var btn_stage = new Gtk.Button.from_icon_name ("list-add-symbolic") {
                        css_classes = { "flat" },
                        tooltip_text = "Stage File"
                    };
                    btn_stage.clicked.connect (() => {
                        stage_file_async.begin (file_path);
                    });
                    hbox.append (btn_stage);
                }

                row.set_child (hbox);
                list_box.append (row);
            }
        }

        private string status_css_class (string code) {
            switch (code) {
                case "A":
                case "?":
                    return "success";
                case "D":
                    return "error";
                case "U":
                    return "warning";
                default:
                    return "accent";
            }
        }

        private void confirm_discard (string file_path) {
            var dlg = new Adw.AlertDialog (
                "Discard Changes?",
                @"Discard all unstaged changes in '$file_path'? This cannot be undone."
            );
            dlg.add_response ("cancel", "Cancel");
            dlg.add_response ("discard", "Discard");
            dlg.set_response_appearance ("discard", Adw.ResponseAppearance.DESTRUCTIVE);
            dlg.set_default_response ("cancel");
            dlg.set_close_response ("cancel");

            dlg.response.connect ((resp) => {
                if (resp == "discard") {
                    discard_file_async.begin (file_path);
                }
            });

            var win = this.get_root () as Gtk.Window;
            if (win != null) {
                dlg.present (win);
            }
        }

        private async void stage_file_async (string path) {
            var cancellable = reset_mutating_cancellable ();
            try {
                yield GitService.get_default ().stage_file_async (current_dir, path, cancellable);
                yield refresh_async ();
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) show_feedback (e.message, true);
            }
        }

        private async void unstage_file_async (string path) {
            var cancellable = reset_mutating_cancellable ();
            try {
                yield GitService.get_default ().unstage_file_async (current_dir, path, cancellable);
                yield refresh_async ();
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) show_feedback (e.message, true);
            }
        }

        private async void discard_file_async (string path) {
            var cancellable = reset_mutating_cancellable ();
            try {
                yield GitService.get_default ().discard_file_async (current_dir, path, cancellable);
                yield refresh_async ();
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) show_feedback (e.message, true);
            }
        }

        private async void resolve_conflict_file_async (string path, string strategy) {
            var cancellable = reset_mutating_cancellable ();
            try {
                bool ok = yield GitService.get_default ().resolve_conflict_async (current_dir, path, strategy, cancellable);
                if (!ok && !disposed_flag && !cancellable.is_cancelled ()) {
                    show_feedback (@"Failed to resolve conflict for '$path' ($strategy)", true);
                }
                yield refresh_async ();
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) show_feedback (e.message, true);
            }
        }

        private async void load_diff_async (string path, bool staged) {
            var cancellable = reset_status_cancellable ();
            try {
                string diff_text = yield GitService.get_default ().get_diff_async (current_dir, path, staged, cancellable);
                if (disposed_flag || cancellable.is_cancelled ()) return;

                diff_title_label.label = staged ? @"$path (staged)" : path;
                diff_buffer.text = diff_text.length > 0 ? diff_text : "(No diff output available)";
                apply_diff_scheme ();
                diff_container.visible = true;
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) show_feedback (e.message, true);
            }
        }

        private void on_commit_clicked () {
            string msg = commit_entry.text.strip ();
            if (msg == "") {
                show_feedback ("Enter a commit message first.", true);
                commit_entry.grab_focus ();
                return;
            }
            run_commit.begin (msg);
        }

        private async void run_commit (string msg) {
            var cancellable = reset_mutating_cancellable ();
            set_busy (true);
            try {
                yield GitService.get_default ().commit_async (current_dir, msg, cancellable);
                commit_entry.text = "";
                show_feedback ("Committed successfully.");
                yield refresh_async ();
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) show_feedback (e.message, true);
                set_busy (false);
            }
        }

        private async void run_pull () {
            var cancellable = reset_mutating_cancellable ();
            set_busy (true);
            try {
                yield GitService.get_default ().pull_async (current_dir, cancellable);
                show_feedback ("Pulled latest changes.");
                yield refresh_async ();
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) show_feedback (e.message, true);
                set_busy (false);
            }
        }

        private async void run_push () {
            var cancellable = reset_mutating_cancellable ();
            set_busy (true);
            try {
                yield GitService.get_default ().push_async (current_dir, cancellable);
                show_feedback ("Pushed commits to remote.");
                yield refresh_async ();
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) show_feedback (e.message, true);
                set_busy (false);
            }
        }

        private async void run_init_repo () {
            var cancellable = reset_mutating_cancellable ();
            try {
                yield GitService.get_default ().init_repo_async (current_dir, cancellable);
                yield refresh_async ();
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED)) show_feedback (e.message, true);
            }
        }

        private void clear_listbox (Gtk.ListBox box) {
            Gtk.Widget? child = box.get_first_child ();
            while (child != null) {
                Gtk.Widget? next = child.get_next_sibling ();
                box.remove (child);
                child = next;
            }
        }

        public override void dispose () {
            disposed_flag = true;
            if (status_cancellable != null) {
                status_cancellable.cancel ();
                status_cancellable = null;
            }
            if (mutating_cancellable != null) {
                mutating_cancellable.cancel ();
                mutating_cancellable = null;
            }
            base.dispose ();
        }
    }
}
