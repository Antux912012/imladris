// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gee;
using Imladris.Services;
using Imladris.Lsp;

namespace Imladris.Tests {

    [CCode (cname = "imladris_pty_spawn", cheader_filename = "pty_native.h")]
    internal extern int imladris_pty_spawn (
        string? shell,
        string? cwd,
        int rows,
        int cols,
        out int out_master_fd,
        out int out_child_pid
    );

    [CCode (cname = "imladris_pty_resize", cheader_filename = "pty_native.h")]
    internal extern int imladris_pty_resize (int master_fd, int rows, int cols);

    [CCode (cname = "imladris_pty_write", cheader_filename = "pty_native.h", array_length_type = "size_t")]
    internal extern ssize_t imladris_pty_write (int master_fd, uint8[] data);

    [CCode (cname = "imladris_pty_send_signal", cheader_filename = "pty_native.h")]
    internal extern int imladris_pty_send_signal (int child_pid, int sig);

    [CCode (cname = "imladris_pty_close", cheader_filename = "pty_native.h")]
    internal extern void imladris_pty_close (int master_fd, int child_pid);

    public static void test_git_parse_porcelain_v2 () {
        string sample = """# branch.oid abcdef123456
# branch.head feature/deseq2
# branch.upstream origin/feature/deseq2
# branch.ab +3 -1
1 M. N... 100644 100644 100644 aaa bbb scripts/normalize.R
1 .M N... 100644 100644 100644 ccc ddd src/my analysis.py
2 R. N... 100644 100644 100644 eee fff R100 new_name.qmd	old_name.qmd
u UU N... 100644 100644 100644 100644 111 222 333 conflicted.csv
? raw_reads/sample_01.fastq.gz
""";

        var status = GitService.parse_porcelain_v2 (sample, "/tmp/bio_project");
        assert (status.is_repo);
        assert (status.repo_root == "/tmp/bio_project");
        assert (status.branch == "feature/deseq2");
        assert (status.ahead == 3);
        assert (status.behind == 1);
        assert (status.files.size == 5);

        assert (status.files[0].path == "scripts/normalize.R");
        assert (status.files[0].is_staged);
        assert (status.files[0].index_status == "M");
        assert (!status.files[0].is_untracked);

        assert (status.files[1].path == "src/my analysis.py");
        assert (!status.files[1].is_staged);
        assert (status.files[1].worktree_status == "M");

        assert (status.files[2].path == "new_name.qmd");
        assert (status.files[2].is_staged);
        assert (status.files[2].index_status == "R");

        assert (status.files[3].path == "conflicted.csv");
        assert (status.files[3].is_conflicted);

        assert (status.files[4].path == "raw_reads/sample_01.fastq.gz");
        assert (status.files[4].is_untracked);
    }

    public static void test_lsp_jsonrpc_and_diagnostics () {
        string body = "{\"jsonrpc\":\"2.0\",\"method\":\"test\",\"params\":{\"txt\":\"αβγ\"}}";
        string framed = LspClient.encode_jsonrpc_message (body);
        int expected_bytes = body.data.length;
        assert (framed.has_prefix ("Content-Length: %d\r\n\r\n".printf (expected_bytes)));
        assert (framed.has_suffix (body));

        string params_json = """{
            "uri": "file:///tmp/pipeline.py",
            "diagnostics": [
                {
                    "range": {
                        "start": { "line": 4, "character": 2 },
                        "end": { "line": 4, "character": 15 }
                    },
                    "severity": 1,
                    "message": "Undefined name 'scanpy'"
                },
                {
                    "range": {
                        "start": { "line": 10, "character": 0 },
                        "end": { "line": 10, "character": 8 }
                    },
                    "severity": 2,
                    "message": "Unused import"
                }
            ]
        }""";

        string uri;
        var diags = LspClient.try_parse_lsp_diagnostics_with_uri (params_json, out uri);
        assert (uri == "file:///tmp/pipeline.py");
        assert (diags.size == 2);
        assert (diags[0].line == 4);
        assert (diags[0].col_start == 2);
        assert (diags[0].col_end == 15);
        assert (diags[0].severity == 1);
        assert (diags[0].message == "Undefined name 'scanpy'");
        assert (diags[1].severity == 2);

        var simple_diags = LspClient.try_parse_lsp_diagnostics (params_json);
        assert (simple_diags.size == 2);

        var invalid_diags = LspClient.try_parse_lsp_diagnostics ("{not valid json");
        assert (invalid_diags.size == 0);

        assert (LspClient.detect_server_command ("unknown-lang-xyz") == null);
    }

