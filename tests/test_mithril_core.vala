// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Imladris.Mithril;

public static int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/mithril/utf16_surrogate_pair_roundtrip", () => {
        // "🧬" is 4 UTF-8 bytes and 2 UTF-16 code units.
        string sample = "🧬a";
        assert (utf8_byte_to_utf16_col (sample, 0) == 0);
        assert (utf8_byte_to_utf16_col (sample, 4) == 2);
        assert (utf8_byte_to_utf16_col (sample, 5) == 3);
        assert (utf16_col_to_utf8_byte (sample, 2) == 4);
        assert (utf16_col_to_utf8_byte (sample, 3) == 5);
        assert (utf8_byte_to_utf16_col (sample, 999) == 3);
    });

    Test.add_func ("/mithril/dag_chunk_key_normalization", () => {
        string? k1 = compute_chunk_key ("r", "x <- 1  \r\ny <- 2\t", "up1", "env1", "42");
        string? k2 = compute_chunk_key ("r", "x <- 1\ny <- 2", "up1", "env1", "42");
        string? k3 = compute_chunk_key ("r", "x <- 1\ny <- 3", "up1", "env1", "42");
        assert (k1 != null && k1.length == 64);
        assert (k1 == k2);
        assert (k1 != k3);
    });

    Test.add_func ("/mithril/ed25519_merkle_sign_verify_tamper", () => {
        string tmp = DirUtils.make_tmp ("imladris-mithril-test-XXXXXX");
        string priv_path = Path.build_filename (tmp, "provenance.pem");
        string pub_path = Path.build_filename (tmp, "provenance.pub");
        string? err = null;

        assert (ed25519_ensure_keypair (priv_path, pub_path, out err));
        string? root = compute_merkle_root (
            "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            "[]",
            "{}",
            "[]",
            "[]",
            "2026-12-31T10:00:00Z"
        );
        assert (root != null && root.length == 64);

        string? sig = ed25519_sign_hex (priv_path, root, out err);
        assert (sig != null && sig.length > 0);
        assert (ed25519_verify_hex (pub_path, root, sig, out err));

        // Tamper 1 byte of timestamp_utc -> different root -> verification must fail.
        string? tampered_root = compute_merkle_root (
            "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            "[]",
            "{}",
            "[]",
            "[]",
            "2026-12-31T10:00:01Z"
        );
        assert (tampered_root != null && tampered_root != root);
        assert (!ed25519_verify_hex (pub_path, tampered_root, sig, out err));

        FileUtils.unlink (priv_path);
        FileUtils.unlink (pub_path);
        DirUtils.remove (tmp);
    });

    Test.add_func ("/mithril/policy_fail_closed", () => {
        PolicyResult bad;
        parse_enterprise_policy ("{broken", out bad);
        assert (!bad.valid);
        assert (bad.airgapped_locked);
        assert (bad.phi_lock_locked);
        assert (!bad.allow_mcp_exec);
        assert (bad.error_message != null);

        var bad_type = parse_enterprise_policy_helper ("{\"airgapped_mode\":\"yes\"}");
        assert (!bad_type.valid);
        assert (bad_type.airgapped_locked);
        assert (bad_type.phi_lock_locked);

        // Value copy exercises mithril_policy_result_copy (must not double-free on exit).
        PolicyResult bad_copy = bad_type;
        assert (!bad_copy.valid);
        assert (bad_copy.error_message != null);

        PolicyResult good;
        parse_enterprise_policy ("{\"airgapped_mode\":false,\"phi_data_lock\":true,\"allow_mcp_exec\":false,\"future_flag\":123}", out good);
        assert (good.valid);
        assert (!good.airgapped_locked);
        assert (good.phi_lock_locked);
        assert (!good.allow_mcp_exec);
    });

    Test.add_func ("/mithril/path_guard_rejects_symlink_escape", () => {
        string root = DirUtils.make_tmp ("imladris-root-XXXXXX");
        string outside = DirUtils.make_tmp ("imladris-outside-XXXXXX");
        string inside_file = Path.build_filename (root, "ok.qmd");
        string outside_file = Path.build_filename (outside, "secret.txt");
        string escape_link = Path.build_filename (root, "escape.txt");

        try {
            FileUtils.set_contents (inside_file, "ok");
            FileUtils.set_contents (outside_file, "secret");
            FileUtils.symlink (outside_file, escape_link);

            string? resolved = null;
            assert (is_path_inside_root (root, inside_file, out resolved));
            assert (resolved != null);
            assert (!is_path_inside_root (root, escape_link, out resolved));
        } catch (GLib.Error e) {
            assert_not_reached ();
        }

        FileUtils.unlink (escape_link);
        FileUtils.unlink (inside_file);
        FileUtils.unlink (outside_file);
        DirUtils.remove (root);
        DirUtils.remove (outside);
    });

    return Test.run ();
}

private PolicyResult parse_enterprise_policy_helper (string json) {
    PolicyResult r;
    parse_enterprise_policy (json, out r);
    return r;
}
