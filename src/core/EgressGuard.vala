// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;

namespace Imladris.Core {

    /**
     * Unified outbound network policy guard enforcing Air-Gapped Mode,
     * PHI Data Lock, same-origin checks, and safe API-key attachment.
     */
    public class EgressGuard : GLib.Object {

        /**
         * Returns true when host refers strictly to the local loopback interface.
         */
        public static bool is_loopback_host (string host) {
            string h = host.strip ().down ();
            return h == "localhost" || h == "127.0.0.1" || h == "::1" || h == "[::1]";
        }

        /**
         * Validates an outbound HTTP/HTTPS URL against Air-Gapped Mode and PHI Data Lock.
         *
         * @param url Target URL string.
         * @param feature_name Human-readable caller feature name for error messages.
         * @param error_reason Output human-readable reason when blocked (null if allowed).
         * @param allow_loopback Whether loopback hosts bypass air-gapped / PHI lock.
         * @return True if the request is permitted, false otherwise.
         */
        public static bool validate_url (
            string url,
            string feature_name,
            out string? error_reason,
            bool allow_loopback = true
        ) {
            error_reason = null;
            string trimmed = url.strip ();
            if (trimmed.length == 0) {
                error_reason = @"$feature_name blocked: target URL is empty.";
                return false;
            }

            GLib.Uri uri;
            try {
                uri = GLib.Uri.parse (trimmed, GLib.UriFlags.NONE);
            } catch (GLib.Error e) {
                error_reason = @"$feature_name blocked: invalid URL ($(e.message)).";
                return false;
            }

            string? scheme = uri.get_scheme ();
            if (scheme == null) {
                error_reason = @"$feature_name blocked: missing URL scheme.";
                return false;
            }
            string s = scheme.down ();
            if (s != "http" && s != "https") {
                error_reason = @"$feature_name blocked: unsupported URL scheme '$s'.";
                return false;
            }

            string? host = uri.get_host ();
            if (host == null || host.strip ().length == 0) {
                error_reason = @"$feature_name blocked: missing URL host.";
                return false;
            }

            string? userinfo = uri.get_userinfo ();
            bool has_userinfo = (userinfo != null && userinfo.length > 0);
            bool loopback = !has_userinfo && is_loopback_host (host);

            var settings = SettingsManager.get_default ();
            if (settings.is_airgapped () && !(allow_loopback && loopback)) {
                error_reason = @"Air-Gapped Mode blocks $feature_name from connecting to '$(host)'.";
                return false;
            }
            if (settings.phi_data_lock && !(allow_loopback && loopback)) {
                error_reason = @"PHI Data Lock blocks $feature_name from connecting to '$(host)'.";
                return false;
            }

            return true;
        }

        private static int effective_port (GLib.Uri uri, string scheme_lower) {
            int port = uri.get_port ();
            if (port > 0) return port;
            if (scheme_lower == "https") return 443;
            if (scheme_lower == "http") return 80;
            return -1;
        }

        private static string normalize_host (string host) {
            string h = host.strip ().down ();
            if (h.has_prefix ("[") && h.has_suffix ("]") && h.length >= 2) {
                h = h.substring (1, h.length - 2);
            }
            return h;
        }

        /**
         * Compares scheme, host, and effective port of two URLs via GLib.Uri.parse.
         */
        public static bool is_same_origin (string base_url, string target_url) {
            try {
                var base_uri = GLib.Uri.parse (base_url.strip (), GLib.UriFlags.NONE);
                var target_uri = GLib.Uri.parse (target_url.strip (), GLib.UriFlags.NONE);

                string? bs = base_uri.get_scheme ();
                string? ts = target_uri.get_scheme ();
                string? bh = base_uri.get_host ();
                string? th = target_uri.get_host ();
                if (bs == null || ts == null || bh == null || th == null) {
                    return false;
                }

                string bsl = bs.down ();
                string tsl = ts.down ();
                if (bsl != tsl) return false;

                if (normalize_host (bh) != normalize_host (th)) return false;

                return effective_port (base_uri, bsl) == effective_port (target_uri, tsl);
            } catch (GLib.Error e) {
                return false;
            }
        }

        /**
         * Returns true only when target_url shares origin with base_url AND
         * uses HTTPS or targets a loopback host.
         */
        public static bool should_attach_api_key (string base_url, string target_url) {
            if (!is_same_origin (base_url, target_url)) {
                return false;
            }
            try {
                var target_uri = GLib.Uri.parse (target_url.strip (), GLib.UriFlags.NONE);
                string? scheme = target_uri.get_scheme ();
                string? host = target_uri.get_host ();
                if (scheme == null || host == null) {
                    return false;
                }
                string? userinfo = target_uri.get_userinfo ();
                bool has_userinfo = (userinfo != null && userinfo.length > 0);
                if (scheme.down () == "https") {
                    return true;
                }
                return !has_userinfo && is_loopback_host (host);
            } catch (GLib.Error e) {
                return false;
            }
        }
    }
}
