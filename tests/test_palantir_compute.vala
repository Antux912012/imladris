// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Imladris.Mithril;
using Imladris.Services;

public static int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/palantir/r_persistent_session_and_dag_cache", () => {
        var client = new PalantirComputeClient ();
        try {
            string tmp = DirUtils.make_tmp ("imladris-palantir-r-XXXXXX");
            string sid = client.start_session ("r", tmp, null, false);

            var r1 = client.execute_chunk (sid, "c1", "x <- 42\ncat(x)\n", null, false);
            assert (r1.status == "ok");
            assert (r1.stdout_text.contains ("42"));

            string? key = compute_chunk_key ("r", "cat(x + 1)", "", "env1", "0");
            assert (key != null);

            var r2 = client.execute_chunk (sid, "c2", "cat(x + 1)", key, false);
            assert (r2.status == "ok");
            assert (!r2.cached);
            assert (r2.stdout_text.contains ("43"));

            var r3 = client.execute_chunk (sid, "c3", "cat(x + 1)", key, false);
            assert (r3.status == "ok");
            assert (r3.cached);
            assert (r3.stdout_text.contains ("43"));

            string env_json = client.inspect_env_json (sid);
            assert (env_json.contains ("\"name\":\"x\""));

            // Real concurrent SIGINT interrupt + non-destructive session survival check.
            var int_thread = new GLib.Thread<bool> ("palantir-interrupt-sender", () => {
                GLib.Thread.usleep (400000);
                try {
                    client.send_interrupt_async_safe (sid);
                    return true;
                } catch (GLib.Error ie) {
                    return false;
                }
            });
            var r_int = client.execute_chunk (sid, "c_sleep", "Sys.sleep(15)\n", null, true);
            assert (int_thread.join ());
            assert (r_int.status == "interrupted");

            // Variable x MUST survive interrupt (no SIGKILL).
            var r_after = client.execute_chunk (sid, "c_after", "cat(x)\n", null, true);
            assert (r_after.status == "ok");
            assert (r_after.stdout_text.contains ("42"));

            client.stop ();
            DirUtils.remove (tmp);
        } catch (GLib.Error e) {
            client.stop ();
            Test.message ("Palantir R test error: %s", e.message);
            assert_not_reached ();
        }
    });

    Test.add_func ("/palantir/python_persistent_session_and_utf16", () => {
        var client = new PalantirComputeClient ();
        try {
            string tmp = DirUtils.make_tmp ("imladris-palantir-py-XXXXXX");
            string sid = client.start_session ("python", tmp, null, false);
            var r1 = client.execute_chunk (sid, "p1", "y = 100\nprint(y * 2)", null, false);
            assert (r1.status == "ok");
            assert (r1.stdout_text.contains ("200"));

            // Verify UTF-16 LSP column offset for multi-byte Greek identifiers.
            string line = "αβγ <- mtcars$";
            assert (utf8_byte_to_utf16_col (line, (int32) line.length) == 14);

            client.stop ();
            DirUtils.remove (tmp);
        } catch (GLib.Error e) {
            client.stop ();
            Test.message ("Palantir Python test error: %s", e.message);
            assert_not_reached ();
        }
    });

    return Test.run ();
}
