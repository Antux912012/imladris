// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gtk;
using Adw;
using Imladris.Services;

namespace Imladris.UI {

    /**
     * Remote-SSH & HPC Cluster Manager dialog.
     * Provides SSHFS workspace mounting and live Slurm squeue inspection.
     */
    public class RemoteSshDialog : Adw.Dialog {

        public signal void workspace_mounted (string local_mount_path);

        private Adw.ViewStack view_stack;
        private GLib.Cancellable? active_cancellable = null;
        private bool disposed_flag = false;
        private string? editing_profile_id = null;

        // Tab 1: Profiles & Mount
        private Gtk.ListBox profiles_list;
        private Adw.EntryRow name_row;
        private Adw.EntryRow host_row;
        private Adw.EntryRow port_row;
        private Adw.EntryRow user_row;
        private Adw.EntryRow remote_path_row;
        private Adw.EntryRow identity_row;

        private Gtk.Button btn_test;
        private Gtk.Button btn_save;
        private Gtk.Button btn_mount;
        private Gtk.Spinner ssh_spinner;
        private Gtk.Label ssh_status_label;

        // Tab 2: Slurm Queue
        private Gtk.DropDown slurm_profile_dropdown;
        private Gtk.Button btn_refresh_squeue;
        private Gtk.Spinner slurm_spinner;
        private Gtk.Label slurm_status_label;
        private Gtk.ListBox slurm_list;
        private Gee.ArrayList<SshProfile> cached_profiles;

        public RemoteSshDialog () {
            Object (
                title: "Remote-SSH & HPC Cluster",
                content_width: 640,
                content_height: 520
            );

            cached_profiles = new Gee.ArrayList<SshProfile> ();
            setup_ui ();
            reload_profiles ();

            this.closed.connect (() => {
                cancel_active ();
            });
        }

        private void setup_ui () {
            var toolbar_view = new Adw.ToolbarView ();

            var header = new Adw.HeaderBar ();
            view_stack = new Adw.ViewStack ();

            var switcher = new Adw.ViewSwitcher () {
                stack = view_stack,
                policy = Adw.ViewSwitcherPolicy.WIDE
            };
            header.set_title_widget (switcher);
            toolbar_view.add_top_bar (header);

            // Tab 1: Profiles & Mount
            var tab1_scroll = new Gtk.ScrolledWindow () {
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                vscrollbar_policy = Gtk.PolicyType.AUTOMATIC
            };
            var tab1_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 14) {
                margin_top = 12,
                margin_bottom = 12,
                margin_start = 12,
                margin_end = 12
            };

            var saved_group = new Adw.PreferencesGroup () {
                title = "Saved Cluster Profiles"
            };
            profiles_list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.NONE,
                css_classes = { "boxed-list" }
            };
            saved_group.add (profiles_list);
            tab1_box.append (saved_group);

            var form_group = new Adw.PreferencesGroup () {
                title = "New / Edit Cluster Profile"
            };

            name_row = new Adw.EntryRow () { title = "Profile Name" };
            host_row = new Adw.EntryRow () { title = "Host (e.g. login.hpc.telethon.it)" };
            port_row = new Adw.EntryRow () { title = "Port", text = "22" };
            user_row = new Adw.EntryRow () { title = "Username" };
            remote_path_row = new Adw.EntryRow () { title = "Remote Path (e.g. /scratch/user)" };
            identity_row = new Adw.EntryRow () { title = "Identity File (e.g. ~/.ssh/id_ed25519)" };

            var browse_key_btn = new Gtk.Button.from_icon_name ("folder-open-symbolic") {
                valign = Gtk.Align.CENTER,
                css_classes = { "flat" },
                tooltip_text = "Browse SSH Identity File"
            };
            browse_key_btn.clicked.connect (on_browse_identity_file);
            identity_row.add_suffix (browse_key_btn);

            form_group.add (name_row);
            form_group.add (host_row);
            form_group.add (port_row);
            form_group.add (user_row);
            form_group.add (remote_path_row);
            form_group.add (identity_row);
            tab1_box.append (form_group);

