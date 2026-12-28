// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Gee;

namespace Imladris.Services {

    public class GitFileStatus : GLib.Object {
        public string path { get; set; default = ""; }
        public string index_status { get; set; default = "."; }
        public string worktree_status { get; set; default = "."; }
        public bool is_staged { get; set; default = false; }
        public bool is_untracked { get; set; default = false; }
        public bool is_conflicted { get; set; default = false; }

        public string status_code {
            owned get {
                if (is_untracked) return "?";
                if (is_conflicted) return "U";
                string code = is_staged ? index_status : worktree_status;
                return (code == "." || code == "") ? "M" : code;
            }
        }

        public GitFileStatus (
            string path = "",
            string index_status = ".",
            string worktree_status = ".",
            bool is_staged = false,
            bool is_untracked = false,
            bool is_conflicted = false
        ) {
            this.path = path;
            this.index_status = index_status;
            this.worktree_status = worktree_status;
            this.is_staged = is_staged;
            this.is_untracked = is_untracked;
            this.is_conflicted = is_conflicted;
        }
    }

    public class GitRepoStatus : GLib.Object {
        public bool is_repo { get; set; default = false; }
        public string repo_root { get; set; default = ""; }
        public string branch { get; set; default = ""; }
        public int ahead { get; set; default = 0; }
        public int behind { get; set; default = 0; }
        public Gee.ArrayList<GitFileStatus> files { get; owned set; }
        public Gee.ArrayList<GitFileStatus> staged {
            owned get {
                var list = new Gee.ArrayList<GitFileStatus> ();
                foreach (var f in files) {
                    if (f.is_staged) list.add (f);
                }
                return list;
            }
        }
        public Gee.ArrayList<GitFileStatus> unstaged {
            owned get {
                var list = new Gee.ArrayList<GitFileStatus> ();
                foreach (var f in files) {
                    if (!f.is_staged) list.add (f);
                }
                return list;
            }
        }

        construct {
            files = new Gee.ArrayList<GitFileStatus> ();
        }
    }

    /**
     * Runs async Git status, diff, commit, and branch operations for a workspace.
     */
    public class GitService : GLib.Object {
        private const uint DEFAULT_TIMEOUT_SECONDS = 30;
        private const size_t MAX_DIFF_BYTES = 2 * 1024 * 1024; // 2 MiB

        private static GitService? _instance = null;

        public static GitService get_default () {
            if (_instance == null) {
                _instance = new GitService ();
            }
            return _instance;
        }

        private async bool run_git_async (
            string? cwd,
            string[] args,
            GLib.Cancellable? cancellable,
            out string stdout_str,
            out string stderr_str
        ) {
            stdout_str = "";
            stderr_str = "";

            if (cancellable != null && cancellable.is_cancelled ()) {
                return false;
            }

            var launcher = new GLib.SubprocessLauncher (
                GLib.SubprocessFlags.STDOUT_PIPE | GLib.SubprocessFlags.STDERR_PIPE
            );
            launcher.setenv ("GIT_TERMINAL_PROMPT", "0", true);
            launcher.setenv ("LC_ALL", "C", true);
            if (cwd != null && cwd != "") {
                launcher.set_cwd (cwd);
            }

            string[] raw_argv = new string[args.length + 1];
            raw_argv[0] = "git";
            for (int i = 0; i < args.length; i++) {
                raw_argv[i + 1] = args[i];
            }
            string[] argv = Core.HostBridge.wrap_command (raw_argv, cwd);

            GLib.Subprocess proc;
            try {
                proc = launcher.spawnv (argv);
            } catch (GLib.Error e) {
                stderr_str = e.message;
                return false;
            }

            var op_cancellable = new GLib.Cancellable ();
            ulong cancel_handler_id = 0;
            if (cancellable != null) {
                cancel_handler_id = cancellable.connect (() => {
                    op_cancellable.cancel ();
                    proc.force_exit ();
                });
            }

            bool timed_out = false;
            uint timeout_id = GLib.Timeout.add_seconds (DEFAULT_TIMEOUT_SECONDS, () => {
                timed_out = true;
                op_cancellable.cancel ();
                proc.force_exit ();
                return GLib.Source.REMOVE;
            });

            try {
                string? out_buf = null;
                string? err_buf = null;
                yield proc.communicate_utf8_async (null, op_cancellable, out out_buf, out err_buf);
                stdout_str = out_buf ?? "";
                stderr_str = err_buf ?? "";
                if (timed_out) {
                    stderr_str = "git command timed out";
                    return false;
                }
                return proc.get_successful ();
            } catch (GLib.Error e) {
                stderr_str = timed_out ? "git command timed out" : e.message;
                return false;
            } finally {
                if (timeout_id != 0) {
                    GLib.Source.remove (timeout_id);
                }
                if (cancellable != null && cancel_handler_id != 0) {
                    cancellable.disconnect (cancel_handler_id);
                }
            }
        }

