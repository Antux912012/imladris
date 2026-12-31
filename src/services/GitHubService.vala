// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

using GLib;
using Soup;
using Json;
using Gee;
using Imladris.Core;
using Imladris.AI;

namespace Imladris.Services {

    public class GitHubRepoInfo : GLib.Object {
        public string full_name { get; set; default = ""; }
        public string name { get; set; default = ""; }
        public string clone_url { get; set; default = ""; }
        public string html_url { get; set; default = ""; }
        public string default_branch { get; set; default = "main"; }
        public bool is_private { get; set; default = false; }
        public bool has_pages { get; set; default = false; }
    }

    /**
     * VSCode-style GitHub Integration Service for Imladris:
     * - GitHub OAuth Device Flow (shared with Elrond AI Copilot Fusion) or PAT
     * - Publish local project to new or existing GitHub repository
     * - Publish reports/articles/docs to GitHub Pages (with Actions workflow or docs/)
     * - Publish reports/articles to GitHub Wiki (<repo>.wiki.git)
     */
    public class GitHubService : GLib.Object {
        private static GitHubService? _instance = null;
        private Soup.Session session;

        public static GitHubService get_default () {
            if (_instance == null) {
                _instance = new GitHubService ();
            }
            return _instance;
        }

        private GitHubService () {
            session = new Soup.Session () {
                timeout = 30
            };
        }

        public static void validate_egress () throws GLib.Error {
            var settings = SettingsManager.get_default ();
            if (settings.is_airgapped ()) {
                throw new GLib.IOError.PERMISSION_DENIED ("Air-Gapped Mode blocks GitHub network operations.");
            }
            if (settings.phi_data_lock) {
                throw new GLib.IOError.PERMISSION_DENIED ("PHI Data Lock blocks publishing clinical/patient data to GitHub.");
            }
        }

        public string get_active_token () {
            var cfg = AiConfigManager.get_default ();
            string pat = cfg.get_api_key_for (AiProvider.GITHUB);
            if (pat.length > 0) return pat;
            return CopilotAuthService.get_default ().get_oauth_token ();
        }

        public bool is_authenticated () {
            return get_active_token ().length > 0;
        }

        public static void activate_copilot_fusion (bool enabled) {
            var cfg = AiConfigManager.get_default ();
            var settings = SettingsManager.get_default ();
            if (enabled) {
                var gh_settings = cfg.get_settings_for (AiProvider.GITHUB);
                if (CopilotAuthService.get_default ().is_signed_in ()) {
                    gh_settings.auth_type = "oauth_token";
                    gh_settings.endpoint = "https://api.githubcopilot.com";
                }
                cfg.active_provider = AiProvider.GITHUB;
                cfg.save ();
                settings.elrond_enabled = true;
            } else {
                cfg.active_provider = AiProvider.SULIMO;
                cfg.save ();
            }
        }

        private async string api_request_async (string method, string path, string? json_body = null, Cancellable? cancellable = null) throws GLib.Error {
            validate_egress ();
            string token = get_active_token ();
            if (token.length == 0) {
                throw new GLib.IOError.NOT_INITIALIZED ("Not signed in to GitHub. Sign in via GitHub OAuth or enter a GitHub PAT.");
            }

            string url = path.has_prefix ("https://") ? path : ("https://api.github.com" + path);
            var msg = new Soup.Message (method, url);
            msg.request_headers.append ("Authorization", "Bearer " + token);
            msg.request_headers.append ("Accept", "application/vnd.github+json");
            msg.request_headers.append ("X-GitHub-Api-Version", "2022-11-28");
            msg.request_headers.append ("User-Agent", "Imladris-IDE/1.0");
            if (json_body != null) {
                msg.set_request_body_from_bytes ("application/json", new GLib.Bytes (json_body.data));
            }

            var bytes = yield session.send_and_read_async (msg, GLib.Priority.DEFAULT, cancellable);
            string resp = AiConfigManager.bytes_to_string (bytes);
            if (msg.status_code < 200 || msg.status_code >= 300) {
                throw new GLib.IOError.FAILED ("GitHub API error (HTTP %u): %s".printf (msg.status_code, resp));
            }
            return resp;
        }