            // Action bar
            var action_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);

            ssh_spinner = new Gtk.Spinner () {
                spinning = false,
                visible = false
            };
            action_bar.append (ssh_spinner);

            var spacer = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 0) { hexpand = true };
            action_bar.append (spacer);

            btn_test = new Gtk.Button.with_label ("Test Connection");
            btn_test.clicked.connect (() => { run_test_connection.begin (); });
            action_bar.append (btn_test);

            btn_save = new Gtk.Button.with_label ("Save Profile");
            btn_save.clicked.connect (on_save_profile);
            action_bar.append (btn_save);

            btn_mount = new Gtk.Button.with_label ("Mount & Open Workspace") {
                css_classes = { "suggested-action" }
            };
            btn_mount.clicked.connect (() => { run_mount_from_form.begin (); });
            action_bar.append (btn_mount);

            tab1_box.append (action_bar);

            ssh_status_label = new Gtk.Label ("") {
                css_classes = { "caption" },
                wrap = true,
                xalign = 0,
                visible = false
            };
            tab1_box.append (ssh_status_label);

            tab1_scroll.set_child (tab1_box);
            var page1 = view_stack.add_titled (tab1_scroll, "profiles", "Profiles & Mount");
            page1.icon_name = "network-server-symbolic";

            // Tab 2: Slurm Queue
            var tab2_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 12) {
                margin_top = 12,
                margin_bottom = 12,
                margin_start = 12,
                margin_end = 12
            };

            var slurm_bar = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8);
            slurm_bar.append (new Gtk.Label ("Cluster:") {
                css_classes = { "caption", "dim-label" }
            });

            slurm_profile_dropdown = new Gtk.DropDown (null, null) {
                hexpand = true
            };
            slurm_bar.append (slurm_profile_dropdown);

            slurm_spinner = new Gtk.Spinner () {
                spinning = false,
                visible = false
            };
            slurm_bar.append (slurm_spinner);

            btn_refresh_squeue = new Gtk.Button.from_icon_name ("view-refresh-symbolic") {
                tooltip_text = "Refresh squeue"
            };
            btn_refresh_squeue.clicked.connect (() => { refresh_slurm_queue.begin (); });
            slurm_bar.append (btn_refresh_squeue);

            tab2_box.append (slurm_bar);

            slurm_status_label = new Gtk.Label ("Select a cluster profile and click Refresh to inspect squeue.") {
                css_classes = { "caption", "dim-label" },
                wrap = true,
                xalign = 0
            };
            tab2_box.append (slurm_status_label);

            var slurm_scroll = new Gtk.ScrolledWindow () {
                hscrollbar_policy = Gtk.PolicyType.NEVER,
                vscrollbar_policy = Gtk.PolicyType.AUTOMATIC,
                hexpand = true,
                vexpand = true
            };
            slurm_list = new Gtk.ListBox () {
                selection_mode = Gtk.SelectionMode.NONE,
                css_classes = { "boxed-list" }
            };
            slurm_scroll.set_child (slurm_list);
            tab2_box.append (slurm_scroll);

            var page2 = view_stack.add_titled (tab2_box, "slurm", "Slurm Queue");
            page2.icon_name = "view-list-symbolic";

            toolbar_view.set_content (view_stack);
            this.set_child (toolbar_view);
        }

        private void on_browse_identity_file () {
            var chooser = new Gtk.FileDialog () {
                title = "Select SSH Identity Key"
            };
            string ssh_dir = GLib.Path.build_filename (GLib.Environment.get_home_dir (), ".ssh");
            if (GLib.FileUtils.test (ssh_dir, GLib.FileTest.IS_DIR)) {
                chooser.set_initial_folder (GLib.File.new_for_path (ssh_dir));
            }
            var win = this.get_root () as Gtk.Window;
            chooser.open.begin (win, active_cancellable, (obj, res) => {
                try {
                    var file = chooser.open.end (res);
                    if (file != null && file.get_path () != null) {
                        identity_row.text = file.get_path ();
                    }
                } catch (GLib.Error e) {}
            });
        }

        private void reload_profiles () {
            clear_listbox (profiles_list);
            var ssh = RemoteSshService.get_default ();
            cached_profiles = ssh.list_profiles ();

            var model = new Gtk.StringList (null);

            if (cached_profiles.size == 0) {
                var empty_row = new Gtk.ListBoxRow () { activatable = false };
                empty_row.set_child (new Gtk.Label ("No saved cluster profiles yet.") {
                    css_classes = { "dim-label", "caption" },
                    margin_top = 12,
                    margin_bottom = 12
                });
                profiles_list.append (empty_row);
            } else {
                foreach (var prof in cached_profiles) {
                    model.append (@"$(prof.name) ($(prof.username)@$(prof.host))");
                    profiles_list.append (build_profile_row (prof));
                }
            }

            slurm_profile_dropdown.set_model (model);
            btn_refresh_squeue.sensitive = cached_profiles.size > 0;
        }

        private Gtk.ListBoxRow build_profile_row (SshProfile prof) {
            var row = new Gtk.ListBoxRow () { activatable = false };
            var hbox = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 8) {
                margin_start = 12,
                margin_end = 8,
                margin_top = 8,
                margin_bottom = 8
            };

            var info_box = new Gtk.Box (Gtk.Orientation.VERTICAL, 2) { hexpand = true };
            var title_lbl = new Gtk.Label (prof.name) {
                css_classes = { "heading" },
                xalign = 0,
                ellipsize = Pango.EllipsizeMode.END
            };
            string sub = @"$(prof.username)@$(prof.host):$(prof.port) — $(prof.remote_path)";
            var sub_lbl = new Gtk.Label (sub) {
                css_classes = { "caption", "dim-label", "monospace" },
                xalign = 0,
                ellipsize = Pango.EllipsizeMode.MIDDLE
            };
            info_box.append (title_lbl);
            info_box.append (sub_lbl);
            hbox.append (info_box);

            if (prof.is_mounted) {
                var mounted_badge = new Gtk.Label ("Mounted") {
                    css_classes = { "caption", "success" },
                    valign = Gtk.Align.CENTER
                };
                hbox.append (mounted_badge);

                var btn_unmount = new Gtk.Button.with_label ("Unmount") {
                    css_classes = { "flat" },
                    valign = Gtk.Align.CENTER,
                    tooltip_text = "Unmount SSHFS Workspace"
                };
                btn_unmount.clicked.connect (() => { run_unmount_profile.begin (prof); });
                hbox.append (btn_unmount);
            }

            var btn_edit = new Gtk.Button.from_icon_name ("document-edit-symbolic") {
                css_classes = { "flat" },
                valign = Gtk.Align.CENTER,
                tooltip_text = "Load into Editor"
            };
            btn_edit.clicked.connect (() => { load_profile_into_form (prof); });
            hbox.append (btn_edit);

            var btn_connect = new Gtk.Button.from_icon_name ("network-server-symbolic") {
                css_classes = { "flat" },
                valign = Gtk.Align.CENTER,
                tooltip_text = "Mount & Open Workspace"
            };
            btn_connect.clicked.connect (() => { run_mount_profile.begin (prof); });
            hbox.append (btn_connect);

            var btn_delete = new Gtk.Button.from_icon_name ("user-trash-symbolic") {
                css_classes = { "flat" },
                valign = Gtk.Align.CENTER,
                tooltip_text = "Delete Profile"
            };
            btn_delete.clicked.connect (() => {
                RemoteSshService.get_default ().delete_profile (prof.id);
                if (editing_profile_id == prof.id) editing_profile_id = null;
                reload_profiles ();
            });
            hbox.append (btn_delete);

            row.set_child (hbox);
            return row;
        }

        private void load_profile_into_form (SshProfile prof) {
            editing_profile_id = prof.id;
            name_row.text = prof.name;
            host_row.text = prof.host;
            port_row.text = prof.port.to_string ();
            user_row.text = prof.username;
            remote_path_row.text = prof.remote_path;
            identity_row.text = prof.identity_file;
        }

        private SshProfile? build_profile_from_form () {
            string host = host_row.text.strip ();
            string user = user_row.text.strip ();
            if (host == "" || user == "") {
                show_ssh_status ("Host and Username are required.", true);
                return null;
            }
            int port = int.parse (port_row.text.strip ());
            if (port <= 0 || port > 65535) port = 22;

            var prof = new SshProfile ();
            prof.id = editing_profile_id ?? GLib.Uuid.string_random ();
            prof.name = name_row.text.strip () != "" ? name_row.text.strip () : @"$user@$host";
            prof.host = host;
            prof.port = port;
            prof.username = user;
            prof.remote_path = remote_path_row.text.strip () != "" ? remote_path_row.text.strip () : "~";
            prof.identity_file = identity_row.text.strip ();
            return prof;
        }

        private void on_save_profile () {
            var prof = build_profile_from_form ();
            if (prof == null) return;

            RemoteSshService.get_default ().save_profile (prof);
            editing_profile_id = prof.id;
            reload_profiles ();
            show_ssh_status (@"Saved profile '$(prof.name)'.", false);
        }

        private GLib.Cancellable reset_cancellable () {
            cancel_active ();
            active_cancellable = new GLib.Cancellable ();
            return active_cancellable;
        }

        private void cancel_active () {
            if (active_cancellable != null) {
                active_cancellable.cancel ();
                active_cancellable = null;
            }
        }

        private void set_ssh_busy (bool busy) {
            ssh_spinner.visible = busy;
            ssh_spinner.spinning = busy;
            btn_test.sensitive = !busy;
            btn_save.sensitive = !busy;
            btn_mount.sensitive = !busy;
        }

        private void show_ssh_status (string msg, bool is_error) {
            ssh_status_label.label = msg;
            if (is_error) {
                ssh_status_label.add_css_class ("error");
                ssh_status_label.remove_css_class ("dim-label");
            } else {
                ssh_status_label.remove_css_class ("error");
                ssh_status_label.add_css_class ("dim-label");
            }
            ssh_status_label.visible = msg.length > 0;
        }

        private async void run_test_connection () {
            var prof = build_profile_from_form ();
            if (prof == null) return;

            var cancellable = reset_cancellable ();
            set_ssh_busy (true);
            show_ssh_status (@"Testing SSH connection to $(prof.host)…", false);

            try {
                bool ok = yield RemoteSshService.get_default ().test_connection_async (prof, cancellable);
                if (!disposed_flag) {
                    show_ssh_status (ok ? "✔ SSH connection verified" : "✖ Connection failed", !ok);
                }
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED) && !disposed_flag) {
                    show_ssh_status (@"✖ Connection failed: $(e.message)", true);
                }
            } finally {
                set_ssh_busy (false);
            }
        }

        private async void run_mount_from_form () {
            var prof = build_profile_from_form ();
            if (prof == null) return;

            RemoteSshService.get_default ().save_profile (prof);
            editing_profile_id = prof.id;
            reload_profiles ();
            yield run_mount_profile (prof);
        }

        private async void run_mount_profile (SshProfile prof) {
            var cancellable = reset_cancellable ();
            set_ssh_busy (true);
            show_ssh_status (@"Mounting $(prof.username)@$(prof.host):$(prof.remote_path)…", false);

            try {
                string local_path = yield RemoteSshService.get_default ().mount_profile_async (prof, cancellable);
                if (disposed_flag || cancellable.is_cancelled ()) return;

                reload_profiles ();
                show_ssh_status (@"✔ Mounted at $local_path", false);
                workspace_mounted (local_path);
                this.close ();
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED) && !disposed_flag) {
                    show_ssh_status (@"✖ Mount failed: $(e.message)", true);
                }
            } finally {
                set_ssh_busy (false);
            }
        }

        private async void run_unmount_profile (SshProfile prof) {
            var cancellable = reset_cancellable ();
            set_ssh_busy (true);
            try {
                yield RemoteSshService.get_default ().unmount_profile_async (prof, cancellable);
                if (!disposed_flag) {
                    reload_profiles ();
                    show_ssh_status (@"Unmounted '$(prof.name)'.", false);
                }
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED) && !disposed_flag) {
                    show_ssh_status (@"✖ Unmount failed: $(e.message)", true);
                }
            } finally {
                set_ssh_busy (false);
            }
        }

        private async void refresh_slurm_queue () {
            uint idx = slurm_profile_dropdown.selected;
            if (idx >= cached_profiles.size) return;

            var prof = cached_profiles[(int) idx];
            var cancellable = reset_cancellable ();

            slurm_spinner.visible = true;
            slurm_spinner.spinning = true;
            btn_refresh_squeue.sensitive = false;
            slurm_status_label.label = @"Querying squeue on $(prof.host)…";
            clear_listbox (slurm_list);

            try {
                var jobs = yield RemoteSshService.get_default ().query_squeue_async (prof, cancellable);
                if (disposed_flag || cancellable.is_cancelled ()) return;

                if (jobs.size == 0) {
                    slurm_status_label.label = @"No active Slurm jobs for $(prof.username) on $(prof.host).";
                } else {
                    slurm_status_label.label = @"$(jobs.size) job(s) in queue on $(prof.host):";
                    foreach (var job in jobs) {
                        slurm_list.append (build_slurm_job_row (job));
                    }
                }
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.CANCELLED) && !disposed_flag) {
                    slurm_status_label.label = @"✖ squeue failed: $(e.message)";
                }
            } finally {
                slurm_spinner.spinning = false;
                slurm_spinner.visible = false;
                btn_refresh_squeue.sensitive = true;
            }
        }

        private Gtk.ListBoxRow build_slurm_job_row (SlurmJob job) {
            var row = new Gtk.ListBoxRow () { activatable = false };
            var hbox = new Gtk.Box (Gtk.Orientation.HORIZONTAL, 10) {
                margin_start = 12,
                margin_end = 12,
                margin_top = 8,
                margin_bottom = 8
            };

            hbox.append (new Gtk.Label (job.job_id) {
                css_classes = { "caption", "monospace", "dim-label" },
                width_chars = 9,
                xalign = 0
            });

            hbox.append (new Gtk.Label (job.name) {
                css_classes = { "heading" },
                hexpand = true,
                xalign = 0,
                ellipsize = Pango.EllipsizeMode.END
            });

            string state_up = job.state.up ();
            string state_css = "dim-label";
            if (state_up == "RUNNING" || state_up == "R") {
                state_css = "success";
            } else if (state_up == "PENDING" || state_up == "PD") {
                state_css = "warning";
            } else if (state_up == "FAILED" || state_up == "TIMEOUT" || state_up == "CANCELLED") {
                state_css = "error";
            }

            hbox.append (new Gtk.Label (job.state) {
                css_classes = { "caption", "monospace", state_css },
                width_chars = 10,
                xalign = 0.5f
            });

            hbox.append (new Gtk.Label (job.elapsed_time) {
                css_classes = { "caption", "monospace" },
                width_chars = 9,
                xalign = 1
            });

            hbox.append (new Gtk.Label (@"$(job.nodes)n") {
                css_classes = { "caption", "dim-label", "monospace" },
                width_chars = 4,
                xalign = 1
            });

            hbox.append (new Gtk.Label (job.partition) {
                css_classes = { "caption", "dim-label" },
                width_chars = 10,
                xalign = 1,
                ellipsize = Pango.EllipsizeMode.END
            });

            row.set_child (hbox);
            return row;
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
            cancel_active ();
            base.dispose ();
        }
    }
}