        public static GitRepoStatus parse_porcelain_v2 (string output, string repo_root) {
            var status = new GitRepoStatus ();
            status.is_repo = true;
            status.repo_root = repo_root;

            string[] lines = output.split ("\n");
            foreach (string raw_line in lines) {
                string line = raw_line.chomp ();
                if (line.length == 0) {
                    continue;
                }

                if (line.has_prefix ("# branch.head ")) {
                    status.branch = line.substring ("# branch.head ".length).strip ();
                } else if (line.has_prefix ("# branch.ab ")) {
                    string ab = line.substring ("# branch.ab ".length).strip ();
                    string[] parts = ab.split (" ");
                    foreach (string part in parts) {
                        if (part.has_prefix ("+")) {
                            status.ahead = int.parse (part.substring (1));
                        } else if (part.has_prefix ("-")) {
                            status.behind = int.parse (part.substring (1));
                        }
                    }
                } else if (line.has_prefix ("1 ")) {
                    string[] fields = line.split (" ", 9);
                    if (fields.length >= 9) {
                        string xy = fields[1];
                        string idx = xy.length >= 1 ? xy.substring (0, 1) : ".";
                        string wt = xy.length >= 2 ? xy.substring (1, 1) : ".";
                        string path = fields[8];
                        if (idx != "." && wt != ".") {
                            status.files.add (new GitFileStatus (path, idx, ".", true, false, false));
                            status.files.add (new GitFileStatus (path, ".", wt, false, false, false));
                        } else {
                            status.files.add (new GitFileStatus (path, idx, wt, idx != ".", false, false));
                        }
                    }
                } else if (line.has_prefix ("2 ")) {
                    string[] fields = line.split (" ", 10);
                    if (fields.length >= 10) {
                        string xy = fields[1];
                        string idx = xy.length >= 1 ? xy.substring (0, 1) : ".";
                        string wt = xy.length >= 2 ? xy.substring (1, 1) : ".";
                        string path_pair = fields[9];
                        int tab_idx = path_pair.index_of_char ('\t');
                        string path = tab_idx >= 0 ? path_pair.substring (0, tab_idx) : path_pair;
                        if (idx != "." && wt != ".") {
                            status.files.add (new GitFileStatus (path, idx, ".", true, false, false));
                            status.files.add (new GitFileStatus (path, ".", wt, false, false, false));
                        } else {
                            status.files.add (new GitFileStatus (path, idx, wt, idx != ".", false, false));
                        }
                    }
                } else if (line.has_prefix ("u ")) {
                    string[] fields = line.split (" ", 11);
                    if (fields.length >= 11) {
                        string xy = fields[1];
                        string idx = xy.length >= 1 ? xy.substring (0, 1) : "U";
                        string wt = xy.length >= 2 ? xy.substring (1, 1) : "U";
                        string path = fields[10];
                        status.files.add (new GitFileStatus (
                            path,
                            idx,
                            wt,
                            false,
                            false,
                            true
                        ));
                    }
                } else if (line.has_prefix ("? ")) {
                    string path = line.substring (2);
                    status.files.add (new GitFileStatus (
                        path,
                        "?",
                        "?",
                        false,
                        true,
                        false
                    ));
                }
            }

            return status;
        }

        public async GitRepoStatus get_status_async (string dir, GLib.Cancellable? cancellable = null) {
            if (dir == "" || !GLib.FileUtils.test (dir, GLib.FileTest.IS_DIR)) {
                return new GitRepoStatus ();
            }

            string root_out;
            string root_err;
            bool is_git = yield run_git_async (
                dir,
                { "rev-parse", "--show-toplevel" },
                cancellable,
                out root_out,
                out root_err
            );
            if (!is_git) {
                return new GitRepoStatus ();
            }

            string repo_root = root_out.strip ();
            if (repo_root == "") {
                return new GitRepoStatus ();
            }

            string status_out;
            string status_err;
            bool ok = yield run_git_async (
                repo_root,
                { "status", "--porcelain=v2", "--branch" },
                cancellable,
                out status_out,
                out status_err
            );
            if (!ok) {
                var empty = new GitRepoStatus ();
                empty.is_repo = true;
                empty.repo_root = repo_root;
                return empty;
            }

            return parse_porcelain_v2 (status_out, repo_root);
        }

        public async string get_diff_async (
            string repo_root,
            string rel_path,
            bool staged,
            GLib.Cancellable? cancellable = null
        ) {
            if (repo_root == "" || rel_path == "") {
                return "";
            }

            string[] args = staged
                ? new string[] { "diff", "--cached", "--", rel_path }
                : new string[] { "diff", "--", rel_path };

            string out_str;
            string err_str;
            bool ok = yield run_git_async (repo_root, args, cancellable, out out_str, out err_str);
            if (!ok) {
                return "";
            }
            if ((size_t) out_str.length > MAX_DIFF_BYTES) {
                size_t cut = MAX_DIFF_BYTES;
                while (cut > 0 && (out_str[(long) cut] & 0xC0) == 0x80) {
                    cut--;
                }
                return out_str.substring (0, (long) cut) + "\n[Diff truncated at 2 MiB]";
            }
            return out_str;
        }