        public async Gee.ArrayList<GitHubRepoInfo> list_repos_async (Cancellable? cancellable = null) throws GLib.Error {
            string json = yield api_request_async ("GET", "/user/repos?sort=updated&per_page=50", null, cancellable);
            var parser = new Json.Parser ();
            parser.load_from_data (json, -1);
            var root = parser.get_root ();
            var list = new Gee.ArrayList<GitHubRepoInfo> ();
            if (root == null || root.get_node_type () != Json.NodeType.ARRAY) return list;

            var arr = root.get_array ();
            for (uint i = 0; i < arr.get_length (); i++) {
                var node = arr.get_element (i);
                if (node == null || node.get_node_type () != Json.NodeType.OBJECT) continue;
                var obj = node.get_object ();
                var info = new GitHubRepoInfo ();
                if (obj.has_member ("full_name") && !obj.get_member ("full_name").is_null ()) info.full_name = obj.get_string_member ("full_name");
                if (obj.has_member ("name") && !obj.get_member ("name").is_null ()) info.name = obj.get_string_member ("name");
                if (obj.has_member ("clone_url") && !obj.get_member ("clone_url").is_null ()) info.clone_url = obj.get_string_member ("clone_url");
                if (obj.has_member ("html_url") && !obj.get_member ("html_url").is_null ()) info.html_url = obj.get_string_member ("html_url");
                if (obj.has_member ("default_branch") && !obj.get_member ("default_branch").is_null ()) info.default_branch = obj.get_string_member ("default_branch");
                if (obj.has_member ("private") && !obj.get_member ("private").is_null ()) info.is_private = obj.get_boolean_member ("private");
                if (obj.has_member ("has_pages") && !obj.get_member ("has_pages").is_null ()) info.has_pages = obj.get_boolean_member ("has_pages");
                list.add (info);
            }
            return list;
        }

        public async GitHubRepoInfo create_repo_async (string name, string description, bool is_private, Cancellable? cancellable = null) throws GLib.Error {
            var b = new Json.Builder ();
            b.begin_object ();
            b.set_member_name ("name"); b.add_string_value (name);
            b.set_member_name ("description"); b.add_string_value (description);
            b.set_member_name ("private"); b.add_boolean_value (is_private);
            b.set_member_name ("auto_init"); b.add_boolean_value (false);
            b.end_object ();
            var gen = new Json.Generator ();
            gen.set_root (b.get_root ());

            string json = yield api_request_async ("POST", "/user/repos", gen.to_data (null), cancellable);
            var parser = new Json.Parser ();
            parser.load_from_data (json, -1);
            var root = parser.get_root ();
            if (root == null || root.get_node_type () != Json.NodeType.OBJECT) {
                throw new GLib.IOError.INVALID_DATA ("GitHub create repo returned invalid JSON.");
            }
            var obj = root.get_object ();
            var info = new GitHubRepoInfo ();
            if (obj.has_member ("full_name") && !obj.get_member ("full_name").is_null ()) info.full_name = obj.get_string_member ("full_name");
            if (obj.has_member ("name") && !obj.get_member ("name").is_null ()) info.name = obj.get_string_member ("name");
            if (obj.has_member ("clone_url") && !obj.get_member ("clone_url").is_null ()) info.clone_url = obj.get_string_member ("clone_url");
            if (obj.has_member ("html_url") && !obj.get_member ("html_url").is_null ()) info.html_url = obj.get_string_member ("html_url");
            info.is_private = is_private;
            return info;
        }

        public async string publish_project_async (string local_dir, string repo_name, string description, bool is_private, Cancellable? cancellable = null) throws GLib.Error {
            validate_egress ();
            var repo = yield create_repo_async (repo_name, description, is_private, cancellable);

            if (!GLib.FileUtils.test (GLib.Path.build_filename (local_dir, ".git"), GLib.FileTest.IS_DIR)) {
                yield run_git_async (local_dir, { "git", "init", "-b", "main" }, cancellable);
            }
            yield run_git_async (local_dir, { "git", "add", "-A" }, cancellable);
            try {
                yield run_git_async (local_dir, { "git", "commit", "-m", "Publish project from Imladris" }, cancellable);
            } catch (GLib.Error e) {
                // Working tree may already be clean/committed
            }
            try {
                yield run_git_async (local_dir, { "git", "remote", "remove", "origin" }, cancellable);
            } catch (GLib.Error e) {}
            yield run_git_async (local_dir, { "git", "remote", "add", "origin", repo.clone_url }, cancellable);
            yield run_git_authenticated_async (local_dir, { "git", "push", "-u", repo.clone_url, "HEAD:refs/heads/main" }, cancellable);
            return repo.html_url;
        }

