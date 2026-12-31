// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Soup;

namespace Imladris.Core {

    /**
     * Centralized fail-closed HTTP transport factory.
     * Enforces Air-Gapped mode (including IMLADRIS_AIRGAPPED=1), redirect validation,
     * and safe signal/cancellable cleanup before issuing outbound network requests.
     */
    public class PolicyTransportFactory : GLib.Object {

        public static void validate_message_egress (Soup.Message msg, bool allow_local_only = false) throws GLib.Error {
            var settings = SettingsManager.get_default ();
            var uri = msg.get_uri ();
            string url = uri != null ? uri.to_string () : "";

            if (settings.is_airgapped ()) {
                if (!SettingsManager.is_local_url (url)) {
                    throw new GLib.IOError.PERMISSION_DENIED (
                        "Blocked outbound request in Air-Gapped Mode: %s", url
                    );
                }
            } else if (allow_local_only && !SettingsManager.is_local_url (url)) {
                throw new GLib.IOError.PERMISSION_DENIED (
                    "Blocked non-loopback request by local-only policy: %s", url
                );
            }
        }

        public static async GLib.Bytes send_and_read_async (
            Soup.Session session,
            Soup.Message msg,
            bool allow_local_only = false,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            validate_message_egress (msg, allow_local_only);

            var internal_cancel = new GLib.Cancellable ();
            ulong ext_cancel_hid = 0;
            if (cancellable != null) {
                ext_cancel_hid = cancellable.connect (() => {
                    internal_cancel.cancel ();
                });
            }

            ulong restarted_hid = msg.restarted.connect (() => {
                try {
                    validate_message_egress (msg, allow_local_only);
                } catch (GLib.Error e) {
                    internal_cancel.cancel ();
                    GLib.warning ("PolicyTransportFactory blocked redirect: %s", e.message);
                }
            });

            try {
                return yield session.send_and_read_async (msg, GLib.Priority.DEFAULT, internal_cancel);
            } finally {
                msg.disconnect (restarted_hid);
                if (cancellable != null && ext_cancel_hid != 0) {
                    cancellable.disconnect (ext_cancel_hid);
                }
            }
        }
    }
}