        private async bool run_git_checked_async (
            string repo_root,
            string[] args,
            GLib.Cancellable? cancellable,
            string fallback_err
        ) throws GLib.Error {
            string out_str;
            string err_str;
            bool ok = yield run_git_async (repo_root, args, cancellable, out out_str, out err_str);
            if (!ok) {
                string msg = err_str.strip () != "" ? err_str.strip () : (out_str.strip () != "" ? out_str.strip () : fallback_err);
                throw new GLib.IOError.FAILED (msg);
            }
            return true;
        }

        public async bool stage_file_async (
            string repo_root,
            string rel_path,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            if (repo_root == "" || rel_path == "") {
                throw new GLib.IOError.INVALID_ARGUMENT ("Missing repository root or file path.");
            }
            return yield run_git_checked_async (repo_root, { "add", "--", rel_path }, cancellable, "Failed to stage file.");
        }

        public async bool unstage_file_async (
            string repo_root,
            string rel_path,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            if (repo_root == "" || rel_path == "") {
                throw new GLib.IOError.INVALID_ARGUMENT ("Missing repository root or file path.");
            }
            string out_str;
            string err_str;
            bool ok = yield run_git_async (
                repo_root,
                { "restore", "--staged", "--", rel_path },
                cancellable,
                out out_str,
                out err_str
            );
            if (ok) {
                return true;
            }
            return yield run_git_checked_async (repo_root, { "reset", "HEAD", "--", rel_path }, cancellable, "Failed to unstage file.");
        }

        public async bool stage_all_async (
            string repo_root,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            if (repo_root == "") {
                throw new GLib.IOError.INVALID_ARGUMENT ("Missing repository root.");
            }
            return yield run_git_checked_async (repo_root, { "add", "-A" }, cancellable, "Failed to stage all files.");
        }

        public async bool discard_file_async (
            string repo_root,
            string rel_path,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            if (repo_root == "" || rel_path == "") {
                throw new GLib.IOError.INVALID_ARGUMENT ("Missing repository root or file path.");
            }
            return yield run_git_checked_async (repo_root, { "restore", "--", rel_path }, cancellable, "Failed to discard changes.");
        }

        public async bool resolve_conflict_async (
            string repo_root,
            string rel_path,
            string strategy,
            GLib.Cancellable? cancellable = null
        ) {
            if (repo_root == "" || rel_path == "") {
                return false;
            }
            string flag;
            if (strategy == "ours") {
                flag = "--ours";
            } else if (strategy == "theirs") {
                flag = "--theirs";
            } else {
                return false;
            }

            string out_str;
            string err_str;
            bool ok = yield run_git_async (
                repo_root,
                { "checkout", flag, "--", rel_path },
                cancellable,
                out out_str,
                out err_str
            );
            if (!ok) {
                return false;
            }

            return yield run_git_async (
                repo_root,
                { "add", "--", rel_path },
                cancellable,
                out out_str,
                out err_str
            );
        }

        public async bool commit_async (
            string repo_root,
            string message,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            if (repo_root == "" || message.strip () == "") {
                throw new GLib.IOError.INVALID_ARGUMENT ("Commit message cannot be empty.");
            }
            return yield run_git_checked_async (repo_root, { "commit", "-m", message }, cancellable, "Git commit failed.");
        }

        public async Gee.ArrayList<string> list_branches_async (
            string repo_root,
            GLib.Cancellable? cancellable = null
        ) {
            var branches = new Gee.ArrayList<string> ();
            if (repo_root == "") {
                return branches;
            }

            string out_str;
            string err_str;
            bool ok = yield run_git_async (
                repo_root,
                { "branch", "--format=%(refname:short)" },
                cancellable,
                out out_str,
                out err_str
            );
            if (!ok) {
                return branches;
            }

            foreach (string raw in out_str.split ("\n")) {
                string b = raw.strip ();
                if (b != "") {
                    branches.add (b);
                }
            }
            return branches;
        }

        public async bool checkout_branch_async (
            string repo_root,
            string branch,
            bool create = false,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            if (repo_root == "" || branch.strip () == "") {
                throw new GLib.IOError.INVALID_ARGUMENT ("Branch name cannot be empty.");
            }

            string[] args = create
                ? new string[] { "checkout", "-b", branch }
                : new string[] { "checkout", branch };

            return yield run_git_checked_async (repo_root, args, cancellable, "Git checkout failed.");
        }

        public async bool pull_async (
            string repo_root,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            if (repo_root == "") {
                throw new GLib.IOError.INVALID_ARGUMENT ("Missing repository root.");
            }
            return yield run_git_checked_async (repo_root, { "pull" }, cancellable, "Git pull failed.");
        }

        public async bool init_repo_async (
            string dir,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            return yield run_git_checked_async (dir, { "init" }, cancellable, "Git init failed.");
        }

        public async bool push_async (
            string repo_root,
            GLib.Cancellable? cancellable = null
        ) throws GLib.Error {
            if (repo_root == "") {
                throw new GLib.IOError.INVALID_ARGUMENT ("Missing repository root.");
            }
            return yield run_git_checked_async (repo_root, { "push" }, cancellable, "Git push failed.");
        }
    }
}