        public async string publish_pages_site_async (string local_dir, string full_name, string? active_doc_path, string? rendered_html, Cancellable? cancellable = null) throws GLib.Error {
            validate_egress ();
            string docs_dir = GLib.Path.build_filename (local_dir, "docs");
            GLib.DirUtils.create_with_parents (docs_dir, 0755);

            if (rendered_html != null && rendered_html.length > 0) {
                string idx_path = GLib.Path.build_filename (docs_dir, "index.html");
                GLib.FileUtils.set_contents (idx_path, rendered_html);
            } else if (active_doc_path != null && GLib.FileUtils.test (active_doc_path, GLib.FileTest.IS_REGULAR)) {
                string base_name = GLib.Path.get_basename (active_doc_path);
                string dst = GLib.Path.build_filename (docs_dir, base_name);
                var src_f = GLib.File.new_for_path (active_doc_path);
                var dst_f = GLib.File.new_for_path (dst);
                yield src_f.copy_async (dst_f, GLib.FileCopyFlags.OVERWRITE, Priority.DEFAULT, cancellable, null);
            }

            string wf_dir = GLib.Path.build_filename (local_dir, ".github", "workflows");
            GLib.DirUtils.create_with_parents (wf_dir, 0755);
            string pages_yml = GLib.Path.build_filename (wf_dir, "pages.yml");
            if (!GLib.FileUtils.test (pages_yml, GLib.FileTest.EXISTS)) {
                string wf_content = """name: Deploy Imladris Docs to GitHub Pages
on:
  push:
    branches: ["main"]
permissions:
  contents: read
  pages: write
  id-token: write
jobs:
  deploy:
    environment:
      name: github-pages
      url: ${{ steps.deployment.outputs.page_url }}
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/configure-pages@v5
      - uses: actions/upload-pages-artifact@v3
        with:
          path: "docs"
      - id: deployment
        uses: actions/deploy-pages@v4
""";
                GLib.FileUtils.set_contents (pages_yml, wf_content);
            }

            yield run_git_async (local_dir, { "git", "add", "docs", ".github/workflows/pages.yml" }, cancellable);
            try {
                yield run_git_async (local_dir, { "git", "commit", "-m", "Publish report/docs to GitHub Pages" }, cancellable);
            } catch (GLib.Error e) {}

            string repo_url = "https://github.com/" + full_name + ".git";
            yield run_git_authenticated_async (local_dir, { "git", "push", repo_url, "HEAD:refs/heads/main" }, cancellable);

            try {
                yield api_request_async ("POST", "/repos/%s/pages".printf (full_name), "{\"build_type\":\"workflow\"}", cancellable);
            } catch (GLib.Error e) {
                // Pages may already be enabled (HTTP 409)
            }

            string[] parts = full_name.split ("/");
            if (parts.length == 2) {
                return "https://%s.github.io/%s/".printf (parts[0].down (), parts[1]);
            }
            return "https://github.com/" + full_name;
        }

        public async string publish_wiki_page_async (string full_name, string page_title, string markdown_content, Cancellable? cancellable = null) throws GLib.Error {
            validate_egress ();
            string wiki_url = "https://github.com/%s.wiki.git".printf (full_name);
            string tmp_dir = GLib.DirUtils.make_tmp ("imladris-wiki-XXXXXX");
            try {
                yield run_git_authenticated_async (tmp_dir, { "git", "clone", wiki_url, "." }, cancellable);
                string safe_title = page_title.strip ().replace (" ", "-").replace ("/", "-");
                if (safe_title.length == 0) safe_title = "Home";
                string md_path = GLib.Path.build_filename (tmp_dir, safe_title + ".md");
                GLib.FileUtils.set_contents (md_path, markdown_content);
                yield run_git_async (tmp_dir, { "git", "add", safe_title + ".md" }, cancellable);
                yield run_git_async (tmp_dir, { "git", "commit", "-m", "Publish %s from Imladris".printf (safe_title) }, cancellable);
                yield run_git_authenticated_async (tmp_dir, { "git", "push", "origin", "HEAD" }, cancellable);
                return "https://github.com/%s/wiki/%s".printf (full_name, safe_title);
            } finally {
                delete_tree_recursive (tmp_dir);
            }
        }

