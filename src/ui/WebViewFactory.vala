// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

namespace Imladris.UI {

    /**
     * Central place to create WebKit views so the hardware acceleration
     * preference is applied consistently, and live, to every preview.
     */
    public class WebViewFactory : GLib.Object {

        public static WebKit.WebView create () {
            var web_view = new WebKit.WebView () {
                hexpand = true,
                vexpand = true
            };

            var manager = Core.SettingsManager.get_default ();
            apply_policy (web_view.get_settings (), manager.hardware_acceleration_enabled);

            // Weak reference so the handler never keeps a destroyed view alive.
            var weak_view = GLib.WeakRef (web_view);
            ulong handler = 0;
            handler = manager.hardware_acceleration_changed.connect ((enabled) => {
                var view = (WebKit.WebView?) weak_view.get ();
                if (view == null) {
                    manager.disconnect (handler);
                    return;
                }
                apply_policy (view.get_settings (), enabled);
                string? uri = view.uri;
                if (uri != null && (uri.has_prefix ("http://") || uri.has_prefix ("https://"))) {
                    view.reload ();
                }
            });

            return web_view;
        }

        /**
         * Attaches downloadHandler() export support and external-link handling for Shiny WebViews.
         */
        public static void attach_shiny_handlers (WebKit.WebView web_view, Gtk.Window? parent_win = null) {
            var session = web_view.get_network_session ();
            if (session != null) {
                var weak_view = GLib.WeakRef (web_view);
                ulong dl_hid = 0;
                dl_hid = session.download_started.connect ((download) => {
                    var view = (WebKit.WebView?) weak_view.get ();
                    if (view == null) {
                        session.disconnect (dl_hid);
                        return;
                    }
                    if (download.get_web_view () != view) {
                        return;
                    }
                    download.decide_destination.connect ((suggested_filename) => {
                        string dl_dir = GLib.Environment.get_user_special_dir (GLib.UserDirectory.DOWNLOAD)
                            ?? GLib.Environment.get_home_dir ();
                        string fname = (suggested_filename != null && suggested_filename.strip ().length > 0)
                            ? Path.get_basename (suggested_filename)
                            : @"shiny-export-$(GLib.get_monotonic_time ()).bin";
                        string dest_path = deduplicate_download_path (dl_dir, fname);
                        download.set_destination (GLib.File.new_for_path (dest_path).get_uri ());
                        return true;
                    });
                });
            }

            web_view.decide_policy.connect ((decision, decision_type) => {
                if (decision_type == WebKit.PolicyDecisionType.NAVIGATION_ACTION ||
                    decision_type == WebKit.PolicyDecisionType.NEW_WINDOW_ACTION) {
                    var nav = decision as WebKit.NavigationPolicyDecision;
                    if (nav != null) {
                        string? uri = nav.navigation_action.get_request ().uri;
                        if (uri != null && (uri.has_prefix ("http://") || uri.has_prefix ("https://")) &&
                            !Core.SettingsManager.is_local_url (uri)) {
                            try {
                                GLib.AppInfo.launch_default_for_uri (uri, null);
                            } catch (GLib.Error e) {}
                            decision.ignore ();
                            return true;
                        }
                    }
                }
                return false;
            });
        }

        private static string deduplicate_download_path (string dir, string fname) {
            string candidate = Path.build_filename (dir, fname);
            if (!GLib.FileUtils.test (candidate, GLib.FileTest.EXISTS)) {
                return candidate;
            }
            int dot = fname.last_index_of_char ('.');
            string stem = (dot > 0) ? fname.substring (0, dot) : fname;
            string ext = (dot > 0) ? fname.substring (dot) : "";
            for (int n = 1; n < 10000; n++) {
                string next = Path.build_filename (dir, @"$stem ($n)$ext");
                if (!GLib.FileUtils.test (next, GLib.FileTest.EXISTS)) {
                    return next;
                }
            }
            return Path.build_filename (dir, @"$stem-$(GLib.get_monotonic_time ())$ext");
        }

        private static void apply_policy (WebKit.Settings settings, bool hw_accel) {
            // Match Apostrophe's WebKitGTK 6.0 Flatpak default (ALWAYS = 0) when GPU
            // acceleration is enabled and DMABUF is not explicitly disabled, falling back
            // to NEVER only when software rendering or WEBKIT_DISABLE_DMABUF_RENDERER=1 is set.
            bool dmabuf_disabled = GLib.Environment.get_variable ("WEBKIT_DISABLE_DMABUF_RENDERER") == "1";
            bool enable_hw = hw_accel && !dmabuf_disabled;
            settings.hardware_acceleration_policy = enable_hw
                ? WebKit.HardwareAccelerationPolicy.ALWAYS
                : WebKit.HardwareAccelerationPolicy.NEVER;
            settings.enable_webgl = enable_hw;
            settings.allow_file_access_from_file_urls = false;
            settings.allow_universal_access_from_file_urls = false;
            settings.enable_write_console_messages_to_stdout = false;
            settings.enable_developer_extras = false;
        }
    }
}