    public static void test_remote_ssh_profiles_and_args () {
        var list = new Gee.ArrayList<SshProfile> ();
        list.add (new SshProfile (
            "hpc-1",
            "Cluster Login",
            "hpc.example.org",
            2222,
            "bioinf",
            "/scratch/bioinf",
            "/home/bioinf/.ssh/id_ed25519",
            ""
        ));

        string json = RemoteSshService.serialize_profiles_json (list);
        assert (!json.contains ("password"));

        var parsed = RemoteSshService.deserialize_profiles_json (json);
        assert (parsed.size == 1);
        assert (parsed[0].id == "hpc-1");
        assert (parsed[0].name == "Cluster Login");
        assert (parsed[0].host == "hpc.example.org");
        assert (parsed[0].port == 2222);
        assert (parsed[0].username == "bioinf");
        assert (parsed[0].remote_path == "/scratch/bioinf");
        assert (parsed[0].identity_file == "/home/bioinf/.ssh/id_ed25519");

        string[] ssh_args = RemoteSshService.build_ssh_args (parsed[0], { "ls", "-la" });
        string joined_ssh = string.joinv (" ", ssh_args);
        assert ("ControlMaster=auto" in joined_ssh);
        assert ("ControlPersist=600" in joined_ssh);
        assert ("BatchMode=yes" in joined_ssh);
        assert ("ConnectTimeout=8" in joined_ssh);
        assert ("StrictHostKeyChecking=accept-new" in joined_ssh);
        assert ("bioinf@hpc.example.org" in joined_ssh);

        // Reject flag-injection hostnames
        var bad_profile = new SshProfile ("bad", "Bad", "-oProxyCommand=evil", 22, "user");
        string[] bad_args = RemoteSshService.build_ssh_args (bad_profile, { "id" });
        assert (bad_args.length == 0);

        string[] sshfs_args = RemoteSshService.build_sshfs_args (parsed[0], "/tmp/mnt_hpc");
        string joined_sshfs = string.joinv (" ", sshfs_args);
        assert (sshfs_args[0] == "sshfs");
        assert ("bioinf@hpc.example.org:/scratch/bioinf" in joined_sshfs);
        assert ("/tmp/mnt_hpc" in joined_sshfs);
        assert ("ControlMaster=auto" in joined_sshfs);

        string slurm_sample = "104821|rnaseq_align|RUNNING|1:23:45|2|compute\n104822|deseq2_fit|PENDING|0:00|1|short\n";
        var jobs = RemoteSshService.parse_slurm_output (slurm_sample);
        assert (jobs.size == 2);
        assert (jobs[0].job_id == "104821");
        assert (jobs[0].name == "rnaseq_align");
        assert (jobs[0].state == "RUNNING");
        assert (jobs[1].partition == "short");
    }

    public static void test_pty_native_lifecycle () {
        int master_fd = -1;
        int child_pid = -1;
        int rc = imladris_pty_spawn ("/bin/sh", "/tmp", 24, 80, out master_fd, out child_pid);
        assert (rc == 0);
        assert (master_fd >= 0);
        assert (child_pid > 0);

        int resize_rc = imladris_pty_resize (master_fd, 40, 120);
        assert (resize_rc == 0);

        string cmd = "echo IMLADRIS_PTY_OK\n";
        ssize_t written = imladris_pty_write (master_fd, cmd.data);
        assert (written == (ssize_t) cmd.data.length);

        GLib.Thread.usleep (50000);
        imladris_pty_close (master_fd, child_pid);
    }

    public static void test_pty_env_and_async_reap () {
        int master_fd = -1;
        int child_pid = -1;
        int rc = imladris_pty_spawn ("/bin/sh", "/tmp", 24, 80, out master_fd, out child_pid);
        assert (rc == 0);
        assert (master_fd >= 0);
        assert (child_pid > 0);

        string cmd = "echo \"TERM=$TERM COLORTERM=$COLORTERM\"\n";
        ssize_t written = imladris_pty_write (master_fd, cmd.data);
        assert (written == (ssize_t) cmd.data.length);

        var stream = new GLib.UnixInputStream (master_fd, false);
        var collected = new GLib.StringBuilder ();
        uint8[] buf = new uint8[1024];
        int64 deadline = GLib.get_monotonic_time () + 2000000;
        while (GLib.get_monotonic_time () < deadline) {
            try {
                ssize_t n = stream.read (buf, null);
                if (n > 0) {
                    for (ssize_t i = 0; i < n; i++) {
                        collected.append_c ((char) buf[i]);
                    }
                    if (collected.str.contains ("TERM=xterm-256color") &&
                        collected.str.contains ("COLORTERM=truecolor")) {
                        break;
                    }
                }
            } catch (GLib.Error e) {
                if (!(e is GLib.IOError.WOULD_BLOCK)) {
                    break;
                }
            }
            GLib.Thread.usleep (10000);
        }
        assert (collected.str.contains ("TERM=xterm-256color"));
        assert (collected.str.contains ("COLORTERM=truecolor"));

        imladris_pty_close (master_fd, child_pid);

        var ctx = GLib.MainContext.default ();
        int64 reap_deadline = GLib.get_monotonic_time () + 500000;
        while (GLib.get_monotonic_time () < reap_deadline) {
            while (ctx.pending ()) {
                ctx.iteration (false);
            }
            GLib.Thread.usleep (10000);
        }
    }

    public static void test_remote_ssh_unmount_timeout () {
        assert (RemoteSshService.run_unmount_with_timeout ({ "true" }, 500));

        int64 start = GLib.get_monotonic_time ();
        bool ok = RemoteSshService.run_unmount_with_timeout ({ "sleep", "10" }, 100);
        int64 elapsed_ms = (GLib.get_monotonic_time () - start) / 1000;
        assert (!ok);
        assert (elapsed_ms < 1000);
    }

    public static int main (string[] args) {
        Test.init (ref args);
        Test.add_func ("/bioinf_core/git_parse_porcelain_v2", test_git_parse_porcelain_v2);
        Test.add_func ("/bioinf_core/lsp_jsonrpc_and_diagnostics", test_lsp_jsonrpc_and_diagnostics);
        Test.add_func ("/bioinf_core/remote_ssh_profiles_and_args", test_remote_ssh_profiles_and_args);
        Test.add_func ("/bioinf_core/pty_native_lifecycle", test_pty_native_lifecycle);
        Test.add_func ("/bioinf_core/pty_env_and_async_reap", test_pty_env_and_async_reap);
        Test.add_func ("/bioinf_core/remote_ssh_unmount_timeout", test_remote_ssh_unmount_timeout);
        return Test.run ();
    }
}