        private static string redact_token_text (string text) {
            string sanitized = text.strip ();
            try {
                var rx = new GLib.Regex ("x-access-token:[^@\\s]+@");
                sanitized = rx.replace (sanitized, -1, 0, "x-access-token:[REDACTED]@");
            } catch (GLib.RegexError re) {}
            return sanitized;
        }

        private async void run_git_authenticated_async (string cwd, string[] argv, Cancellable? cancellable) throws GLib.Error {
            string token = get_active_token ();
            if (token.length == 0) {
                yield run_git_async (cwd, argv, cancellable);
                return;
            }
            string run_dir = GLib.Path.build_filename (GLib.Environment.get_user_runtime_dir (), "imladris");
            GLib.DirUtils.create_with_parents (run_dir, 0700);
            string askpass_tmpl = GLib.Path.build_filename (run_dir, "askpass-XXXXXX");
            string askpass_path = "";
            try {
                int fd = GLib.FileUtils.mkstemp (askpass_tmpl);
                if (fd < 0) {
                    throw new GLib.IOError.FAILED ("Failed to create temporary GIT_ASKPASS script.");
                }
                askpass_path = askpass_tmpl;
                GLib.FileUtils.close (fd);
                string script = "#!/bin/sh\ncase \"$1\" in\n  *Username*) printf 'x-access-token\\n' ;;\n  *) printf '%s\\n' \"$IMLADRIS_GIT_TOKEN\" ;;\nesac\n";
                GLib.FileUtils.set_contents (askpass_path, script);
                GLib.FileUtils.chmod (askpass_path, 0700);

                var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
                launcher.set_cwd (cwd);
                launcher.setenv ("GIT_TERMINAL_PROMPT", "0", true);
                launcher.setenv ("GIT_ASKPASS", askpass_path, true);
                launcher.setenv ("IMLADRIS_GIT_TOKEN", token, true);
                var proc = launcher.spawnv (argv);
                string out_s, err_s;
                yield proc.communicate_utf8_async (null, cancellable, out out_s, out err_s);
                if (!proc.get_successful ()) {
                    throw new GLib.IOError.FAILED ("git %s failed: %s".printf (argv.length > 1 ? argv[1] : "", redact_token_text (err_s)));
                }
            } finally {
                if (askpass_path.length > 0) {
                    GLib.FileUtils.unlink (askpass_path);
                }
            }
        }

        private static async void run_git_async (string cwd, string[] argv, Cancellable? cancellable) throws GLib.Error {
            var launcher = new SubprocessLauncher (SubprocessFlags.STDOUT_PIPE | SubprocessFlags.STDERR_PIPE);
            launcher.set_cwd (cwd);
            launcher.setenv ("GIT_TERMINAL_PROMPT", "0", true);
            var proc = launcher.spawnv (argv);
            string out_s, err_s;
            yield proc.communicate_utf8_async (null, cancellable, out out_s, out err_s);
            if (!proc.get_successful ()) {
                string sanitized = err_s.strip ();
                try {
                    var rx = new GLib.Regex ("x-access-token:[^@\\s]+@");
                    sanitized = rx.replace (sanitized, -1, 0, "x-access-token:[REDACTED]@");
                } catch (GLib.RegexError re) {}
                throw new GLib.IOError.FAILED ("git %s failed: %s".printf (argv.length > 1 ? argv[1] : "", sanitized));
            }
        }

        private static void delete_tree_recursive (string path) {
            try {
                var dir = GLib.Dir.open (path, 0);
                string? name;
                while ((name = dir.read_name ()) != null) {
                    string child = GLib.Path.build_filename (path, name);
                    if (GLib.FileUtils.test (child, GLib.FileTest.IS_DIR)) {
                        delete_tree_recursive (child);
                    } else {
                        GLib.FileUtils.remove (child);
                    }
                }
                GLib.DirUtils.remove (path);
            } catch (GLib.Error e) {}
        }
    }
}
